import AppKit
import PlanBarCore
import SwiftUI

/// Ultra-lightweight macOS 26 Control Center content hosted directly inside AppKit's real `NSGlassEffectView`.
/// Zero nested heavy boxes — lets the hardware Liquid Glass refraction & soft Gaussian veil breathe cleanly!
struct MenuBarPopoverView: View {
    @Bindable var engine: FocusEngine
    var onOpenMainWindow: () -> Void

    private let presets = [15, 25, 45, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. Quiet Single-Line Task Picker + subtle Open Main Window icon
            HStack(spacing: 6) {
                taskPickerMenu

                Spacer(minLength: 4)

                Button(action: onOpenMainWindow) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("打开主窗口")
            }

            Spacer(minLength: 8)

            // 2. Hero Crisp Clock + Control Center Circular Interactive Liquid Glass Play/Pause
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(DateUtil.formatClock(engine.secondsLeft))
                        .font(.system(size: 34, weight: .ultraLight, design: .rounded))
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: engine.secondsLeft)

                    Text(statusCaption)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                primaryGlassControl
            }

            Spacer(minLength: 10)

            // 3. Whisper-light Duration / Progress Strip (Constant height, zero clipping!)
            bottomStrip
                .frame(height: 28)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Task Picker (Quiet, Tail-Truncated)

    private var taskPickerMenu: some View {
        Menu {
            if let curM = engine.currentMilestone {
                let subs = engine.subtasks(for: curM).filter { !engine.completedSubtaskSet.contains($0.id) }
                if !subs.isEmpty {
                    Section(curM.title) {
                        ForEach(subs) { sub in
                            Button {
                                engine.selectSubtask(sub, in: curM)
                            } label: {
                                if engine.activeSubtask?.id == sub.id {
                                    Label(sub.title, systemImage: "checkmark")
                                } else {
                                    Text(sub.title)
                                }
                            }
                        }
                    }
                }
            }

            let todoMilestones = engine.activePlan.milestones.filter { !engine.completedSet.contains($0.id) }
            if !todoMilestones.isEmpty {
                Section(engine.activePlan.title) {
                    ForEach(todoMilestones.prefix(20)) { item in
                        Button {
                            engine.selectMilestone(item)
                        } label: {
                            if engine.currentMilestone?.id == item.id {
                                Label(item.title, systemImage: "checkmark")
                            } else {
                                Text(item.title)
                            }
                        }
                    }
                }
            } else {
                Text("暂无任务（可在主窗口导入计划）")
            }
        } label: {
            HStack(spacing: 4) {
                Text(engine.activeFocusTitle)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(.secondary.opacity(0.75))
            }
            .frame(maxWidth: 214, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(engine.activeFocusTitle)
    }

    // MARK: - Circular Interactive Liquid Glass Play / Pause Control

    @ViewBuilder
    private var primaryGlassControl: some View {
        switch engine.phase {
        case .idle:
            glassCircleAction(icon: "play.fill", active: false, help: "开始专注") {
                engine.startFocus()
            }

        case .focusing:
            glassCircleAction(icon: "pause.fill", active: true, help: "暂停专注") {
                engine.pauseFocus()
            }

        case .paused:
            glassCircleAction(icon: "play.fill", active: false, help: "继续专注") {
                engine.startFocus()
            }

        case .sessionComplete:
            if engine.currentMilestone != nil {
                glassCircleAction(icon: "checkmark", active: true, help: "完成这一步") {
                    engine.completeCurrentStepAndAdvance()
                }
            } else {
                glassCircleAction(icon: "play.fill", active: false, help: "开始下一轮") {
                    engine.continueNextFocus()
                }
            }

        case .breaking:
            glassCircleAction(icon: "forward.end.fill", active: false, help: "跳过休息") {
                engine.continueNextFocus()
            }
        }
    }

    @ViewBuilder
    private func glassCircleAction(icon: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .frame(width: 40, height: 40)
                .modifier(ControlGlassCircleModifier(active: active))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Bottom Duration / Progress Strip

    @ViewBuilder
    private var bottomStrip: some View {
        switch engine.phase {
        case .idle:
            HStack(spacing: 3) {
                ForEach(presets, id: \.self) { mins in
                    let selected = engine.focusMinutes == mins
                    Button {
                        engine.setFocusMinutes(mins)
                    } label: {
                        Text("\(mins)m")
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.62))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                            .background(
                                Capsule()
                                    .fill(selected ? Color.primary.opacity(0.14) : Color.clear)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 2)

                HStack(spacing: 1) {
                    Button {
                        engine.setFocusMinutes(engine.focusMinutes - 5)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.primary.opacity(engine.focusMinutes <= 5 ? 0.22 : 0.68))
                    .disabled(engine.focusMinutes <= 5)
                    .help("减少 5 分钟")

                    Button {
                        engine.setFocusMinutes(engine.focusMinutes + 5)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.primary.opacity(engine.focusMinutes >= 120 ? 0.22 : 0.68))
                    .disabled(engine.focusMinutes >= 120)
                    .help("增加 5 分钟")
                }
            }

        case .focusing, .paused:
            HStack(spacing: 10) {
                ProgressView(value: engine.ringProgress)
                    .tint(.primary)

                Button("结束") {
                    engine.stopToIdle()
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }

        case .sessionComplete:
            HStack(spacing: 12) {
                Button("顺延 10m") {
                    engine.extendFocus(minutes: 10)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .buttonStyle(.plain)

                Text("·")
                    .foregroundStyle(.secondary)

                Button("休息 5m") {
                    engine.startBreak()
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .buttonStyle(.plain)

                Spacer()
            }

        case .breaking:
            HStack(spacing: 10) {
                ProgressView(value: engine.ringProgress)
                    .tint(.green)
                Text("休息中")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusCaption: String {
        switch engine.phase {
        case .idle:
            return "\(engine.focusMinutes) 分钟"
        case .focusing:
            return "专注中"
        case .paused:
            return "已暂停"
        case .sessionComplete:
            return "完成 +\(engine.lastCompletedMinutes) 分钟"
        case .breaking:
            return "休息 5 分钟"
        }
    }
}

private struct ControlGlassCircleModifier: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        // Avoid glass-on-glass darkening inside NSGlassEffectView: use an airy luminous frosted circle
        content.background(
            Circle()
                .fill(active ? Color.accentColor.opacity(0.26) : Color.primary.opacity(0.13))
                .overlay(
                    Circle()
                        .stroke(
                            active ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.22),
                            lineWidth: 0.75
                        )
                )
        )
    }
}
