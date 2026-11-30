import AppKit
import Foundation
import Observation
import PlanBarCore
import UserNotifications

enum TimerPhase: Equatable {
    case idle
    case focusing
    case paused
    case sessionComplete // 25m done -> Break 5m / Continue / Switch Topic
    case breaking
}

struct ActivityDay: Identifiable {
    let dateKey: String
    let minutes: Int
    var id: String { dateKey }
}

struct TagSummary: Identifiable {
    let tag: String
    let minutes: Int
    var id: String { tag }
}

struct PhaseGroup: Identifiable {
    let name: String
    let items: [MilestoneItem]
    var id: String { name }
}

/// Pure-local Focus & Linear-style Milestone engine.
/// Fixed, calm defaults: 25 min Focus + 5 min Break.
@MainActor
@Observable
final class FocusEngine {
    static let breakSeconds = 5 * 60

    let store = LocalPlanStore()

    var plans: [StudyPlan] = []
    var progress: LocalProgress
    var phase: TimerPhase = .idle
    var secondsLeft: Int = 25 * 60
    var toastMessage: String? = nil

    private var timerTask: Task<Void, Never>? = nil

    var focusMinutes: Int {
        max(5, min(120, progress.focusMinutes))
    }

    var focusSeconds: Int {
        focusMinutes * 60
    }

    func setFocusMinutes(_ minutes: Int) {
        let clamped = max(5, min(120, minutes))
        progress.focusMinutes = clamped
        if phase == .idle || phase == .sessionComplete {
            secondsLeft = clamped * 60
        }
        store.saveProgress(progress)
    }

    init() {
        let loadedPlans = store.loadAllPlans()
        var loadedProgress = store.loadProgress()
        if !loadedPlans.contains(where: { $0.id == loadedProgress.activePlanId }),
           let first = loadedPlans.first {
            loadedProgress.activePlanId = first.id
        }
        self.plans = loadedPlans
        self.progress = loadedProgress
        self.secondsLeft = max(5, min(120, loadedProgress.focusMinutes)) * 60
        observeAgentIPC()
        Task { await requestNotificationPermission() }
    }

    // MARK: - Live Hot-Reload & Agent IPC Listener (<50ms UI sync when MCP tools mutate plans)

    private func observeAgentIPC() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(
            forName: PlanBarIPC.dataChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = note.userInfo
            let updatedPlanId = info?["planId"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.plans = self.store.loadAllPlans()
                self.progress = self.store.loadProgress()
                if let updatedPlanId, let plan = self.plans.first(where: { $0.id == updatedPlanId }) {
                    self.showToast("Agent 已同步计划：\(plan.title)")
                } else {
                    self.showToast("已同步外部计划更新")
                }
            }
        }

        dnc.addObserver(
            forName: PlanBarIPC.focusCommandNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let info = note.userInfo
            let action = info?["action"] as? String ?? ""
            let planId = info?["planId"] as? String
            let milestoneId = info?["milestoneId"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.plans = self.store.loadAllPlans()
                self.progress = self.store.loadProgress()
                if let planId, self.plans.contains(where: { $0.id == planId }) {
                    self.progress.activePlanId = planId
                }
                if let milestoneId {
                    self.progress.selectedMilestoneByPlan[self.activePlan.id] = milestoneId
                }
                switch action {
                case "start_focus":
                    self.startFocus(on: self.currentMilestone)
                    self.showToast("Agent 已启动 25 分钟专注")
                case "pause":
                    self.pauseFocus()
                case "stop":
                    self.stopToIdle()
                case "start_break":
                    self.startBreak()
                case "complete_milestone":
                    self.showToast("Agent 已更新完成状态")
                default:
                    break
                }
            }
        }
    }

    // MARK: - Current Plan, Phases, Milestones & Subtasks

    var hasPlans: Bool {
        !plans.isEmpty
    }

    var activePlan: StudyPlan {
        plans.first { $0.id == progress.activePlanId }
            ?? plans.first
            ?? StudyPlan(id: "empty", title: "PlanBar", milestones: [])
    }

    var phaseGroups: [PhaseGroup] {
        var order: [String] = []
        var grouped: [String: [MilestoneItem]] = [:]
        for item in activePlan.milestones {
            let key = item.phase ?? "Milestones"
            if grouped[key] == nil {
                order.append(key)
                grouped[key] = []
            }
            grouped[key]?.append(item)
        }
        return order.map { PhaseGroup(name: $0, items: grouped[$0] ?? []) }
    }

    var completedSet: Set<String> {
        Set(progress.completedByPlan[activePlan.id] ?? [])
    }

    var completedSubtaskSet: Set<String> {
        Set(progress.completedSubtasksByPlan[activePlan.id] ?? [])
    }

    func subtasks(for milestone: MilestoneItem) -> [SubtaskItem] {
        let base = milestone.resolvedSubtasks
        let custom = progress.customSubtasksByPlan[activePlan.id]?[milestone.id] ?? []
        return base + custom
    }

    func subtaskStats(for milestone: MilestoneItem) -> (done: Int, total: Int) {
        let all = subtasks(for: milestone)
        let doneSet = completedSubtaskSet
        let done = all.filter { doneSet.contains($0.id) }.count
        return (done, all.count)
    }

    func note(for milestoneId: String) -> String {
        progress.notesByPlan[activePlan.id]?[milestoneId] ?? ""
    }

    func setNote(_ text: String, for milestoneId: String) {
        var planNotes = progress.notesByPlan[activePlan.id] ?? [:]
        planNotes[milestoneId] = text
        progress.notesByPlan[activePlan.id] = planNotes
        store.saveProgress(progress)
    }

    var currentMilestone: MilestoneItem? {
        let items = activePlan.milestones
        if let selectedId = progress.selectedMilestoneByPlan[activePlan.id],
           let found = items.first(where: { $0.id == selectedId }) {
            return found
        }
        return items.first { !completedSet.contains($0.id) } ?? items.last
    }

    var completedCount: Int {
        activePlan.milestones.filter { completedSet.contains($0.id) }.count
    }

    var totalCount: Int {
        activePlan.milestones.count
    }

    var planProgressRatio: Double {
        guard totalCount > 0 else { return 0 }
        return Double(completedCount) / Double(totalCount)
    }

    var ringProgress: Double {
        switch phase {
        case .idle:
            return 0
        case .focusing, .paused:
            return min(1.0, max(0.0, Double(focusSeconds - secondsLeft) / Double(max(1, focusSeconds))))
        case .sessionComplete:
            return 1.0
        case .breaking:
            return min(1.0, max(0.0, Double(Self.breakSeconds - secondsLeft) / Double(Self.breakSeconds)))
        }
    }

    // MARK: - Menu Bar Presentation

    var menuBarText: String {
        switch phase {
        case .focusing, .paused, .breaking:
            return DateUtil.formatClock(secondsLeft)
        case .sessionComplete:
            return "完成"
        case .idle:
            return todayMinutes > 0 ? DateUtil.formatDuration(todayMinutes) : ""
        }
    }

    var menuBarIcon: String {
        switch phase {
        case .focusing: return "timer"
        case .paused: return "pause.circle"
        case .breaking: return "cup.and.saucer.fill"
        case .sessionComplete: return "checkmark.circle.fill"
        case .idle: return todayMinutes > 0 ? "checkmark.circle.fill" : "circle.dashed"
        }
    }

    // MARK: - Forest-Simple Focus Actions

    func startFocus(on milestone: MilestoneItem? = nil) {
        if let milestone {
            progress.selectedMilestoneByPlan[activePlan.id] = milestone.id
            store.saveProgress(progress)
            stopLoop()
            secondsLeft = focusSeconds
        } else {
            stopLoop()
            if phase != .paused {
                secondsLeft = focusSeconds
            }
        }
        phase = .focusing
        runCountdownLoop(onFinish: { [weak self] in
            self?.handleFocusCompleted()
        })
    }

    func pauseFocus() {
        guard phase == .focusing else { return }
        stopLoop()
        phase = .paused
    }

    func stopToIdle() {
        stopLoop()
        phase = .idle
        secondsLeft = focusSeconds
    }

    func startBreak() {
        stopLoop()
        secondsLeft = Self.breakSeconds
        phase = .breaking
        runCountdownLoop(onFinish: { [weak self] in
            self?.handleBreakCompleted()
        })
    }

    func continueNextFocus() {
        stopLoop()
        secondsLeft = focusSeconds
        phase = .focusing
        runCountdownLoop(onFinish: { [weak self] in
            self?.handleFocusCompleted()
        })
    }

    private func handleFocusCompleted() {
        phase = .sessionComplete
        secondsLeft = 0
        let m = currentMilestone
        let mins = focusMinutes
        let session = StudySession(
            id: UUID().uuidString,
            date: DateUtil.dateKey(),
            timestamp: Date(),
            planId: activePlan.id,
            milestoneId: m?.id,
            milestoneTitle: m?.title ?? activePlan.title,
            tag: m?.tag,
            minutes: mins
        )
        progress.sessions.insert(session, at: 0)
        store.saveProgress(progress)

        sendGentleNotification(
            title: "专注结束 · +\(mins) 分钟",
            body: "休息 5 分钟、继续下一轮，还是切换任务？"
        )
    }

    private func handleBreakCompleted() {
        phase = .idle
        secondsLeft = focusSeconds
        sendGentleNotification(
            title: "5 分钟休息结束",
            body: currentMilestone.map { "准备继续：\($0.title)" } ?? "准备好下一轮 \(focusMinutes) 分钟专注了吗？"
        )
    }

    private func runCountdownLoop(onFinish: @escaping @MainActor () -> Void) {
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { break }
                if self.secondsLeft > 1 {
                    self.secondsLeft -= 1
                } else {
                    self.secondsLeft = 0
                    self.timerTask = nil
                    onFinish()
                    break
                }
            }
        }
    }

    private func stopLoop() {
        timerTask?.cancel()
        timerTask = nil
    }

    // MARK: - Milestone & Subtask Mutations

    func selectMilestone(_ item: MilestoneItem) {
        progress.selectedMilestoneByPlan[activePlan.id] = item.id
        if phase == .sessionComplete {
            phase = .idle
            secondsLeft = focusSeconds
        }
        store.saveProgress(progress)
    }

    func completeAndAdvance(from milestone: MilestoneItem? = nil) {
        guard let target = milestone ?? currentMilestone else { return }
        var done = completedSet
        done.insert(target.id)
        progress.completedByPlan[activePlan.id] = Array(done).sorted()

        let next = activePlan.milestones.first { !done.contains($0.id) }
        if let next {
            progress.selectedMilestoneByPlan[activePlan.id] = next.id
            showToast("已完成，进入下一站：\(next.title)")
        } else {
            showToast("恭喜完成全部 Milestone！")
        }
        if phase == .sessionComplete {
            phase = .idle
            secondsLeft = focusSeconds
        }
        store.saveProgress(progress)
    }

    func toggleMilestoneDone(_ item: MilestoneItem) {
        var done = completedSet
        if done.contains(item.id) {
            done.remove(item.id)
        } else {
            done.insert(item.id)
            if currentMilestone?.id == item.id,
               let next = activePlan.milestones.first(where: { !done.contains($0.id) }) {
                progress.selectedMilestoneByPlan[activePlan.id] = next.id
            }
        }
        progress.completedByPlan[activePlan.id] = Array(done).sorted()
        store.saveProgress(progress)
    }

    func toggleSubtask(_ subtask: SubtaskItem, in milestone: MilestoneItem) {
        var doneSubs = completedSubtaskSet
        if doneSubs.contains(subtask.id) {
            doneSubs.remove(subtask.id)
        } else {
            doneSubs.insert(subtask.id)
        }
        progress.completedSubtasksByPlan[activePlan.id] = Array(doneSubs).sorted()
        store.saveProgress(progress)

        // Check if every subtask of this milestone is now done
        let allSubs = subtasks(for: milestone)
        if !allSubs.isEmpty && allSubs.allSatisfy({ doneSubs.contains($0.id) }) && !completedSet.contains(milestone.id) {
            showToast("全部子任务已完成，可勾选完成本 Milestone")
        }
    }

    func addCustomSubtask(title: String, to milestone: MilestoneItem) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var planMap = progress.customSubtasksByPlan[activePlan.id] ?? [:]
        var list = planMap[milestone.id] ?? []
        list.append(
            SubtaskItem(
                id: "custom-\(UUID().uuidString.prefix(8))",
                title: trimmed,
                minutes: nil
            )
        )
        planMap[milestone.id] = list
        progress.customSubtasksByPlan[activePlan.id] = planMap
        store.saveProgress(progress)
    }

    func deleteCustomSubtask(_ subtaskId: String, from milestone: MilestoneItem) {
        guard var planMap = progress.customSubtasksByPlan[activePlan.id],
              var list = planMap[milestone.id] else { return }
        list.removeAll { $0.id == subtaskId }
        planMap[milestone.id] = list
        progress.customSubtasksByPlan[activePlan.id] = planMap
        store.saveProgress(progress)
    }

    func isCustomSubtask(_ subtaskId: String, in milestone: MilestoneItem) -> Bool {
        (progress.customSubtasksByPlan[activePlan.id]?[milestone.id] ?? [])
            .contains { $0.id == subtaskId }
    }

    func switchPlan(to planId: String) {
        guard plans.contains(where: { $0.id == planId }) else { return }
        stopToIdle()
        progress.activePlanId = planId
        store.saveProgress(progress)
    }

    func reloadPlansFromDisk() {
        plans = store.loadAllPlans()
        if !plans.contains(where: { $0.id == progress.activePlanId }), let first = plans.first {
            progress.activePlanId = first.id
            store.saveProgress(progress)
        }
        showToast("已刷新本地计划列表")
    }

    func copyMCPConfigToPasteboard() {
        let mcpBin = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/planbar-mcp").path
        let snippet = """
        {
          "mcpServers": {
            "planbar": {
              "command": "\(mcpBin)"
            }
          }
        }
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snippet, forType: .string)
        showToast("已复制 Agent MCP 配置")
    }

    func importStudyPlan() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.title = "导入 Study Plan (.json 或 .md)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json, .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let plan = try store.importPlanFile(from: url)
            plans = store.loadAllPlans()
            switchPlan(to: plan.id)
            showToast("已导入「\(plan.title)」(\(plan.milestones.count) 个里程碑)")
        } catch {
            showToast("导入失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Time Overview & Study Activity Analytics

    var minutesByDate: [String: Int] {
        var map: [String: Int] = [:]
        for s in progress.sessions {
            map[s.date, default: 0] += s.minutes
        }
        return map
    }

    var todayMinutes: Int {
        minutesByDate[DateUtil.dateKey()] ?? 0
    }

    var thisWeekMinutes: Int {
        let start = DateUtil.startOfWeekKey()
        let map = minutesByDate
        return (0..<7).reduce(0) { acc, offset in
            acc + (map[DateUtil.addDays(start, offset)] ?? 0)
        }
    }

    var totalMinutes: Int {
        progress.sessions.reduce(0) { $0 + $1.minutes }
    }

    func focusedMinutes(for milestoneId: String) -> Int {
        progress.sessions
            .filter { $0.planId == activePlan.id && $0.milestoneId == milestoneId }
            .reduce(0) { $0 + $1.minutes }
    }

    var activityGrid84Days: [ActivityDay] {
        let today = DateUtil.dateKey()
        let map = minutesByDate
        return (0..<84).reversed().map { offset in
            let key = DateUtil.addDays(today, -offset)
            return ActivityDay(dateKey: key, minutes: map[key] ?? 0)
        }
    }

    var activePlanTagBreakdown: [TagSummary] {
        var map: [String: Int] = [:]
        for s in progress.sessions where s.planId == activePlan.id {
            if let tag = s.tag, !tag.isEmpty {
                map[tag, default: 0] += s.minutes
            }
        }
        return map
            .map { TagSummary(tag: $0.key, minutes: $0.value) }
            .sorted { $0.minutes > $1.minutes }
    }

    // MARK: - Subtle macOS Notification

    private var canUseNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    private func requestNotificationPermission() async {
        guard canUseNotifications else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    private func sendGentleNotification(title: String, body: String) {
        guard canUseNotifications else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    private func showToast(_ text: String) {
        toastMessage = text
        Task {
            try? await Task.sleep(for: .seconds(2.8))
            if self.toastMessage == text {
                self.toastMessage = nil
            }
        }
    }
}
