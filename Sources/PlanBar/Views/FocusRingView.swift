import PlanBarCore
import SwiftUI

/// Pure native macOS Focus timer popover: zero decorative gimmicks, pure HIG clarity.
struct FocusRingView: View {
    @Bindable var engine: FocusEngine
    var onOpenOverview: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var showTopicPicker = false
    @State private var editingDuration = false
    @State private var hoveringTitle = false
    @State private var hoveringClock = false

    private var ringColor: Color {
        engine.phase == .breaking ? .green : .accentColor
    }

    var body: some View {
        VStack(spacing: 14) {
            // Current Milestone selector row (quiet Things 3 style, no heavy card box)
            if let milestone = engine.currentMilestone {
                HStack(alignment: .center, spacing: 8) {
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            showTopicPicker.toggle()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            if let meta = metaLine(milestone) {
                                Text(meta)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.primary.opacity(0.68))
                                    .lineLimit(1)
                            }
                            Text(milestone.title)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    if let firstLink = milestone.resolvedLinks.first, let url = URL(string: firstLink.url) {
                        Button {
                            openURL(url)
                        } label: {
                            Image(systemName: "arrow.up.right")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("打开资料链接")
                    }

                    Button {
                        withAnimation(.snappy) {
                            engine.completeAndAdvance(from: milestone)
                        }
                    } label: {
                        let done = engine.completedSet.contains(milestone.id)
                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                            .font(.body)
                            .foregroundStyle(done ? .green : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("完成此 Milestone 并进入下一站")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(hoveringTitle ? Color.primary.opacity(0.05) : Color.clear)
                )
                .onHover { hoveringTitle = $0 }
            } else {
                Button {
                    engine.importStudyPlan()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 12))
                        Text("导入学习计划 (.md / .json)...")
                            .font(.system(size: 13))
                        Spacer()
                    }
                    .foregroundStyle(.primary.opacity(0.75))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }

            // Topic Picker list
            if showTopicPicker {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(engine.activePlan.milestones) { item in
                            let done = engine.completedSet.contains(item.id)
                            let selected = engine.currentMilestone?.id == item.id
                            Button {
                                engine.selectMilestone(item)
                                withAnimation(.snappy(duration: 0.16)) {
                                    showTopicPicker = false
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: done ? "checkmark.circle.fill" : (selected ? "smallcircle.filled.circle" : "circle"))
                                        .font(.caption)
                                        .foregroundStyle(done ? .green : (selected ? Color.accentColor : .secondary))
                                    Text(item.title)
                                        .font(.caption)
                                        .strikethrough(done)
                                        .foregroundStyle(done ? .secondary : .primary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(selected ? Color.accentColor.opacity(0.14) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 140)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
                )
            }

            // Clean Native Circular Timer Ring (Click center time to adjust duration)
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 5)

                Circle()
                    .trim(from: 0, to: max(0.001, engine.ringProgress))
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.35), value: engine.ringProgress)

                Button {
                    guard engine.phase == .idle else { return }
                    withAnimation(.snappy(duration: 0.18)) {
                        editingDuration.toggle()
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(DateUtil.formatClock(engine.secondsLeft))
                            .font(.system(size: 38, weight: .medium, design: .rounded))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: engine.secondsLeft)

                        HStack(spacing: 3) {
                            Text(phaseSubtitle)
                            if engine.phase == .idle {
                                Image(systemName: editingDuration ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(hoveringClock && engine.phase == .idle ? Color.primary : Color.primary.opacity(0.72))
                    }
                    .frame(width: 132, height: 132)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(engine.phase != .idle)
                .onHover { hoveringClock = $0 }
                .help(engine.phase == .idle ? "点击调整专注时长" : "")
            }
            .frame(width: 162, height: 162)
            .padding(.vertical, 2)

            // Native macOS Duration Controls (Picker + Stepper)
            if editingDuration && engine.phase == .idle {
                VStack(spacing: 8) {
                    Picker("快捷时长", selection: Binding(
                        get: { [15, 25, 45, 60].contains(engine.focusMinutes) ? engine.focusMinutes : 25 },
                        set: { engine.setFocusMinutes($0) }
                    )) {
                        Text("15m").tag(15)
                        Text("25m").tag(25)
                        Text("45m").tag(45)
                        Text("60m").tag(60)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    HStack {
                        Stepper(
                            "自定义：\(engine.focusMinutes) 分钟",
                            value: Binding(
                                get: { engine.focusMinutes },
                                set: { engine.setFocusMinutes($0) }
                            ),
                            in: 5...120,
                            step: 5
                        )
                        .font(.caption)
                        .monospacedDigit()

                        Spacer(minLength: 4)

                        Button("好") {
                            withAnimation(.snappy(duration: 0.16)) {
                                editingDuration = false
                            }
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 0.5))
                )
            }

            // Clean Native Action Row (Standard macOS sizing, zero distorted full-width blue blob!)
            actionRow

            Divider()

            // Quiet native footer
            Button(action: onOpenOverview) {
                HStack {
                    Text("今日 \(DateUtil.formatDuration(engine.todayMinutes))")
                        .monospacedDigit()
                    if engine.hasPlans {
                        Text("·")
                        Text("\(engine.completedCount)/\(engine.totalCount)")
                            .monospacedDigit()
                    }
                    Spacer()
                    Text("活动总览")
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                }
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.75))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var actionRow: some View {
        switch engine.phase {
        case .idle:
            Button {
                withAnimation(.snappy(duration: 0.16)) {
                    editingDuration = false
                }
                engine.startFocus()
            } label: {
                Label("开始专注", systemImage: "play.fill")
                    .padding(.horizontal, 12)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)

        case .focusing:
            HStack(spacing: 8) {
                Button {
                    engine.pauseFocus()
                } label: {
                    Label("暂停", systemImage: "pause.fill")
                        .padding(.horizontal, 10)
                }
                .controlSize(.large)
                .buttonStyle(.bordered)

                Button("结束") {
                    engine.stopToIdle()
                }
                .controlSize(.large)
                .buttonStyle(.bordered)
            }

        case .paused:
            HStack(spacing: 8) {
                Button {
                    engine.startFocus()
                } label: {
                    Label("继续", systemImage: "play.fill")
                        .padding(.horizontal, 10)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)

                Button("重置") {
                    engine.stopToIdle()
                }
                .controlSize(.large)
                .buttonStyle(.bordered)
            }

        case .sessionComplete:
            VStack(spacing: 8) {
                Button {
                    engine.startBreak()
                } label: {
                    Label("休息 5 分钟", systemImage: "cup.and.saucer")
                        .padding(.horizontal, 10)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)

                HStack(spacing: 8) {
                    Button("继续下一轮") {
                        engine.continueNextFocus()
                    }
                    .buttonStyle(.bordered)

                    Button("切换任务") {
                        withAnimation(.snappy) {
                            showTopicPicker = true
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

        case .breaking:
            Button("跳过休息，继续专注") {
                engine.continueNextFocus()
            }
            .controlSize(.large)
            .buttonStyle(.bordered)
        }
    }

    private func metaLine(_ m: MilestoneItem) -> String? {
        switch (m.phase, m.tag) {
        case let (p?, t?): return "\(p) · \(t)"
        case let (p?, nil): return p
        case let (nil, t?): return t
        default: return nil
        }
    }

    private var phaseSubtitle: String {
        switch engine.phase {
        case .idle: return "\(engine.focusMinutes) 分钟"
        case .focusing: return "专注中"
        case .paused: return "已暂停"
        case .sessionComplete: return "完成 +\(engine.focusMinutes)m"
        case .breaking: return "休息 5 分钟"
        }
    }
}
