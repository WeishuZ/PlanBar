import AppKit
import PlanBarCore
import SwiftUI

enum MilestoneFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case todo = "未完成"
    case done = "已完成"

    var id: String { rawValue }
}

/// Unified centered single-column Roadmap (⌘2) matching the exact calm proportion,
/// frosted atmospheric surface, and visual language of 此刻 (⌘1) and 回顾 (⌘3).
/// Zero NavigationSplitView -> zero toolbar jumping!
struct RoadmapView: View {
    @Bindable var engine: FocusEngine
    var onFocusNow: () -> Void

    @State private var drilledMilestoneId: String? = nil
    @State private var filter: MilestoneFilter = .all
    @State private var searchText: String = ""
    @State private var expandedPhases: Set<String> = []
    @State private var initializedExpansion = false

    // Native sheets / alerts for Micro-CRUD
    @State private var showNewMilestoneSheet = false
    @State private var newTitle = ""
    @State private var newPhase = ""
    @State private var newTag = ""

    @State private var renamingMilestone: MilestoneItem? = nil
    @State private var renameDraft = ""

    // Follows window's active ambient scene (frosted live video backdrop vs pure minimal native)
    private var isImmersive: Bool { engine.ambientScene.isImmersiveDark }

    private var primaryText: Color {
        isImmersive ? .white : .primary
    }

    private var secondaryText: Color {
        isImmersive ? Color.white.opacity(0.68) : Color.primary.opacity(0.64)
    }

    private var cardBackground: Color {
        isImmersive ? Color.black.opacity(0.24) : Color(nsColor: .controlBackgroundColor)
    }

    private var cardBorder: Color {
        isImmersive ? Color.white.opacity(0.13) : Color(nsColor: .separatorColor).opacity(0.75)
    }

    private var accentTint: Color {
        isImmersive ? engine.ambientScene.ringAccent : Color(nsColor: .linkColor)
    }

    private var drilledMilestone: MilestoneItem? {
        guard let id = drilledMilestoneId else { return nil }
        return engine.activePlan.milestones.first { $0.id == id }
    }

    private var pinnedTodayMilestones: [MilestoneItem] {
        engine.todayQueueIds.compactMap { id in
            engine.activePlan.milestones.first { $0.id == id && !engine.completedSet.contains($0.id) }
        }
    }

    var body: some View {
        Group {
            if let milestone = drilledMilestone {
                MilestoneDetailView(
                    engine: engine,
                    milestone: milestone,
                    onBack: {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            drilledMilestoneId = nil
                        }
                    },
                    onFocusNow: onFocusNow,
                    onRequestRename: { item in
                        renameDraft = item.title
                        renamingMilestone = item
                    }
                )
                .transition(.opacity)
            } else {
                roadmapCanvas
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: drilledMilestoneId)
        .onAppear {
            syncDefaultExpansion()
        }
        .onChange(of: engine.activePlan.id) { _, _ in
            drilledMilestoneId = nil
            initializedExpansion = false
            syncDefaultExpansion()
        }
        .onChange(of: engine.activePlan.milestones.count) { _, _ in
            if let id = drilledMilestoneId,
               !engine.activePlan.milestones.contains(where: { $0.id == id }) {
                drilledMilestoneId = nil
            }
        }
        .sheet(isPresented: $showNewMilestoneSheet) {
            newMilestoneSheet
        }
        .alert("重命名任务", isPresented: Binding(
            get: { renamingMilestone != nil },
            set: { if !$0 { renamingMilestone = nil } }
        )) {
            TextField("任务标题", text: $renameDraft)
            Button("保存") {
                if let m = renamingMilestone {
                    engine.renameMilestone(m, newTitle: renameDraft)
                }
                renamingMilestone = nil
            }
            Button("取消", role: .cancel) {
                renamingMilestone = nil
            }
        }
    }

    // MARK: - Centered Calm Roadmap Canvas (Matches Now & Overview rhythm)

    private var roadmapCanvas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Header & Progress Summary
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(engine.hasPlans ? engine.activePlan.title : "路线图")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(primaryText)
                        Text(
                            engine.hasPlans
                                ? "已完成 \(engine.completedCount) / \(engine.totalCount) 项 · 点击任意任务查看详情或展开子步骤"
                                : "导入学习计划 (.md / .json)，或点击右侧「+ 新建任务」开始"
                        )
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                    }
                    Spacer()

                    Button {
                        newTitle = ""
                        newPhase = engine.currentMilestone?.phase ?? ""
                        newTag = ""
                        showNewMilestoneSheet = true
                    } label: {
                        Label("新建任务", systemImage: "plus")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isImmersive ? .white : .primary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isImmersive ? Color.white.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
                                    .overlay(Capsule().stroke(cardBorder, lineWidth: 0.6))
                            )
                    }
                    .buttonStyle(.plain)
                }

                // Search & Filter Capsule Bar
                if engine.hasPlans {
                    HStack(spacing: 12) {
                        HStack(spacing: 7) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundStyle(secondaryText)
                            TextField("搜索任务、阶段或标签...", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                                .foregroundStyle(primaryText)
                            if !searchText.isEmpty {
                                Button {
                                    searchText = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(secondaryText)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(
                            Capsule()
                                .fill(cardBackground)
                                .overlay(Capsule().stroke(cardBorder, lineWidth: 0.5))
                        )

                        // Filter capsules
                        HStack(spacing: 2) {
                            ForEach(MilestoneFilter.allCases) { f in
                                let sel = filter == f
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        filter = f
                                    }
                                } label: {
                                    Text(f.rawValue)
                                        .font(.system(size: 12, weight: sel ? .medium : .regular))
                                        .foregroundStyle(sel ? primaryText : secondaryText)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule()
                                                .fill(sel ? (isImmersive ? Color.white.opacity(0.18) : Color.primary.opacity(0.10)) : Color.clear)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(
                            Capsule()
                                .fill(cardBackground)
                                .overlay(Capsule().stroke(cardBorder, lineWidth: 0.5))
                        )
                    }
                }

                // Empty state when no plans yet
                if !engine.hasPlans {
                    VStack(spacing: 14) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(secondaryText)
                        Text("还没有学习计划")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(primaryText)
                        HStack(spacing: 10) {
                            Button("导入计划 (.md / .json)") {
                                engine.importStudyPlan()
                            }
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)

                            Button("复制 Agent MCP 配置") {
                                engine.copyMCPConfigToPasteboard()
                            }
                            .controlSize(.large)
                            .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(cardBackground)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                    )
                } else {
                    // Pinned Today Runway Section (if any)
                    if !pinnedTodayMilestones.isEmpty && searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "sun.max.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.orange)
                                Text("今日跑道")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(primaryText.opacity(0.90))
                                Spacer()
                                Text("\(pinnedTodayMilestones.count) 项")
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(secondaryText)
                            }
                            .padding(.horizontal, 4)

                            VStack(spacing: 2) {
                                ForEach(pinnedTodayMilestones) { item in
                                    roadmapMilestoneRow(item, insideTodaySection: true)
                                }
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(cardBackground)
                                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 0.5))
                            )
                        }
                    }

                    // Collapsible Phase Cards
                    if filteredPhaseGroups.isEmpty {
                        Text("没有匹配的任务。")
                            .font(.system(size: 14))
                            .foregroundStyle(secondaryText)
                            .padding(.vertical, 24)
                    } else {
                        VStack(spacing: 12) {
                            ForEach(filteredPhaseGroups) { group in
                                phaseCard(group)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 22)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func phaseCard(_ group: PhaseGroup) -> some View {
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isOpen = isSearching || expandedPhases.contains(group.name)
        let doneInGroup = group.items.filter { engine.completedSet.contains($0.id) }.count

        return VStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    if expandedPhases.contains(group.name) {
                        expandedPhases.remove(group.name)
                    } else {
                        expandedPhases.insert(group.name)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(secondaryText)
                        .frame(width: 14)

                    Text(group.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(primaryText)
                        .lineLimit(1)

                    Spacer()

                    Text("\(doneInGroup) / \(group.items.count)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(doneInGroup == group.items.count && group.items.count > 0 ? Color(red: 0.52, green: 0.92, blue: 0.72) : secondaryText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                Rectangle()
                    .fill(cardBorder.opacity(0.75))
                    .frame(height: 0.5)
                    .padding(.horizontal, 12)

                VStack(spacing: 2) {
                    ForEach(group.items) { item in
                        roadmapMilestoneRow(item, insideTodaySection: false)
                    }
                }
                .padding(8)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(cardBackground)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(cardBorder, lineWidth: 0.5))
        )
    }

    private func roadmapMilestoneRow(_ item: MilestoneItem, insideTodaySection: Bool) -> some View {
        RoadmapRowView(
            item: item,
            isDone: engine.completedSet.contains(item.id),
            subStats: engine.subtaskStats(for: item),
            isPinned: engine.isPinnedToday(item.id),
            isOnStage: engine.currentMilestone?.id == item.id,
            insideTodaySection: insideTodaySection,
            isImmersive: isImmersive,
            accentTint: accentTint,
            onOpenDetail: {
                withAnimation(.easeInOut(duration: 0.18)) {
                    drilledMilestoneId = item.id
                }
            },
            onToggleDone: { engine.toggleMilestoneDone(item) },
            onFocusNow: {
                engine.selectMilestone(item)
                onFocusNow()
            },
            onTogglePin: { engine.togglePinnedToday(item) },
            onRename: {
                renameDraft = item.title
                renamingMilestone = item
            },
            onDelete: { engine.deleteMilestone(item) }
        )
    }

    // MARK: - New Milestone Sheet

    private var newMilestoneSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建任务")
                .font(.headline)

            TextField("任务标题（必填）", text: $newTitle)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 10) {
                TextField("阶段 / Phase（可选）", text: $newPhase)
                    .textFieldStyle(.roundedBorder)
                TextField("标签 / Tag（可选）", text: $newTag)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("取消") {
                    showNewMilestoneSheet = false
                }
                .keyboardShortcut(.cancelAction)

                Button("创建") {
                    engine.addMilestone(title: newTitle, phase: newPhase, tag: newTag)
                    if let ph = engine.currentMilestone?.phase {
                        expandedPhases.insert(ph)
                    } else {
                        expandedPhases.insert("Milestones")
                    }
                    showNewMilestoneSheet = false
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    // MARK: - Filtering & Smart Default Folding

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

    private func syncDefaultExpansion() {
        guard !initializedExpansion else { return }
        if let cur = engine.currentMilestone {
            expandedPhases = [cur.phase ?? "Milestones"]
            initializedExpansion = true
        } else if let first = engine.activePlan.milestones.first {
            expandedPhases = [first.phase ?? "Milestones"]
            initializedExpansion = true
        }
    }
}

private struct RoadmapRowView: View {
    let item: MilestoneItem
    let isDone: Bool
    let subStats: (done: Int, total: Int)
    let isPinned: Bool
    let isOnStage: Bool
    let insideTodaySection: Bool
    let isImmersive: Bool
    let accentTint: Color

    let onOpenDetail: () -> Void
    let onToggleDone: () -> Void
    let onFocusNow: () -> Void
    let onTogglePin: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @State private var hovered = false

    private var primaryText: Color { isImmersive ? .white : .primary }
    private var secondaryText: Color { isImmersive ? Color.white.opacity(0.62) : Color.primary.opacity(0.62) }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onToggleDone) {
                statusIcon
            }
            .buttonStyle(.plain)

            Button(action: onOpenDetail) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 14, weight: isOnStage ? .medium : .regular))
                            .strikethrough(isDone)
                            .foregroundStyle(isDone ? primaryText.opacity(0.48) : primaryText)
                            .lineLimit(1)

                        if item.tag != nil || subStats.total > 0 || isOnStage || (isPinned && !insideTodaySection) {
                            HStack(spacing: 6) {
                                if let tag = item.tag {
                                    Text(tag)
                                }
                                if subStats.total > 0 {
                                    Text("\(subStats.done)/\(subStats.total) 步")
                                        .monospacedDigit()
                                }
                                if isPinned && !insideTodaySection {
                                    Text("· 今日")
                                        .foregroundStyle(.orange)
                                }
                                if isOnStage {
                                    Text("· 此刻舞台")
                                        .foregroundStyle(accentTint)
                                }
                            }
                            .font(.system(size: 11.5))
                            .foregroundStyle(secondaryText)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if hovered {
                HStack(spacing: 8) {
                    Button(action: onFocusNow) {
                        Image(systemName: "play.circle")
                            .font(.system(size: 14.5))
                            .foregroundStyle(accentTint)
                    }
                    .buttonStyle(.plain)
                    .help("放到此刻舞台")

                    Button(action: onTogglePin) {
                        Image(systemName: isPinned ? "sun.max.fill" : "sun.max")
                            .font(.system(size: 13))
                            .foregroundStyle(isPinned ? .orange : secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help(isPinned ? "移出今日跑道" : "加入今日跑道")

                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 12.5))
                            .foregroundStyle(secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("删除任务")
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5))
                    .foregroundStyle(secondaryText.opacity(0.55))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(
                    hovered
                        ? (isImmersive ? Color.white.opacity(0.09) : Color.primary.opacity(0.06))
                        : (isOnStage ? (isImmersive ? Color.white.opacity(0.05) : Color.accentColor.opacity(0.06)) : Color.clear)
                )
        )
        .onHover { hovered = $0 }
        .contextMenu {
            Button { onFocusNow() } label: { Label("放到此刻舞台", systemImage: "play.circle") }
            Button { onTogglePin() } label: {
                Label(isPinned ? "移出今日跑道" : "加入今日跑道", systemImage: isPinned ? "sun.max.fill" : "sun.max")
            }
            Button { onToggleDone() } label: {
                Label(isDone ? "标为未完成" : "标为已完成", systemImage: isDone ? "circle" : "checkmark.circle")
            }
            Divider()
            Button { onRename() } label: { Label("重命名...", systemImage: "pencil") }
            Button(role: .destructive) { onDelete() } label: { Label("删除任务", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        if isDone {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15))
                .foregroundStyle(Color(red: 0.48, green: 0.90, blue: 0.68))
        } else if subStats.total > 0 && subStats.done > 0 {
            ZStack {
                Circle()
                    .stroke(primaryText.opacity(0.26), lineWidth: 1.6)
                Circle()
                    .trim(from: 0, to: Double(subStats.done) / Double(subStats.total))
                    .stroke(accentTint, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 15, height: 15)
        } else {
            Image(systemName: "circle")
                .font(.system(size: 15))
                .foregroundStyle(primaryText.opacity(0.45))
        }
    }
}
