import AppKit
import PlanBarCore
import SwiftUI

/// Tide-inspired immersive single-focus stage:
/// GPU atmospheric scenes (or seamless looping user video), living breathing water-ripple focus ring,
/// smooth step-change motion, auto-fading secondary UI during focus, and max-3 Up Next runway.
struct NowFocusStageView: View {
    @Bindable var engine: FocusEngine
    @Binding var showInspector: Bool
    var onOpenRoadmap: () -> Void

    @Environment(\.openURL) private var openURL
    @State private var editingDuration = false
    @State private var hoveringClock = false
    @State private var hoveringSecondary = false

    private var isDeepFocus: Bool {
        engine.phase == .focusing
    }

    private var isImmersive: Bool {
        engine.ambientScene.isImmersiveDark
    }

    private var primaryText: Color {
        isImmersive ? .white : .primary
    }

    private var secondaryText: Color {
        isImmersive ? Color.white.opacity(0.72) : Color.primary.opacity(0.65)
    }

    private var subtleSurface: Color {
        isImmersive ? Color.white.opacity(0.09) : Color(nsColor: .controlBackgroundColor)
    }

    private var subtleBorder: Color {
        isImmersive ? Color.white.opacity(0.16) : Color(nsColor: .separatorColor)
    }

    private var linkTint: Color {
        isImmersive ? engine.ambientScene.ringAccent : Color(nsColor: .linkColor)
    }

    private var secondaryOpacity: Double {
        if !isDeepFocus { return 1.0 }
        return hoveringSecondary ? 0.96 : 0.16
    }

    private var ringPrimaryAccent: Color {
        switch engine.phase {
        case .breaking, .sessionComplete:
            return Color(red: 0.64, green: 0.94, blue: 0.78)
        default:
            return engine.ambientScene.ringAccent
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 14)

                // Active Step Header (smooth slide transition on completion!)
                activeStepHeader
                    .frame(maxWidth: 560)

                Spacer(minLength: 20)

                // Understated Cinema Focus Ring
                livingFocusRing

                // Inline duration adjustment (click center clock when idle)
                if editingDuration && engine.phase == .idle {
                    durationEditor
                        .padding(.top, 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // Single Calm Action Cluster
                actionCluster
                    .padding(.top, 22)

                // Calm "Up Next" Runway (Strictly max 3 items; softly fades during focus)
                if engine.hasPlans {
                    upNextRunway
                        .padding(.top, 30)
                        .opacity(secondaryOpacity)
                        .animation(.easeInOut(duration: 0.55), value: secondaryOpacity)
                        .onHover { hoveringSecondary = $0 }
                } else {
                    emptyPlanHint
                        .padding(.top, 28)
                        .opacity(secondaryOpacity)
                        .animation(.easeInOut(duration: 0.55), value: secondaryOpacity)
                        .onHover { hoveringSecondary = $0 }
                }

                Spacer(minLength: 20)

                // Tide-style Scene Switcher Pill (fades cleanly during focus)
                sceneSwitcherBar
                    .padding(.bottom, 16)
                    .opacity(secondaryOpacity)
                    .animation(.easeInOut(duration: 0.55), value: secondaryOpacity)
                    .onHover { hoveringSecondary = $0 }
            }
            .padding(.horizontal, 36)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity, minHeight: 580)
        }
    }

    // MARK: - 1. Active Step Header

    private var activeStepHeader: some View {
        VStack(spacing: 10) {
            if let context = engine.activeFocusContext {
                HStack(spacing: 6) {
                    Text(context)
                        .lineLimit(1)
                    if let progressLabel = engine.activeStepProgressLabel {
                        Text("·")
                        Text(progressLabel)
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 12.5))
                .foregroundStyle(secondaryText.opacity(isDeepFocus ? 0.72 : 1.0))
                .animation(.easeInOut(duration: 0.45), value: isDeepFocus)
            }

            Text(engine.activeFocusTitle)
                .id(engine.activeFocusTitle)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(primaryText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .lineSpacing(4)
                .shadow(color: isImmersive ? Color.black.opacity(0.32) : .clear, radius: 8, y: 2)
                .textSelection(.enabled)
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .move(edge: .top).combined(with: .opacity)
                ))
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: engine.activeFocusTitle)

            // Progressive disclosure pill row (primary link + notes inspector)
            if let milestone = engine.currentMilestone {
                HStack(spacing: 12) {
                    if let firstLink = milestone.resolvedLinks.first,
                       let url = URL(string: firstLink.url) {
                        Button {
                            openURL(url)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10.5, weight: .medium))
                                Text(firstLink.title)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(linkTint)
                            .frame(maxWidth: 240)
                        }
                        .buttonStyle(.plain)
                    }

                    if let est = engine.activeSubtask?.minutes {
                        Text("约 \(est)m")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(secondaryText.opacity(0.85))
                    }

                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            showInspector.toggle()
                        }
                    } label: {
                        let hasNote = !engine.note(for: milestone.id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        HStack(spacing: 4) {
                            Image(systemName: hasNote ? "note.text" : "doc.plaintext")
                                .font(.system(size: 11))
                            Text(showInspector ? "收起资料" : (hasNote ? "资料与笔记 ·" : "资料与笔记"))
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(secondaryText)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
                .opacity(secondaryOpacity)
                .animation(.easeInOut(duration: 0.5), value: secondaryOpacity)
                .onHover { hoveringSecondary = $0 }
            }
        }
    }

    // MARK: - 2. Minimal Tide-Style Cinema Focus Ring (Understated, Never Competes With Nature Footage)

    private var livingFocusRing: some View {
        let isBreathing = engine.phase == .focusing || engine.phase == .breaking
        let ringDiameter: CGFloat = 216

        return TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isBreathing)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let breath = isBreathing ? (0.5 + 0.5 * sin(t * (2.0 * .pi / 8.0))) : 0.0

            ZStack {
                // Subtle dark translucent backing disk over bright foliage/sunlight so digits stay effortless to read
                if isImmersive {
                    Circle()
                        .fill(Color.black.opacity(0.24))
                        .frame(width: ringDiameter - 4, height: ringDiameter - 4)
                        .blur(radius: 1)
                }

                // Single whisper-soft breathing outer hairline ring during focus / break
                if isBreathing {
                    Circle()
                        .stroke(ringPrimaryAccent.opacity(0.10 + 0.16 * breath), lineWidth: 1.0)
                        .frame(width: ringDiameter + 18, height: ringDiameter + 18)
                        .scaleEffect(0.98 + 0.04 * breath)
                }

                // Ultra-clean hairline circular track
                Circle()
                    .stroke(isImmersive ? Color.white.opacity(0.22) : Color.primary.opacity(0.10), lineWidth: 2.5)
                    .frame(width: ringDiameter, height: ringDiameter)

                // Clean luminous progress arc
                Circle()
                    .trim(from: 0, to: max(0.001, engine.ringProgress))
                    .stroke(
                        ringPrimaryAccent,
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .shadow(color: Color.black.opacity(isImmersive ? 0.25 : 0.0), radius: 4)
                    .animation(.linear(duration: 0.35), value: engine.ringProgress)

                // Clickable center clock
                Button {
                    guard engine.phase == .idle else { return }
                    withAnimation(.snappy(duration: 0.2)) {
                        editingDuration.toggle()
                    }
                } label: {
                    VStack(spacing: 6) {
                        Text(DateUtil.formatClock(engine.secondsLeft))
                            .font(.system(size: 48, weight: .ultraLight, design: .rounded))
                            .foregroundStyle(primaryText)
                            .monospacedDigit()
                            .shadow(color: isImmersive ? Color.black.opacity(0.35) : .clear, radius: 8, y: 1)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.snappy, value: engine.secondsLeft)

                        HStack(spacing: 4) {
                            Text(phaseCaption)
                            if engine.phase == .idle {
                                Image(systemName: editingDuration ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9.5, weight: .medium))
                            }
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(hoveringClock && engine.phase == .idle ? primaryText : secondaryText)
                    }
                    .frame(width: 184, height: 184)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(engine.phase != .idle)
                .onHover { hoveringClock = $0 }
                .help(engine.phase == .idle ? "点击调整专注时长" : "")
            }
            .frame(width: 248, height: 248)
        }
    }

    private var phaseCaption: String {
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
            return "柔和休息中"
        }
    }

    private var durationEditor: some View {
        VStack(spacing: 10) {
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
                .font(.system(size: 12.5))
                .foregroundStyle(primaryText)
                .monospacedDigit()

                Spacer(minLength: 8)

                Button("好") {
                    withAnimation(.snappy(duration: 0.16)) {
                        editingDuration = false
                    }
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .frame(width: 286)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isImmersive ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(subtleBorder, lineWidth: 0.5))
        )
    }

    // MARK: - 3. Single Calm Action Cluster

    @ViewBuilder
    private var actionCluster: some View {
        switch engine.phase {
        case .idle:
            HStack(spacing: 12) {
                if isImmersive {
                    Button {
                        withAnimation(.snappy(duration: 0.16)) { editingDuration = false }
                        engine.startFocus()
                    } label: {
                        Label("开始专注", systemImage: "play.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color(red: 0.05, green: 0.08, blue: 0.12))
                            .padding(.horizontal, 22)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Color.white.opacity(0.94)))
                            .shadow(color: Color.black.opacity(0.24), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                } else {
                    Button {
                        withAnimation(.snappy(duration: 0.16)) { editingDuration = false }
                        engine.startFocus()
                    } label: {
                        Label("开始专注", systemImage: "play.fill")
                            .padding(.horizontal, 14)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                }

                if engine.currentMilestone != nil {
                    quietPillButton(title: "完成这一步", icon: "checkmark") {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
                            engine.completeCurrentStepAndAdvance()
                        }
                    }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                    .help("直接勾选当前步骤并进入下一步 (⌘⇧D)")
                }
            }

        case .focusing:
            HStack(spacing: 10) {
                quietPillButton(title: "暂停", icon: "pause.fill") {
                    engine.pauseFocus()
                }
                .keyboardShortcut(.return, modifiers: .command)

                quietPillButton(title: "结束", icon: nil) {
                    engine.stopToIdle()
                }
            }
            .opacity(hoveringSecondary ? 1.0 : 0.72)

        case .paused:
            HStack(spacing: 10) {
                if isImmersive {
                    Button {
                        engine.startFocus()
                    } label: {
                        Label("继续", systemImage: "play.fill")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Color(red: 0.05, green: 0.08, blue: 0.12))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.white.opacity(0.94)))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                } else {
                    Button {
                        engine.startFocus()
                    } label: {
                        Label("继续", systemImage: "play.fill")
                            .padding(.horizontal, 12)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                }

                quietPillButton(title: "结束", icon: nil) {
                    engine.stopToIdle()
                }
            }

        case .sessionComplete:
            VStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color(red: 0.42, green: 0.92, blue: 0.68))
                    Text("专注完成 · +\(engine.lastCompletedMinutes) 分钟")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(primaryText.opacity(0.92))
                }

                HStack(spacing: 10) {
                    if engine.currentMilestone != nil {
                        if isImmersive {
                            Button {
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
                                    engine.completeCurrentStepAndAdvance()
                                }
                            } label: {
                                Label("完成这一步", systemImage: "checkmark.circle")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(Color(red: 0.04, green: 0.12, blue: 0.09))
                                    .padding(.horizontal, 18)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(Color(red: 0.48, green: 0.92, blue: 0.72)))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                withAnimation(.snappy) {
                                    engine.completeCurrentStepAndAdvance()
                                }
                            } label: {
                                Label("完成这一步", systemImage: "checkmark.circle")
                                    .padding(.horizontal, 8)
                            }
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        quietPillButton(title: "继续下一轮", icon: "play.fill") {
                            engine.continueNextFocus()
                        }
                    }

                    quietPillButton(title: "顺延 10 分钟", icon: nil) {
                        engine.extendFocus(minutes: 10)
                    }

                    quietPillButton(title: "休息 5 分钟", icon: "cup.and.saucer") {
                        engine.startBreak()
                    }
                }
            }

        case .breaking:
            quietPillButton(title: "跳过休息，继续下一步", icon: nil) {
                engine.continueNextFocus()
            }
        }
    }

    @ViewBuilder
    private func quietPillButton(title: String, icon: String?, action: @escaping () -> Void) -> some View {
        if isImmersive {
            Button(action: action) {
                HStack(spacing: 5) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 12, weight: .medium))
                    }
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.11))
                        .overlay(Capsule().stroke(Color.white.opacity(0.20), lineWidth: 0.75))
                )
            }
            .buttonStyle(.plain)
        } else {
            if let icon {
                Button(action: action) {
                    Label(title, systemImage: icon)
                }
                .controlSize(.large)
                .buttonStyle(.bordered)
            } else {
                Button(title, action: action)
                    .controlSize(.large)
                    .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - 4. Calm "Up Next" Runway (Max 3 Steps)

    private var upNextRunway: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(isImmersive ? Color.white.opacity(0.14) : Color(nsColor: .separatorColor).opacity(0.65))
                .frame(height: 0.5)

            HStack {
                Text("接下来")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(secondaryText)

                Spacer()

                Button {
                    onOpenRoadmap()
                } label: {
                    HStack(spacing: 3) {
                        Text("路线图")
                        Text("(\(engine.completedCount)/\(engine.totalCount))")
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(secondaryText)
                }
                .buttonStyle(.plain)
            }

            if engine.upNextSteps.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 0.48, green: 0.92, blue: 0.72))
                    Text("眼前已清空，这是当前最后一步。")
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                }
                .padding(.vertical, 6)
            } else {
                VStack(spacing: 2) {
                    ForEach(engine.upNextSteps) { step in
                        UpNextStepRow(step: step, isImmersive: isImmersive, linkTint: linkTint) {
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                engine.focusStep(step)
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: 480)
    }

    private var emptyPlanHint: some View {
        VStack(spacing: 12) {
            Rectangle()
                .fill(isImmersive ? Color.white.opacity(0.14) : Color(nsColor: .separatorColor).opacity(0.65))
                .frame(height: 0.5)

            Text("你可以直接开始自由专注，或导入本地学习计划 / 接入 AI Agent。")
                .font(.system(size: 13))
                .foregroundStyle(secondaryText)
                .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                quietPillButton(title: "导入计划 (.md / .json)", icon: "square.and.arrow.down") {
                    engine.importStudyPlan()
                }
                quietPillButton(title: "复制 Agent MCP 配置", icon: "doc.on.doc") {
                    engine.copyMCPConfigToPasteboard()
                }
            }
        }
        .frame(maxWidth: 460)
    }

    // MARK: - 5. Tide-Style Scene Switcher Pill

    private var sceneSwitcherBar: some View {
        HStack(spacing: 4) {
            ForEach(AmbientScene.allCases) { scene in
                let selected = engine.ambientScene == scene
                Button {
                    engine.setAmbientScene(scene)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: scene.icon)
                            .font(.system(size: 10.5))
                        Text(scene.label)
                            .font(.system(size: 11.5, weight: selected ? .medium : .regular))
                    }
                    .foregroundStyle(
                        selected
                            ? (isImmersive ? Color.white : Color.primary)
                            : (isImmersive ? Color.white.opacity(0.66) : Color.primary.opacity(0.60))
                    )
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(
                                selected
                                    ? (isImmersive ? Color.white.opacity(0.22) : Color.primary.opacity(0.10))
                                    : Color.clear
                            )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if engine.ambientScene == .video {
                Rectangle()
                    .fill(Color.white.opacity(0.20))
                    .frame(width: 0.5, height: 14)
                    .padding(.horizontal, 2)

                Button {
                    engine.pickCustomBackgroundVideo()
                } label: {
                    Text(engine.customVideoURL == nil ? "选视频..." : "换视频")
                        .font(.system(size: 11))
                        .foregroundStyle(linkTint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("也可直接把本地 .mp4 / .mov 拖进窗口设为背景")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .modifier(StageGlassPillModifier(isImmersive: isImmersive, subtleBorder: subtleBorder))
    }
}

private struct StageGlassPillModifier: ViewModifier {
    let isImmersive: Bool
    let subtleBorder: Color

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), isImmersive {
            // Non-interactive container glass so inner scene buttons receive 100% instant clicks!
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(
                Capsule()
                    .fill(isImmersive ? Color.black.opacity(0.28) : Color(nsColor: .controlBackgroundColor))
                    .overlay(Capsule().stroke(subtleBorder, lineWidth: 0.5))
            )
        }
    }
}

private struct UpNextStepRow: View {
    let step: FocusStepItem
    let isImmersive: Bool
    let linkTint: Color
    let onSelect: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                stepIcon
                    .frame(width: 14)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(step.title)
                        .font(.system(size: 13.5))
                        .foregroundStyle(
                            isImmersive
                                ? Color.white.opacity(hovered ? 1.0 : 0.88)
                                : Color.primary.opacity(hovered ? 1.0 : 0.88)
                        )
                        .lineLimit(1)

                    if let sub = step.subtitle {
                        Text(sub)
                            .font(.system(size: 11.5))
                            .foregroundStyle(isImmersive ? Color.white.opacity(0.56) : Color.primary.opacity(0.55))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if let mins = step.estimatedMinutes {
                    Text("\(mins)m")
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(isImmersive ? Color.white.opacity(0.56) : Color.primary.opacity(0.55))
                }

                if hovered {
                    Text("切到此步")
                        .font(.system(size: 11.5))
                        .foregroundStyle(linkTint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(
                        hovered
                            ? (isImmersive ? Color.white.opacity(0.10) : Color.primary.opacity(0.06))
                            : Color.clear
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }

    @ViewBuilder
    private var stepIcon: some View {
        switch step {
        case .subtask:
            Image(systemName: "circle")
                .font(.system(size: 12))
                .foregroundStyle(isImmersive ? Color.white.opacity(0.45) : Color.primary.opacity(0.45))
        case let .milestone(_, pinned):
            Image(systemName: pinned ? "sun.max" : "arrow.turn.down.right")
                .font(.system(size: 12))
                .foregroundStyle(pinned ? Color.orange.opacity(0.90) : (isImmersive ? Color.white.opacity(0.45) : Color.primary.opacity(0.45)))
        }
    }
}

/// Floating translucent right drawer for Current Task Notes & Links (never shifts top bar or center focus ring!).
struct NowContextInspectorView: View {
    @Bindable var engine: FocusEngine
    var onClose: () -> Void = {}
    @Environment(\.openURL) private var openURL
    @State private var newSubtaskTitle = ""

    private var isImmersive: Bool { engine.ambientScene.isImmersiveDark }
    private var primaryText: Color { isImmersive ? .white : .primary }
    private var secondaryText: Color { isImmersive ? Color.white.opacity(0.68) : Color.primary.opacity(0.64) }
    private var linkTint: Color { isImmersive ? engine.ambientScene.ringAccent : Color(nsColor: .linkColor) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("资料与笔记")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryText.opacity(0.90))
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(secondaryText)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(isImmersive ? Color.white.opacity(0.10) : Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle()
                .fill(isImmersive ? Color.white.opacity(0.12) : Color(nsColor: .separatorColor))
                .frame(height: 0.5)

            if let milestone = engine.currentMilestone {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 4) {
                            if let phase = milestone.phase {
                                Text(phase)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(secondaryText)
                            }
                            Text(milestone.title)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(primaryText)
                                .textSelection(.enabled)

                            let spent = engine.focusedMinutes(for: milestone.id)
                            if spent > 0 {
                                Text("累计专注 \(DateUtil.formatDuration(spent))")
                                    .font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(secondaryText)
                            }
                        }

                        if let summary = milestone.summary, !summary.isEmpty {
                            Divider().opacity(0.5)
                            Text(summary)
                                .font(.system(size: 13))
                                .lineSpacing(4)
                                .foregroundStyle(primaryText.opacity(0.88))
                                .textSelection(.enabled)
                        }

                        let links = milestone.resolvedLinks
                        if !links.isEmpty {
                            Divider().opacity(0.5)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("相关链接")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(primaryText.opacity(0.82))

                                ForEach(links) { link in
                                    if let url = URL(string: link.url) {
                                        Button {
                                            openURL(url)
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "arrow.up.right")
                                                    .font(.system(size: 10.5))
                                                Text(link.title)
                                                    .font(.system(size: 13))
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                Spacer()
                                            }
                                            .foregroundStyle(linkTint)
                                            .padding(.vertical, 3)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        Divider().opacity(0.5)
                        VStack(alignment: .leading, spacing: 8) {
                            let subs = engine.subtasks(for: milestone)
                            let stats = engine.subtaskStats(for: milestone)
                            HStack {
                                Text("步骤清单")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(primaryText.opacity(0.82))
                                Spacer()
                                if stats.total > 0 {
                                    Text("\(stats.done)/\(stats.total)")
                                        .font(.system(size: 11.5).monospacedDigit())
                                        .foregroundStyle(secondaryText)
                                }
                            }

                            ForEach(subs) { sub in
                                let done = engine.completedSubtaskSet.contains(sub.id)
                                let isCurrent = engine.activeSubtask?.id == sub.id
                                InspectorSubtaskRow(
                                    sub: sub,
                                    isDone: done,
                                    isCurrent: isCurrent,
                                    isImmersive: isImmersive,
                                    linkTint: linkTint,
                                    onToggle: { engine.toggleSubtask(sub, in: milestone) },
                                    onFocus: { engine.selectSubtask(sub, in: milestone) },
                                    onDelete: { engine.deleteSubtask(sub, from: milestone) }
                                )
                            }

                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11))
                                    .foregroundStyle(secondaryText)
                                TextField("新增一步（回车保存）", text: $newSubtaskTitle)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 13))
                                    .foregroundStyle(primaryText)
                                    .onSubmit {
                                        engine.addCustomSubtask(title: newSubtaskTitle, to: milestone)
                                        newSubtaskTitle = ""
                                    }
                            }
                            .padding(.top, 2)
                        }

                        Divider().opacity(0.5)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("随手笔记")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(primaryText.opacity(0.82))

                            ZStack(alignment: .topLeading) {
                                if engine.note(for: milestone.id).isEmpty {
                                    Text("记下关键路径或卡点（本地自动保存，Agent 可读）...")
                                        .font(.system(size: 13))
                                        .foregroundStyle(primaryText.opacity(0.42))
                                        .padding(.top, 2)
                                        .padding(.leading, 4)
                                        .allowsHitTesting(false)
                                }
                                TextEditor(text: Binding(
                                    get: { engine.note(for: milestone.id) },
                                    set: { engine.setNote($0, for: milestone.id) }
                                ))
                                .font(.system(size: 13))
                                .foregroundStyle(primaryText)
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 120)
                            }
                        }
                    }
                    .padding(16)
                }
            } else {
                ContentUnavailableView(
                    "暂无关联任务",
                    systemImage: "note.text",
                    description: Text("导入学习计划或新建任务后，这里会显示当前任务的资料与笔记。")
                )
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(isImmersive ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color(nsColor: .windowBackgroundColor)))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(isImmersive ? Color.black.opacity(0.48) : Color.clear)
                        .allowsHitTesting(false)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isImmersive ? Color.white.opacity(0.16) : Color(nsColor: .separatorColor), lineWidth: 0.75)
                )
        )
        .shadow(color: Color.black.opacity(0.32), radius: 22, x: -4, y: 8)
    }
}

private struct InspectorSubtaskRow: View {
    let sub: SubtaskItem
    let isDone: Bool
    let isCurrent: Bool
    let isImmersive: Bool
    let linkTint: Color
    let onToggle: () -> Void
    let onFocus: () -> Void
    let onDelete: () -> Void
    @State private var hovered = false

    private var primaryText: Color { isImmersive ? .white : .primary }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Button(action: onToggle) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13.5))
                    .foregroundStyle(isDone ? Color(red: 0.48, green: 0.90, blue: 0.68) : primaryText.opacity(0.6))
            }
            .buttonStyle(.plain)

            Button(action: onFocus) {
                Text(sub.title)
                    .font(.system(size: 13, weight: isCurrent ? .medium : .regular))
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? primaryText.opacity(0.48) : (isCurrent ? linkTint : primaryText))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if hovered {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(primaryText.opacity(0.65))
                }
                .buttonStyle(.plain)
                .help("删除此步骤")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(
                    isCurrent
                        ? (isImmersive ? Color.white.opacity(0.12) : Color.accentColor.opacity(0.11))
                        : (hovered ? (isImmersive ? Color.white.opacity(0.07) : Color.primary.opacity(0.05)) : Color.clear)
                )
        )
        .onHover { hovered = $0 }
        .contextMenu {
            Button("放到此刻舞台") { onFocus() }
            Button(isDone ? "标为未完成" : "标为已完成") { onToggle() }
            Divider()
            Button("删除此步骤", role: .destructive) { onDelete() }
        }
    }
}
