import AppKit
import PlanBarCore
import SwiftUI

enum SidebarSelection: Hashable {
    case overview
    case milestone(String)
}

enum MilestoneFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case todo = "未完成"
    case done = "已完成"

    var id: String { rawValue }
}

/// Pure "Mac-assed" NavigationSplitView workspace (Apple Notes / Things 3 / Reminders HIG).
struct DesktopWorkspaceView: View {
    @Bindable var engine: FocusEngine

    @State private var selection: SidebarSelection? = nil
    @State private var filter: MilestoneFilter = .all
    @State private var searchText: String = ""

    private var selectedMilestone: MilestoneItem? {
        if case .milestone(let id) = selection {
            return engine.activePlan.milestones.first { $0.id == id }
        }
        return nil
    }

    var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 250, ideal: 280, max: 350)
        } detail: {
            detailContent
        }
        .navigationTitle(engine.activePlan.title)
        .navigationSubtitle(
            engine.hasPlans
                ? "\(engine.completedCount) / \(engine.totalCount) 已完成 · 今日 \(DateUtil.formatDuration(engine.todayMinutes))"
                : "未导入计划 · 今日 \(DateUtil.formatDuration(engine.todayMinutes))"
        )
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Menu {
                    Section("学习计划") {
                        if engine.plans.isEmpty {
                            Text("暂无学习计划")
                        } else {
                            ForEach(engine.plans) { plan in
                                Button {
                                    engine.switchPlan(to: plan.id)
                                    syncSelectionToCurrentMilestone()
                                } label: {
                                    if plan.id == engine.activePlan.id {
                                        Label(plan.title, systemImage: "checkmark")
                                    } else {
                                        Text(plan.title)
                                    }
                                }
                            }
                        }
                    }
                    Divider()
                    Button("导入 Study Plan (.json / .md)...") {
                        engine.importStudyPlan()
                        syncSelectionToCurrentMilestone()
                    }
                    Button("在 Finder 中打开 plans 文件夹") {
                        NSWorkspace.shared.open(engine.store.plansDir)
                    }
                    Button("刷新本地计划") {
                        engine.reloadPlansFromDisk()
                    }
                    Divider()
                    Button("复制 Agent MCP 配置") {
                        engine.copyMCPConfigToPasteboard()
                    }
                } label: {
                    Label("计划", systemImage: "square.stack.3d.up")
                }
                .help("切换或导入 Study Plan")
            }

            ToolbarItem(placement: .automatic) {
                Picker("筛选", selection: $filter) {
                    ForEach(MilestoneFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 168)
            }

            ToolbarItem(placement: .primaryAction) {
                toolbarFocusControl
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = engine.toastMessage {
                Text(toast)
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
                    .padding(.bottom, 16)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: engine.toastMessage)
        .onAppear {
            if selection == nil {
                syncSelectionToCurrentMilestone()
            }
        }
        .onChange(of: engine.activePlan.id) { _, _ in
            syncSelectionToCurrentMilestone()
        }
        .onChange(of: engine.currentMilestone?.id) { _, newId in
            if case .milestone = selection, let newId {
                selection = .milestone(newId)
            }
        }
    }

    // MARK: - Pure Native macOS Sidebar

    private var sidebarContent: some View {
        List(selection: $selection) {
            Section {
                Label("时间总览与活动", systemImage: "chart.bar")
                    .badge(engine.todayMinutes > 0 ? DateUtil.formatDuration(engine.todayMinutes) : nil)
                    .tag(SidebarSelection.overview)
            }

            if engine.hasPlans {
                ForEach(filteredPhaseGroups) { group in
                    Section(group.name) {
                        ForEach(group.items) { item in
                            sidebarMilestoneRow(item)
                                .tag(SidebarSelection.milestone(item.id))
                        }
                    }
                }
            } else {
                Section("学习计划") {
                    Button {
                        engine.importStudyPlan()
                        syncSelectionToCurrentMilestone()
                    } label: {
                        Label("导入计划 (.md / .json)...", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $searchText, placement: .sidebar, prompt: "搜索")
    }

    private func sidebarMilestoneRow(_ item: MilestoneItem) -> some View {
        let isDone = engine.completedSet.contains(item.id)
        let sub = engine.subtaskStats(for: item)
        let isFocusingThis = (engine.phase == .focusing || engine.phase == .paused)
            && engine.currentMilestone?.id == item.id

        return HStack(spacing: 8) {
            statusIcon(isDone: isDone, subDone: sub.done, subTotal: sub.total)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13.5))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? Color.primary.opacity(0.55) : Color.primary)
                    .lineLimit(1)

                if item.tag != nil || sub.total > 0 || isFocusingThis {
                    HStack(spacing: 5) {
                        if let tag = item.tag {
                            Text(tag)
                        }
                        if sub.total > 0 {
                            Text("\(sub.done)/\(sub.total)")
                                .monospacedDigit()
                        }
                        if isFocusingThis {
                            Text("· 专注中")
                                .foregroundStyle(Color(nsColor: .linkColor))
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary.opacity(0.65))
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func statusIcon(isDone: Bool, subDone: Int, subTotal: Int) -> some View {
        if isDone {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.green)
        } else if subTotal > 0 && subDone > 0 {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.28), lineWidth: 1.6)
                Circle()
                    .trim(from: 0, to: Double(subDone) / Double(subTotal))
                    .stroke(Color(nsColor: .linkColor), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
        } else {
            Image(systemName: "circle")
                .font(.system(size: 14))
                .foregroundStyle(.primary.opacity(0.50))
        }
    }

    // MARK: - Detail View

    @ViewBuilder
    private var detailContent: some View {
        switch selection {
        case .overview:
            DesktopOverviewView(engine: engine) { milestone in
                engine.selectMilestone(milestone)
                selection = .milestone(milestone.id)
            }
        case .milestone:
            if let milestone = selectedMilestone {
                MilestoneDetailView(engine: engine, milestone: milestone)
            } else {
                emptyOnboardingView
            }
        case nil:
            if engine.hasPlans {
                DesktopOverviewView(engine: engine) { milestone in
                    engine.selectMilestone(milestone)
                    selection = .milestone(milestone.id)
                }
            } else {
                emptyOnboardingView
            }
        }
    }

    private var emptyOnboardingView: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.primary.opacity(0.55))

            VStack(spacing: 6) {
                Text("还没有学习计划")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.primary)

                Text("导入本地 Markdown / JSON 计划，或把 MCP 配置交给你的 AI Agent 自动生成。\n你也可以直接点击右上角或菜单栏图标开始专注计时。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary.opacity(0.70))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 420)
            }

            HStack(spacing: 10) {
                Button {
                    engine.importStudyPlan()
                    syncSelectionToCurrentMilestone()
                } label: {
                    Label("导入计划 (.md / .json)", systemImage: "square.and.arrow.down")
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)

                Button {
                    engine.copyMCPConfigToPasteboard()
                } label: {
                    Label("复制 Agent MCP 配置", systemImage: "doc.on.doc")
                }
                .controlSize(.large)
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)

            Button("在 Finder 中打开 plans 文件夹") {
                NSWorkspace.shared.open(engine.store.plansDir)
            }
            .buttonStyle(.link)
            .font(.system(size: 12.5))
            .foregroundStyle(Color(nsColor: .linkColor))
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Native Unified Toolbar Focus Control (macOS 26 renders native Liquid Glass automatically!)

    @ViewBuilder
    private var toolbarFocusControl: some View {
        switch engine.phase {
        case .focusing:
            Button {
                engine.pauseFocus()
            } label: {
                Label(DateUtil.formatClock(engine.secondsLeft), systemImage: "pause.fill")
                    .monospacedDigit()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .help("暂停专注 (⌘↩)")

        case .paused:
            ControlGroup {
                Button {
                    engine.startFocus()
                } label: {
                    Label(DateUtil.formatClock(engine.secondsLeft), systemImage: "play.fill")
                        .monospacedDigit()
                }
                .keyboardShortcut(.return, modifiers: .command)

                Button {
                    engine.stopToIdle()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .help("结束本轮")
            }

        case .breaking:
            Button {
                engine.continueNextFocus()
            } label: {
                Label("休息 \(DateUtil.formatClock(engine.secondsLeft))", systemImage: "cup.and.saucer")
                    .monospacedDigit()
            }
            .help("点击跳过休息并开始下一轮")

        case .sessionComplete:
            ControlGroup {
                Button("休息 5 分钟") {
                    engine.startBreak()
                }
                Button("继续") {
                    engine.continueNextFocus()
                }
            }

        case .idle:
            Button {
                if let m = selectedMilestone {
                    engine.startFocus(on: m)
                } else {
                    engine.startFocus()
                }
            } label: {
                Label("专注 \(DateUtil.formatClock(engine.focusSeconds))", systemImage: "play.fill")
                    .monospacedDigit()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .help("开始专注 (⌘↩)")
        }
    }

    private var filteredPhaseGroups: [PhaseGroup] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return engine.phaseGroups.compactMap { group in
            let items = group.items.filter { item in
                let isDone = engine.completedSet.contains(item.id)
                switch filter {
                case .all: break
                case .todo: if isDone { return false }
                case .done: if !isDone { return false }
                }
                if q.isEmpty { return true }
                return item.title.lowercased().contains(q)
                    || (item.tag?.lowercased().contains(q) ?? false)
                    || (item.phase?.lowercased().contains(q) ?? false)
            }
            return items.isEmpty ? nil : PhaseGroup(name: group.name, items: items)
        }
    }

    private func syncSelectionToCurrentMilestone() {
        if let cur = engine.currentMilestone {
            selection = .milestone(cur.id)
        } else {
            selection = nil
        }
    }
}
