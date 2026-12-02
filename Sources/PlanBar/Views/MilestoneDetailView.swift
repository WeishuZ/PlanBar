import PlanBarCore
import SwiftUI

/// Unified atmospheric Milestone detail view (same centered 740pt visual grammar as Roadmap & Overview).
struct MilestoneDetailView: View {
    @Bindable var engine: FocusEngine
    let milestone: MilestoneItem
    var onBack: (() -> Void)? = nil
    var onFocusNow: () -> Void = {}
    var onRequestRename: (MilestoneItem) -> Void = { _ in }

    @Environment(\.openURL) private var openURL
    @State private var newSubtaskTitle: String = ""

    // Follows window's active ambient scene (frosted live video backdrop vs pure minimal native)
    private var isImmersive: Bool { engine.ambientScene.isImmersiveDark }
    private var primaryText: Color { isImmersive ? .white : .primary }
    private var secondaryText: Color { isImmersive ? Color.white.opacity(0.68) : Color.primary.opacity(0.66) }
    private var cardBackground: Color { isImmersive ? Color.black.opacity(0.24) : Color(nsColor: .controlBackgroundColor) }
    private var cardBorder: Color { isImmersive ? Color.white.opacity(0.13) : Color(nsColor: .separatorColor).opacity(0.75) }
    private var linkTint: Color { isImmersive ? engine.ambientScene.ringAccent : Color(nsColor: .linkColor) }

    private var isDone: Bool { engine.completedSet.contains(milestone.id) }
    private var isPinnedToday: Bool { engine.isPinnedToday(milestone.id) }
    private var subtasks: [SubtaskItem] { engine.subtasks(for: milestone) }
    private var subStats: (done: Int, total: Int) { engine.subtaskStats(for: milestone) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Back breadcrumb & actions bar
                if let onBack {
                    HStack {
                        Button(action: onBack) {
                            HStack(spacing: 5) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text("返回路线图")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .foregroundStyle(secondaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(cardBackground)
                                    .overlay(Capsule().stroke(cardBorder, lineWidth: 0.5))
                            )
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.escape, modifiers: [])

                        Spacer()

                        Menu {
                            Button {
                                engine.togglePinnedToday(milestone)
                            } label: {
                                Label(
                                    isPinnedToday ? "移出今日跑道" : "加入今日跑道",
                                    systemImage: isPinnedToday ? "sun.max.fill" : "sun.max"
                                )
                            }

                            Button {
                                onRequestRename(milestone)
                            } label: {
                                Label("重命名任务...", systemImage: "pencil")
                            }

                            Divider()

                            Button(role: .destructive) {
                                engine.deleteMilestone(milestone)
                                onBack()
                            } label: {
                                Label("删除此任务", systemImage: "trash")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.system(size: 16))
                                .foregroundStyle(secondaryText)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("更多操作")
                    }
                }

                // Header Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        if let phase = milestone.phase {
                            Text(phase)
                        }
                        if let tag = milestone.tag {
                            Text("·")
                            Text(tag).fontWeight(.medium)
                        }
                        let spent = engine.focusedMinutes(for: milestone.id)
                        if spent > 0 {
                            Text("·")
                            Text("已专注 \(DateUtil.formatDuration(spent))")
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(secondaryText)

                    Text(milestone.title)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(primaryText)
                        .textSelection(.enabled)

                    if let subtitle = milestone.subtitle {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(secondaryText)
                    }

                    HStack(spacing: 10) {
                        if isImmersive {
                            Button {
                                engine.selectMilestone(milestone)
                                onFocusNow()
                            } label: {
                                Label("放到此刻舞台", systemImage: "play.fill")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Color(red: 0.06, green: 0.08, blue: 0.11))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 7.5)
                                    .background(Capsule().fill(Color.white.opacity(0.94)))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                engine.selectMilestone(milestone)
                                onFocusNow()
                            } label: {
                                Label("放到此刻舞台", systemImage: "play.fill")
                            }
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)
                        }

                        actionPill(
                            title: isPinnedToday ? "已在今日跑道" : "加入今日",
                            icon: isPinnedToday ? "sun.max.fill" : "sun.max"
                        ) {
                            engine.togglePinnedToday(milestone)
                        }

                        actionPill(
                            title: isDone ? "已完成" : "标为完成",
                            icon: isDone ? "checkmark.circle.fill" : "checkmark.circle"
                        ) {
                            engine.toggleMilestoneDone(milestone)
                        }
                    }
                    .padding(.top, 4)

                    if let summary = milestone.summary, !summary.isEmpty {
                        Rectangle()
                            .fill(cardBorder.opacity(0.75))
                            .frame(height: 0.5)
                            .padding(.vertical, 6)

                        Text(summary)
                            .font(.system(size: 14))
                            .lineSpacing(5)
                            .foregroundStyle(primaryText.opacity(0.92))
                            .textSelection(.enabled)
                    }
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(cardBackground)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                )

                // Related Links Card
                let links = milestone.resolvedLinks
                if !links.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("相关链接")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.88))

                        VStack(spacing: 3) {
                            ForEach(links) { link in
                                if let url = URL(string: link.url) {
                                    NativeLinkRow(link: link, isImmersive: isImmersive, linkTint: linkTint) {
                                        openURL(url)
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(cardBackground)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                    )
                }

                // Subtasks Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("子任务（最小专注步骤）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.88))
                        if subStats.total > 0 {
                            Text("\(subStats.done) / \(subStats.total)")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(secondaryText)
                        }
                        Spacer()
                        if subStats.total > 0 && subStats.done == subStats.total && !isDone {
                            Button("标记本任务完成 →") {
                                engine.completeAndAdvance(from: milestone)
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    if subStats.total > 0 {
                        ProgressView(value: Double(subStats.done) / Double(subStats.total))
                            .tint(subStats.done == subStats.total ? .green : linkTint)
                    }

                    VStack(spacing: 3) {
                        ForEach(subtasks) { sub in
                            NativeSubtaskRow(
                                sub: sub,
                                isDone: engine.completedSubtaskSet.contains(sub.id),
                                isActiveOnStage: engine.currentMilestone?.id == milestone.id && engine.activeSubtask?.id == sub.id,
                                isImmersive: isImmersive,
                                linkTint: linkTint,
                                onToggle: { engine.toggleSubtask(sub, in: milestone) },
                                onFocus: {
                                    engine.selectSubtask(sub, in: milestone)
                                    onFocusNow()
                                },
                                onDelete: { engine.deleteSubtask(sub, from: milestone) }
                            )
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(secondaryText)
                                .frame(width: 18)
                            TextField("添加子任务（回车保存）", text: $newSubtaskTitle)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14))
                                .foregroundStyle(primaryText)
                                .onSubmit {
                                    engine.addCustomSubtask(title: newSubtaskTitle, to: milestone)
                                    newSubtaskTitle = ""
                                }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(cardBackground)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                )

                // Notes Card
                VStack(alignment: .leading, spacing: 8) {
                    Text("笔记")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(primaryText.opacity(0.88))

                    ZStack(alignment: .topLeading) {
                        if engine.note(for: milestone.id).isEmpty {
                            Text("写下随手笔记或关键代码路径（本地自动保存，Agent 可读）...")
                                .font(.system(size: 14))
                                .foregroundStyle(primaryText.opacity(0.42))
                                .padding(.top, 2)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: Binding(
                            get: { engine.note(for: milestone.id) },
                            set: { engine.setNote($0, for: milestone.id) }
                        ))
                        .font(.system(size: 14))
                        .foregroundStyle(primaryText)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 110)
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(cardBackground)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                )
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 22)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func actionPill(title: String, icon: String, action: @escaping () -> Void) -> some View {
        if isImmersive {
            Button(action: action) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.90))
                .padding(.horizontal, 14)
                .padding(.vertical, 7.5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.11))
                        .overlay(Capsule().stroke(Color.white.opacity(0.20), lineWidth: 0.6))
                )
            }
            .buttonStyle(.plain)
        } else {
            Button(action: action) {
                Label(title, systemImage: icon)
            }
            .controlSize(.large)
            .buttonStyle(.bordered)
        }
    }
}

private struct NativeLinkRow: View {
    let link: ResourceLink
    let isImmersive: Bool
    let linkTint: Color
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 13))
                    .foregroundStyle(isImmersive ? Color.white.opacity(0.70) : .primary.opacity(0.7))
                    .frame(width: 18)

                Text(link.title)
                    .font(.system(size: 14))
                    .foregroundStyle(linkTint)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(shortHost(link.url))
                    .font(.system(size: 12))
                    .foregroundStyle(isImmersive ? Color.white.opacity(0.55) : .primary.opacity(0.60))
                    .lineLimit(1)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11))
                    .foregroundStyle(isImmersive ? Color.white.opacity(0.55) : .primary.opacity(0.60))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(hovered ? (isImmersive ? Color.white.opacity(0.08) : Color.primary.opacity(0.08)) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }

    private var iconName: String {
        switch link.kind {
        case "course": return "book.closed"
        case "github": return "arrow.triangle.pull"
        case "code": return "doc.text"
        default: return "link"
        }
    }

    private func shortHost(_ raw: String) -> String {
        guard let host = URL(string: raw)?.host else { return raw }
        return host.replacingOccurrences(of: "^www\\.", with: "", options: .regularExpression)
    }
}

private struct NativeSubtaskRow: View {
    let sub: SubtaskItem
    let isDone: Bool
    let isActiveOnStage: Bool
    let isImmersive: Bool
    let linkTint: Color
    let onToggle: () -> Void
    let onFocus: () -> Void
    let onDelete: () -> Void
    @State private var hovered = false

    private var primaryText: Color { isImmersive ? .white : .primary }
    private var secondaryText: Color { isImmersive ? Color.white.opacity(0.60) : Color.primary.opacity(0.62) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isDone ? Color(red: 0.48, green: 0.90, blue: 0.68) : primaryText.opacity(0.62))
            }
            .buttonStyle(.plain)

            Text(sub.title)
                .font(.system(size: 14, weight: isActiveOnStage ? .medium : .regular))
                .strikethrough(isDone)
                .foregroundStyle(isDone ? primaryText.opacity(0.50) : (isActiveOnStage ? linkTint : primaryText))
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            if let mins = sub.minutes {
                Text("\(mins)m")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(secondaryText)
            }

            if hovered {
                Button(action: onFocus) {
                    Image(systemName: "play.circle")
                        .font(.system(size: 13.5))
                        .foregroundStyle(linkTint)
                }
                .buttonStyle(.plain)
                .help("聚焦这一步")

                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(secondaryText)
                }
                .buttonStyle(.plain)
                .help("删除子任务")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(
                    isActiveOnStage
                        ? (isImmersive ? Color.white.opacity(0.08) : Color.accentColor.opacity(0.09))
                        : (hovered ? (isImmersive ? Color.white.opacity(0.07) : Color.primary.opacity(0.07)) : Color.clear)
                )
        )
        .onHover { hovered = $0 }
        .contextMenu {
            Button { onFocus() } label: { Label("放到此刻舞台", systemImage: "play.circle") }
            Button { onToggle() } label: {
                Label(isDone ? "标为未完成" : "标为已完成", systemImage: isDone ? "circle" : "checkmark.circle")
            }
            Divider()
            Button(role: .destructive) { onDelete() } label: { Label("删除子任务", systemImage: "trash") }
        }
    }
}
