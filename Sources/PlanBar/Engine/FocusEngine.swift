import AppKit
import Foundation
import Observation
import PlanBarCore
import UniformTypeIdentifiers
import UserNotifications

enum TimerPhase: Equatable {
    case idle
    case focusing
    case paused
    case sessionComplete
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

/// Calm "Up Next" runway item (strictly capped at 2-3 items in the Now stage).
enum FocusStepItem: Identifiable, Hashable {
    case subtask(milestone: MilestoneItem, subtask: SubtaskItem)
    case milestone(milestone: MilestoneItem, pinned: Bool)

    var id: String {
        switch self {
        case let .subtask(m, s): return "sub:\(m.id):\(s.id)"
        case let .milestone(m, _): return "ms:\(m.id)"
        }
    }

    var title: String {
        switch self {
        case let .subtask(_, s): return s.title
        case let .milestone(m, _): return m.title
        }
    }

    var subtitle: String? {
        switch self {
        case let .subtask(m, _): return m.title
        case let .milestone(m, pinned):
            if pinned { return "今日跑道" }
            return m.phase
        }
    }

    var estimatedMinutes: Int? {
        switch self {
        case let .subtask(_, s): return s.minutes
        case .milestone: return nil
        }
    }
}

/// Pure-local Focus & Calm Single-Step Study Engine.
/// Defaults: 25 min Focus + 5 min Break + gentle singing-bowl chime.
@MainActor
@Observable
final class FocusEngine {
    static let shared = FocusEngine()
    static let breakSeconds = 5 * 60

    let store = LocalPlanStore()

    var plans: [StudyPlan] = []
    var progress: LocalProgress
    var phase: TimerPhase = .idle
    var secondsLeft: Int = 25 * 60
    var currentRoundSeconds: Int = 25 * 60
    var lastCompletedMinutes: Int = 25
    var toastMessage: String? = nil

    private var timerTask: Task<Void, Never>? = nil

    var focusMinutes: Int {
        max(5, min(120, progress.focusMinutes))
    }

    var focusSeconds: Int {
        focusMinutes * 60
    }

    var gentleChimeEnabled: Bool {
        progress.gentleChimeEnabled
    }

    var ambientScene: AmbientScene {
        AmbientScene(rawValue: progress.ambientScene) ?? .autumn
    }

    var customVideoURL: URL? {
        guard let path = progress.customVideoPath, !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path)
    }

    var ambientSoundEnabled: Bool = false

    func setAmbientScene(_ scene: AmbientScene) {
        if scene == .video && (customVideoURL == nil || !FileManager.default.fileExists(atPath: customVideoURL!.path)) {
            pickCustomBackgroundVideo()
            return
        }
        progress.ambientScene = scene.rawValue
        store.saveProgress(progress)
        if ambientSoundEnabled {
            AmbientSoundEngine.shared.setScene(scene)
        }
    }

    func setCustomVideoURL(_ url: URL) {
        progress.customVideoPath = url.path
        progress.ambientScene = AmbientScene.video.rawValue
        store.saveProgress(progress)
        if ambientSoundEnabled {
            AmbientSoundEngine.shared.setScene(.video)
        }
        showToast("已设置背景视频：\(url.lastPathComponent)")
    }

    func pickCustomBackgroundVideo() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.title = "选择循环背景视频 (.mp4 / .mov)"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setCustomVideoURL(url)
    }

    func toggleAmbientSound() {
        ambientSoundEnabled.toggle()
        AmbientSoundEngine.shared.setEnabled(ambientSoundEnabled, scene: ambientScene)
        if ambientSoundEnabled {
            showToast("已开启氛围白噪：\(ambientScene.soundLabel)")
        } else {
            showToast("已关闭氛围白噪")
        }
    }

    func setFocusMinutes(_ minutes: Int) {
        let clamped = max(5, min(120, minutes))
        progress.focusMinutes = clamped
        if phase == .idle || phase == .sessionComplete {
            secondsLeft = clamped * 60
            currentRoundSeconds = clamped * 60
        }
        store.saveProgress(progress)
    }

    func toggleGentleChime() {
        progress.gentleChimeEnabled.toggle()
        store.saveProgress(progress)
        if progress.gentleChimeEnabled {
            GentleChime.shared.playFocusComplete()
            showToast("已开启专注结束轻钵音")
        } else {
            showToast("已静音（仅保留视觉与系统通知）")
        }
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
        let initSecs = max(5, min(120, loadedProgress.focusMinutes)) * 60
        self.secondsLeft = initSecs
        self.currentRoundSeconds = initSecs
        self.lastCompletedMinutes = loadedProgress.focusMinutes
        observeAgentIPC()
        Task { await requestNotificationPermission() }
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            ScenePlayerPool.shared.prewarmBuiltInScenesIfNeeded()
        }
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
            let customSummary = info?["summary"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.plans = self.store.loadAllPlans()
                self.progress = self.store.loadProgress()
                if !self.plans.contains(where: { $0.id == self.progress.activePlanId }) {
                    self.progress.activePlanId = self.plans.first?.id ?? ""
                }
                if let customSummary, !customSummary.isEmpty {
                    self.showToast("Agent：\(customSummary)")
                } else if let updatedPlanId, let plan = self.plans.first(where: { $0.id == updatedPlanId }) {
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
            let subtaskId = info?["subtaskId"] as? String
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
                if let subtaskId {
                    self.progress.selectedSubtaskByPlan[self.activePlan.id] = subtaskId
                } else if milestoneId != nil {
                    self.progress.selectedSubtaskByPlan.removeValue(forKey: self.activePlan.id)
                }
                switch action {
                case "start_focus":
                    self.startFocus(on: self.currentMilestone, subtask: self.activeSubtask)
                    self.showToast("Agent 已启动 \(self.focusMinutes) 分钟专注")
                case "pause":
                    self.pauseFocus()
                case "stop":
                    self.stopToIdle()
                case "start_break":
                    self.startBreak()
                case "complete_step":
                    self.completeCurrentStepAndAdvance()
                case "complete_milestone":
                    self.showToast("Agent 已更新完成状态")
                default:
                    break
                }
            }
        }
    }

    // MARK: - Current Plan, Phases, Active Step & Calm "Up Next" Runway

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

    var todayQueueIds: [String] {
        progress.todayQueueByPlan[activePlan.id] ?? []
    }

    func isPinnedToday(_ milestoneId: String) -> Bool {
        todayQueueIds.contains(milestoneId)
    }

    func togglePinnedToday(_ milestone: MilestoneItem) {
        var list = todayQueueIds
        if let idx = list.firstIndex(of: milestone.id) {
            list.remove(at: idx)
            showToast("已移出今日跑道")
        } else {
            list.append(milestone.id)
            showToast("已加入今日跑道：\(milestone.title)")
        }
        progress.todayQueueByPlan[activePlan.id] = list
        store.saveProgress(progress)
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
        // Prefer first uncompleted pinned Today milestone
        for pinnedId in todayQueueIds {
            if let found = items.first(where: { $0.id == pinnedId && !completedSet.contains($0.id) }) {
                return found
            }
        }
        return items.first { !completedSet.contains($0.id) } ?? items.last
    }

    /// The minimal executable step on the calm center stage (Active Subtask if available).
    var activeSubtask: SubtaskItem? {
        guard let m = currentMilestone else { return nil }
        let subs = subtasks(for: m)
        guard !subs.isEmpty else { return nil }

        if let selId = progress.selectedSubtaskByPlan[activePlan.id],
           let exact = subs.first(where: { $0.id == selId }) {
            return exact
        }
        return subs.first { !completedSubtaskSet.contains($0.id) }
    }

    var activeFocusTitle: String {
        if let sub = activeSubtask {
            return sub.title
        }
        if let m = currentMilestone {
            return m.title
        }
        return "自由专注"
    }

    var activeFocusContext: String? {
        guard let m = currentMilestone else { return nil }
        if activeSubtask != nil {
            if let tag = m.tag, !tag.isEmpty {
                return "\(tag) · \(m.title)"
            }
            return m.title
        }
        switch (m.phase, m.tag) {
        case let (p?, t?): return "\(p) · \(t)"
        case let (p?, nil): return p
        case let (nil, t?): return t
        default: return activePlan.title
        }
    }

    var activeStepProgressLabel: String? {
        guard let m = currentMilestone else { return nil }
        let subs = subtasks(for: m)
        guard !subs.isEmpty else { return nil }
        let done = subs.filter { completedSubtaskSet.contains($0.id) }.count
        if let cur = activeSubtask, let idx = subs.firstIndex(where: { $0.id == cur.id }) {
            return "第 \(idx + 1) / \(subs.count) 步 · 已完成 \(done)"
        }
        return "已完成 \(done) / \(subs.count) 步"
    }

    /// Calm "Up Next" runway strictly limited to 3 upcoming items so you never face a wall of 48 tasks.
    var upNextSteps: [FocusStepItem] {
        var result: [FocusStepItem] = []
        let limit = 3
        let curM = currentMilestone
        let curSub = activeSubtask

        // 1. Remaining uncompleted subtasks of the current milestone
        if let m = curM {
            let remainingSubs = subtasks(for: m).filter { sub in
                !completedSubtaskSet.contains(sub.id) && sub.id != curSub?.id
            }
            for sub in remainingSubs {
                result.append(.subtask(milestone: m, subtask: sub))
                if result.count >= limit { return result }
            }
        }

        // 2. Pinned "Today" milestones (excluding current)
        var includedMilestoneIds = Set<String>()
        if let id = curM?.id { includedMilestoneIds.insert(id) }

        for pinnedId in todayQueueIds {
            guard !includedMilestoneIds.contains(pinnedId),
                  let m = activePlan.milestones.first(where: { $0.id == pinnedId }),
                  !completedSet.contains(m.id) else { continue }
            result.append(.milestone(milestone: m, pinned: true))
            includedMilestoneIds.insert(m.id)
            if result.count >= limit { return result }
        }

        // 3. Natural next uncompleted milestones in the plan
        for m in activePlan.milestones {
            guard !includedMilestoneIds.contains(m.id),
                  !completedSet.contains(m.id) else { continue }
            result.append(.milestone(milestone: m, pinned: false))
            includedMilestoneIds.insert(m.id)
            if result.count >= limit { return result }
        }

        return result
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
            let total = max(1, currentRoundSeconds)
            return min(1.0, max(0.0, Double(total - secondsLeft) / Double(total)))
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

    // MARK: - Focus, Flowtime Extension & Break Controls

    func startFocus(on milestone: MilestoneItem? = nil, subtask: SubtaskItem? = nil) {
        if let milestone {
            progress.selectedMilestoneByPlan[activePlan.id] = milestone.id
            if let subtask {
                progress.selectedSubtaskByPlan[activePlan.id] = subtask.id
            } else {
                progress.selectedSubtaskByPlan.removeValue(forKey: activePlan.id)
            }
            store.saveProgress(progress)
            stopLoop()
            currentRoundSeconds = focusSeconds
            secondsLeft = focusSeconds
        } else {
            stopLoop()
            if phase != .paused {
                currentRoundSeconds = focusSeconds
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
        currentRoundSeconds = focusSeconds
        secondsLeft = focusSeconds
    }

    func startBreak() {
        stopLoop()
        currentRoundSeconds = Self.breakSeconds
        secondsLeft = Self.breakSeconds
        phase = .breaking
        runCountdownLoop(onFinish: { [weak self] in
            self?.handleBreakCompleted()
        })
    }

    func extendFocus(minutes: Int = 10) {
        let secs = max(1, minutes) * 60
        stopLoop()
        currentRoundSeconds = secs
        secondsLeft = secs
        phase = .focusing
        runCountdownLoop(onFinish: { [weak self] in
            self?.handleFocusCompleted()
        })
    }

    func continueNextFocus() {
        stopLoop()
        currentRoundSeconds = focusSeconds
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
        let sub = activeSubtask
        let mins = max(1, Int(round(Double(currentRoundSeconds) / 60.0)))
        lastCompletedMinutes = mins

        let session = StudySession(
            id: UUID().uuidString,
            date: DateUtil.dateKey(),
            timestamp: Date(),
            planId: activePlan.id,
            milestoneId: m?.id,
            milestoneTitle: m?.title ?? activePlan.title,
            subtaskId: sub?.id,
            subtaskTitle: sub?.title,
            tag: m?.tag,
            minutes: mins
        )
        progress.sessions.insert(session, at: 0)
        store.saveProgress(progress)

        if gentleChimeEnabled {
            GentleChime.shared.playFocusComplete()
        }

        let stepName = sub?.title ?? m?.title ?? "本轮专注"
        sendGentleNotification(
            title: "专注结束 · +\(mins) 分钟",
            body: "\(stepName) — 完成了吗？可勾选进入下一步、顺延 10 分钟或休息 5 分钟。"
        )
    }

    private func handleBreakCompleted() {
        phase = .idle
        currentRoundSeconds = focusSeconds
        secondsLeft = focusSeconds
        if gentleChimeEnabled {
            GentleChime.shared.playBreakComplete()
        }
        sendGentleNotification(
            title: "5 分钟休息结束",
            body: "准备继续：\(activeFocusTitle)"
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

    // MARK: - Selection & Step-Level Completion

    func selectMilestone(_ item: MilestoneItem) {
        progress.selectedMilestoneByPlan[activePlan.id] = item.id
        progress.selectedSubtaskByPlan.removeValue(forKey: activePlan.id)
        if phase == .sessionComplete {
            phase = .idle
            currentRoundSeconds = focusSeconds
            secondsLeft = focusSeconds
        }
        store.saveProgress(progress)
    }

    func selectSubtask(_ subtask: SubtaskItem, in milestone: MilestoneItem) {
        progress.selectedMilestoneByPlan[activePlan.id] = milestone.id
        progress.selectedSubtaskByPlan[activePlan.id] = subtask.id
        if phase == .sessionComplete {
            phase = .idle
            currentRoundSeconds = focusSeconds
            secondsLeft = focusSeconds
        }
        store.saveProgress(progress)
    }

    func focusStep(_ step: FocusStepItem) {
        switch step {
        case let .subtask(m, s):
            selectSubtask(s, in: m)
        case let .milestone(m, _):
            selectMilestone(m)
        }
    }

    /// Completes the current minimal unit on stage (activeSubtask if present, else currentMilestone) and smoothly slides to the next step.
    func completeCurrentStepAndAdvance() {
        guard let m = currentMilestone else { return }

        if let sub = activeSubtask {
            var doneSubs = completedSubtaskSet
            doneSubs.insert(sub.id)
            progress.completedSubtasksByPlan[activePlan.id] = Array(doneSubs).sorted()

            let remaining = subtasks(for: m).filter { !doneSubs.contains($0.id) }
            if let nextSub = remaining.first {
                progress.selectedSubtaskByPlan[activePlan.id] = nextSub.id
                showToast("已完成这一步 → 下一步：\(nextSub.title)")
            } else {
                // Every subtask of this milestone is done -> gently complete milestone & advance!
                var doneMs = completedSet
                doneMs.insert(m.id)
                progress.completedByPlan[activePlan.id] = Array(doneMs).sorted()
                progress.todayQueueByPlan[activePlan.id]?.removeAll { $0 == m.id }
                progress.selectedSubtaskByPlan.removeValue(forKey: activePlan.id)

                if let nextM = nextUncompletedMilestone(afterExcluding: doneMs) {
                    progress.selectedMilestoneByPlan[activePlan.id] = nextM.id
                    showToast("「\(m.title)」全部完成！进入下一站：\(nextM.title)")
                } else {
                    showToast("恭喜完成全部计划！")
                }
            }

            if phase == .sessionComplete {
                phase = .idle
                currentRoundSeconds = focusSeconds
                secondsLeft = focusSeconds
            }
            store.saveProgress(progress)
        } else {
            completeAndAdvance(from: m)
        }
    }

    func completeAndAdvance(from milestone: MilestoneItem? = nil) {
        guard let target = milestone ?? currentMilestone else { return }
        var done = completedSet
        done.insert(target.id)
        progress.completedByPlan[activePlan.id] = Array(done).sorted()
        progress.todayQueueByPlan[activePlan.id]?.removeAll { $0 == target.id }
        progress.selectedSubtaskByPlan.removeValue(forKey: activePlan.id)

        if let next = nextUncompletedMilestone(afterExcluding: done) {
            progress.selectedMilestoneByPlan[activePlan.id] = next.id
            showToast("已完成，进入下一站：\(next.title)")
        } else {
            showToast("恭喜完成全部 Milestone！")
        }
        if phase == .sessionComplete {
            phase = .idle
            currentRoundSeconds = focusSeconds
            secondsLeft = focusSeconds
        }
        store.saveProgress(progress)
    }

    private func nextUncompletedMilestone(afterExcluding done: Set<String>) -> MilestoneItem? {
        for pinnedId in todayQueueIds {
            if let found = activePlan.milestones.first(where: { $0.id == pinnedId && !done.contains($0.id) }) {
                return found
            }
        }
        return activePlan.milestones.first { !done.contains($0.id) }
    }

    func toggleMilestoneDone(_ item: MilestoneItem) {
        var done = completedSet
        if done.contains(item.id) {
            done.remove(item.id)
        } else {
            done.insert(item.id)
            progress.todayQueueByPlan[activePlan.id]?.removeAll { $0 == item.id }
            if currentMilestone?.id == item.id,
               let next = nextUncompletedMilestone(afterExcluding: done) {
                progress.selectedMilestoneByPlan[activePlan.id] = next.id
                progress.selectedSubtaskByPlan.removeValue(forKey: activePlan.id)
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
            if progress.selectedSubtaskByPlan[activePlan.id] == subtask.id {
                let nextSub = subtasks(for: milestone).first { !doneSubs.contains($0.id) }
                if let nextSub {
                    progress.selectedSubtaskByPlan[activePlan.id] = nextSub.id
                } else {
                    progress.selectedSubtaskByPlan.removeValue(forKey: activePlan.id)
                }
            }
        }
        progress.completedSubtasksByPlan[activePlan.id] = Array(doneSubs).sorted()
        store.saveProgress(progress)

        let allSubs = subtasks(for: milestone)
        if !allSubs.isEmpty && allSubs.allSatisfy({ doneSubs.contains($0.id) }) && !completedSet.contains(milestone.id) {
            showToast("全部子任务已完成，可勾选完成本 Milestone")
        }
    }

    // MARK: - GUI Micro-CRUD (Create / Rename / Delete Tasks, Subtasks & Plans)

    func addMilestone(title: String, phase: String? = nil, tag: String? = nil) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let targetPlanId: String
        if !hasPlans {
            let newPlan = StudyPlan(id: "my-plan", title: "我的计划", milestones: [])
            try? store.savePlan(newPlan)
            targetPlanId = newPlan.id
            progress.activePlanId = newPlan.id
        } else {
            targetPlanId = activePlan.id
        }

        let newItem = MilestoneItem(
            id: "m-\(UUID().uuidString.prefix(8).lowercased())",
            title: trimmed,
            phase: (phase?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? phase : nil,
            tag: (tag?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? tag : nil
        )
        do {
            _ = try store.addMilestone(planId: targetPlanId, milestone: newItem)
            plans = store.loadAllPlans()
            progress.selectedMilestoneByPlan[targetPlanId] = newItem.id
            progress.selectedSubtaskByPlan.removeValue(forKey: targetPlanId)
            store.saveProgress(progress)
            showToast("已新建任务：\(trimmed)")
        } catch {
            showToast("新建失败：\(error.localizedDescription)")
        }
    }

    func renameMilestone(_ milestone: MilestoneItem, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != milestone.title else { return }
        do {
            _ = try store.updateMilestone(planId: activePlan.id, milestoneId: milestone.id, title: trimmed)
            plans = store.loadAllPlans()
            showToast("已重命名任务")
        } catch {
            showToast("重命名失败：\(error.localizedDescription)")
        }
    }

    func deleteMilestone(_ milestone: MilestoneItem) {
        let planId = activePlan.id
        let wasFocusingThis = (phase == .focusing || phase == .paused) && currentMilestone?.id == milestone.id
        do {
            _ = try store.deleteMilestone(planId: planId, milestoneId: milestone.id)
            plans = store.loadAllPlans()
            progress = store.loadProgress()
            if wasFocusingThis {
                stopToIdle()
            }
            showToast("已删除任务：\(milestone.title)")
        } catch {
            showToast("删除失败：\(error.localizedDescription)")
        }
    }

    func addCustomSubtask(title: String, to milestone: MilestoneItem) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var planMap = progress.customSubtasksByPlan[activePlan.id] ?? [:]
        var list = planMap[milestone.id] ?? []
        list.append(
            SubtaskItem(
                id: "custom-\(UUID().uuidString.prefix(8).lowercased())",
                title: trimmed,
                minutes: nil
            )
        )
        planMap[milestone.id] = list
        progress.customSubtasksByPlan[activePlan.id] = planMap
        store.saveProgress(progress)
    }

    /// Deletes ANY subtask (whether plan-defined or custom-added).
    func deleteSubtask(_ subtask: SubtaskItem, from milestone: MilestoneItem) {
        do {
            _ = try store.deleteSubtask(planId: activePlan.id, milestoneId: milestone.id, subtaskId: subtask.id)
            plans = store.loadAllPlans()
            progress = store.loadProgress()
            showToast("已删除子任务")
        } catch {
            showToast("删除失败：\(error.localizedDescription)")
        }
    }

    func deletePlan(_ plan: StudyPlan) {
        do {
            try store.deletePlan(id: plan.id)
            progress.completedByPlan.removeValue(forKey: plan.id)
            progress.completedSubtasksByPlan.removeValue(forKey: plan.id)
            progress.customSubtasksByPlan.removeValue(forKey: plan.id)
            progress.notesByPlan.removeValue(forKey: plan.id)
            progress.selectedMilestoneByPlan.removeValue(forKey: plan.id)
            progress.selectedSubtaskByPlan.removeValue(forKey: plan.id)
            progress.todayQueueByPlan.removeValue(forKey: plan.id)
            plans = store.loadAllPlans()
            progress.activePlanId = plans.first?.id ?? ""
            stopToIdle()
            store.saveProgress(progress)
            showToast("已删除计划：\(plan.title)")
        } catch {
            showToast("删除计划失败：\(error.localizedDescription)")
        }
    }

    func switchPlan(to planId: String) {
        guard plans.contains(where: { $0.id == planId }) else { return }
        stopToIdle()
        progress.activePlanId = planId
        store.saveProgress(progress)
    }

    func reloadPlansFromDisk() {
        plans = store.loadAllPlans()
        if !plans.contains(where: { $0.id == progress.activePlanId }) {
            progress.activePlanId = plans.first?.id ?? ""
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
        // If our gentle singing-bowl chime is enabled, keep macOS banner sound silent so sounds don't clash!
        content.sound = gentleChimeEnabled ? nil : .default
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
