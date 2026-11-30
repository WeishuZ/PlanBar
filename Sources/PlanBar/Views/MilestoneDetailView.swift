import PlanBarCore
import SwiftUI

/// High-legibility native macOS Milestone detail document (crisp in both Dark & Light mode).
struct MilestoneDetailView: View {
    @Bindable var engine: FocusEngine
    let milestone: MilestoneItem

    @Environment(\.openURL) private var openURL
    @State private var newSubtaskTitle: String = ""

    private var isDone: Bool {
        engine.completedSet.contains(milestone.id)
    }

    private var isFocusingThis: Bool {
        (engine.phase == .focusing || engine.phase == .paused)
            && engine.currentMilestone?.id == milestone.id
    }

    private var subtasks: [SubtaskItem] {
        engine.subtasks(for: milestone)
    }

    private var subStats: (done: Int, total: Int) {
        engine.subtaskStats(for: milestone)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Session Completed Banner
                if engine.phase == .sessionComplete {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("专注完成 · +\(engine.focusMinutes) 分钟")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text("休息 5 分钟、继续下一轮，或直接进入下一站。")
                                .font(.system(size: 12))
                                .foregroundStyle(.primary.opacity(0.72))
                        }
                        Spacer()
                        Button("休息 5 分钟") {
                            engine.startBreak()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("继续") {
                            engine.continueNextFocus()
                        }
                        .buttonStyle(.bordered)

                        Button("下一站") {
                            engine.completeAndAdvance(from: milestone)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
                    )
                }

                // Title & Native Controls Header
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        if let phase = milestone.phase {
                            Text(phase)
                        }
                        if let tag = milestone.tag {
                            Text("·")
                            Text(tag)
                                .fontWeight(.medium)
                        }
                        let spent = engine.focusedMinutes(for: milestone.id)
                        if spent > 0 {
                            Text("·")
                            Text("已专注 \(DateUtil.formatDuration(spent))")
                                .monospacedDigit()
                        }
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.primary.opacity(0.70))

                    Text(milestone.title)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)

                    if let subtitle = milestone.subtitle {
                        Text(subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary.opacity(0.72))
                    }

                    HStack(spacing: 10) {
                        if isFocusingThis {
                            Button {
                                if engine.phase == .focusing {
                                    engine.pauseFocus()
                                } else {
                                    engine.startFocus()
                                }
                            } label: {
                                Label(
                                    engine.phase == .focusing
                                        ? "暂停 \(DateUtil.formatClock(engine.secondsLeft))"
                                        : "继续 \(DateUtil.formatClock(engine.secondsLeft))",
                                    systemImage: engine.phase == .focusing ? "pause.fill" : "play.fill"
                                )
                                .monospacedDigit()
                            }
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)

                            Button("结束") {
                                engine.stopToIdle()
                            }
                            .controlSize(.large)
                            .buttonStyle(.bordered)
                        } else {
                            Button {
                                engine.startFocus(on: milestone)
                            } label: {
                                Label("开始专注 \(DateUtil.formatClock(engine.focusSeconds))", systemImage: "play.fill")
                                    .monospacedDigit()
                            }
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)
                        }

                        Button {
                            if isDone {
                                engine.toggleMilestoneDone(milestone)
                            } else {
                                engine.completeAndAdvance(from: milestone)
                            }
                        } label: {
                            Label(
                                isDone ? "已完成" : "完成并进入下一站",
                                systemImage: isDone ? "checkmark.circle.fill" : "checkmark.circle"
                            )
                        }
                        .controlSize(.large)
                        .buttonStyle(.bordered)
                        .keyboardShortcut("d", modifiers: [.command, .shift])
                    }
                    .padding(.top, 4)
                }

                // Body Summary
                if let summary = milestone.summary, !summary.isEmpty {
                    Divider()
                    Text(summary)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }

                // Related Links
                let links = milestone.resolvedLinks
                if !links.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("相关链接")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))

                        VStack(spacing: 3) {
                            ForEach(links) { link in
                                if let url = URL(string: link.url) {
                                    NativeLinkRow(link: link) {
                                        openURL(url)
                                    }
                                }
                            }
                        }
                    }
                }

                // Subtasks Checklist
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("子任务")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))
                        if subStats.total > 0 {
                            Text("\(subStats.done) / \(subStats.total)")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(.primary.opacity(0.68))
                        }
                        Spacer()
                        if subStats.total > 0 && subStats.done == subStats.total && !isDone {
                            Button("标记本里程碑完成 →") {
                                engine.completeAndAdvance(from: milestone)
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    if subStats.total > 0 {
                        ProgressView(value: Double(subStats.done) / Double(subStats.total))
                            .tint(subStats.done == subStats.total ? .green : .accentColor)
                    }

                    VStack(spacing: 3) {
                        ForEach(subtasks) { sub in
                            NativeSubtaskRow(
                                sub: sub,
                                isDone: engine.completedSubtaskSet.contains(sub.id),
                                isCustom: engine.isCustomSubtask(sub.id, in: milestone),
                                onToggle: { engine.toggleSubtask(sub, in: milestone) },
                                onDelete: { engine.deleteCustomSubtask(sub.id, from: milestone) }
                            )
                        }

                        HStack(spacing: 8) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.6))
                                .frame(width: 18)
                            TextField("添加子任务（回车保存）", text: $newSubtaskTitle)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14))
                                .foregroundStyle(.primary)
                                .onSubmit {
                                    engine.addCustomSubtask(title: newSubtaskTitle, to: milestone)
                                    newSubtaskTitle = ""
                                }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                    }
                }

                // Open Notes
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("笔记")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.85))

                    ZStack(alignment: .topLeading) {
                        if engine.note(for: milestone.id).isEmpty {
                            Text("写下随手笔记或关键代码路径（本地自动保存）...")
                                .font(.system(size: 14))
                                .foregroundStyle(.primary.opacity(0.45))
                                .padding(.top, 2)
                                .padding(.leading, 4)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: Binding(
                            get: { engine.note(for: milestone.id) },
                            set: { engine.setNote($0, for: milestone.id) }
                        ))
                        .font(.system(size: 14))
                        .foregroundStyle(.primary)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 110)
                    }
                }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if engine.phase == .idle {
                engine.selectMilestone(milestone)
            }
        }
    }
}

private struct NativeLinkRow: View {
    let link: ResourceLink
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: iconName)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.7))
                    .frame(width: 18)

                Text(link.title)
                    .font(.system(size: 14))
                    .foregroundStyle(Color(nsColor: .linkColor))
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(shortHost(link.url))
                    .font(.system(size: 12))
                    .foregroundStyle(.primary.opacity(0.60))
                    .lineLimit(1)

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11))
                    .foregroundStyle(.primary.opacity(0.60))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(hovered ? Color.primary.opacity(0.08) : Color.clear)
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
    let isCustom: Bool
    let onToggle: () -> Void
    let onDelete: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(isDone ? .green : .primary.opacity(0.65))
            }
            .buttonStyle(.plain)

            Text(sub.title)
                .font(.system(size: 14))
                .strikethrough(isDone)
                .foregroundStyle(isDone ? Color.primary.opacity(0.55) : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

            if let mins = sub.minutes {
                Text("\(mins)m")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.62))
            }

            if isCustom && hovered {
                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11))
                        .foregroundStyle(.primary.opacity(0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(hovered ? Color.primary.opacity(0.07) : Color.clear)
        )
        .onHover { hovered = $0 }
    }
}
