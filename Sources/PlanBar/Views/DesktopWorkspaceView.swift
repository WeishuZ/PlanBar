import AppKit
import PlanBarCore
import SwiftUI
import UniformTypeIdentifiers

enum WorkspaceTab: String, CaseIterable, Identifiable {
    case now = "此刻"
    case roadmap = "路线图"
    case overview = "回顾"

    var id: String { rawValue }
}

/// Seamless one-piece macOS desktop shell:
/// - Full-bleed video canvas ONLY on `此刻` (edge-to-edge behind traffic lights, ZERO grey titlebar!)
/// - Clean solid native macOS surface on `路线图` and `回顾` for peak reading legibility
/// - Floating hollowed Liquid Glass top controls (no heavy notch bar) mathematically pixel-locked across all 3 tabs
struct DesktopWorkspaceView: View {
    @Bindable var engine: FocusEngine

    @State private var activeTab: WorkspaceTab = .now
    @State private var showInspector = false
    @State private var confirmDeletePlan = false
    @State private var hoveringTopBar = false
    @State private var isDropTargeted = false
    @Namespace private var tabGlassNS

    /// True whenever an ambient cinema scene is active across the window (Now open; Roadmap/Overview softly frosted).
    private var isImmersive: Bool {
        engine.ambientScene.isImmersiveDark
    }

    private var isDeepFocusOnNow: Bool {
        activeTab == .now && engine.phase == .focusing
    }

    private var topBarOpacity: Double {
        if !isDeepFocusOnNow { return 1.0 }
        return hoveringTopBar ? 0.98 : 0.28
    }

    var body: some View {
        ZStack {
            // 1. ONE Persistent Full-Bleed Atmospheric Backdrop across ALL 3 tabs:
            //    - `此刻`: crisp open nature footage
            //    - `路线图` / `回顾`: same live footage smoothly veiled with gentle optical blur (never jarring or oppressive!)
            AmbientBackdropView(
                scene: engine.ambientScene,
                customVideoURL: engine.customVideoURL,
                isFocusing: engine.phase == .focusing,
                isBreaking: engine.phase == .breaking,
                frostedVeil: activeTab != .now
            )

            // 2. Unified Vertical Shell: Floating Pixel-Locked Top Controls + Tab Canvas
            VStack(spacing: 0) {
                floatingTopChrome
                    .opacity(topBarOpacity)
                    .animation(.easeInOut(duration: 0.45), value: topBarOpacity)
                    .onHover { hoveringTopBar = $0 }

                ZStack {
                    switch activeTab {
                    case .now:
                        NowFocusStageView(
                            engine: engine,
                            showInspector: $showInspector,
                            onOpenRoadmap: {
                                withAnimation(.snappy(duration: 0.22)) {
                                    showInspector = false
                                    activeTab = .roadmap
                                }
                            }
                        )
                        .transition(.opacity)
                    case .roadmap:
                        RoadmapView(engine: engine) {
                            withAnimation(.snappy(duration: 0.22)) {
                                activeTab = .now
                            }
                        }
                        .transition(.opacity)
                    case .overview:
                        DesktopOverviewView(engine: engine) { milestone in
                            engine.selectMilestone(milestone)
                            withAnimation(.snappy(duration: 0.22)) {
                                activeTab = .now
                            }
                        }
                        .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.easeInOut(duration: 0.18), value: activeTab)
            }

            // 3. Non-shifting Floating Right Drawer for Current Task Notes & Links (⌘I)
            if showInspector && activeTab == .now {
                HStack(spacing: 0) {
                    Color.black.opacity(0.001)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.snappy(duration: 0.22)) {
                                showInspector = false
                            }
                        }

                    NowContextInspectorView(engine: engine) {
                        withAnimation(.snappy(duration: 0.22)) {
                            showInspector = false
                        }
                    }
                    .frame(width: 340)
                    .padding(.top, 56)
                    .padding(.trailing, 14)
                    .padding(.bottom, 14)
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            // 4. Drag-and-Drop Custom Background Video Overlay
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(engine.ambientScene.ringAccent, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 16))
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 32, weight: .light))
                                .foregroundStyle(.white)
                            Text("松手设为循环背景视频 (.mp4 / .mov)")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(24)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(isImmersive ? .dark : nil)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedVideo(providers: providers)
        }
        .background {
            Group {
                Button("") {
                    withAnimation(.snappy(duration: 0.22)) { activeTab = .now }
                }.keyboardShortcut("1", modifiers: .command)
                Button("") {
                    withAnimation(.snappy(duration: 0.22)) {
                        showInspector = false
                        activeTab = .roadmap
                    }
                }.keyboardShortcut("2", modifiers: .command)
                Button("") {
                    withAnimation(.snappy(duration: 0.22)) {
                        showInspector = false
                        activeTab = .overview
                    }
                }.keyboardShortcut("3", modifiers: .command)
                Button("") {
                    if activeTab == .now && engine.currentMilestone != nil {
                        withAnimation(.snappy(duration: 0.22)) {
                            showInspector.toggle()
                        }
                    }
                }.keyboardShortcut("i", modifiers: .command)
            }
            .opacity(0)
            .frame(width: 0, height: 0)
        }
        .overlay(alignment: .bottom) {
            if let toast = engine.toastMessage {
                Text(toast)
                    .font(.system(size: 12.5))
                    .foregroundStyle(isImmersive ? .white : .primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .modifier(HollowLiquidGlassModifier(shape: Capsule(), onVideo: isImmersive))
                    .padding(.bottom, 18)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: engine.toastMessage)
        .alert(
            "删除计划「\(engine.activePlan.title)」？",
            isPresented: $confirmDeletePlan
        ) {
            Button("删除计划", role: .destructive) {
                engine.deletePlan(engine.activePlan)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("该计划文件和对应的本地进度记录将被永久删除，无法恢复。")
        }
    }

    // MARK: - Seamless Floating Liquid Glass Top Chrome (Zero grey bar, zero heavy notch, pixel-locked center!)

    private var floatingTopChrome: some View {
        ZStack {
            // Invisible window-drag surface across empty top area
            WindowDragArea()

            // LEFT: Floating Plan button (beside macOS traffic lights) & RIGHT: Floating utility icons
            HStack(spacing: 0) {
                planMenu
                    .padding(.leading, 82)

                Spacer(minLength: 16)

                HStack(spacing: 6) {
                    if activeTab != .now && (engine.phase == .focusing || engine.phase == .paused || engine.phase == .breaking) {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                activeTab = .now
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: engine.phase == .breaking ? "cup.and.saucer" : "timer")
                                    .font(.system(size: 11))
                                Text(DateUtil.formatClock(engine.secondsLeft))
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                            }
                            .foregroundStyle(isImmersive ? .white : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .modifier(HollowLiquidGlassModifier(shape: Capsule(), onVideo: isImmersive))
                        }
                        .buttonStyle(.plain)
                        .help("返回此刻专注舞台 (⌘1)")
                    }

                    topIconButton(
                        icon: engine.ambientSoundEnabled ? "waveform.circle.fill" : "waveform",
                        active: engine.ambientSoundEnabled,
                        help: engine.ambientSoundEnabled
                            ? "氛围白噪（\(engine.ambientScene.soundLabel)）：已开启"
                            : "开启氛围白噪（\(engine.ambientScene.soundLabel)）"
                    ) {
                        engine.toggleAmbientSound()
                    }

                    topIconButton(
                        icon: engine.gentleChimeEnabled ? "bell" : "bell.slash",
                        active: false,
                        help: engine.gentleChimeEnabled ? "专注结束轻钵音：已开启（点击静音）" : "专注结束轻钵音：已静音（点击开启）"
                    ) {
                        engine.toggleGentleChime()
                    }

                    topIconButton(
                        icon: "sidebar.right",
                        active: showInspector && activeTab == .now,
                        disabled: activeTab != .now || engine.currentMilestone == nil,
                        help: "显示或收起当前任务的资料与笔记 (⌘I)"
                    ) {
                        withAnimation(.snappy(duration: 0.22)) {
                            showInspector.toggle()
                        }
                    }
                }
                .padding(.trailing, 18)
            }

            // CENTER: Open floating tabs with a hollowed Liquid Glass pill gliding smoothly under the active tab!
            // Zero heavy notch bar; mathematically locked to exact window center across all 3 pages!
            HStack(spacing: 4) {
                ForEach(WorkspaceTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        withAnimation(.snappy(duration: 0.24)) {
                            if tab != .now { showInspector = false }
                            activeTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(
                                isSelected
                                    ? (isImmersive ? Color.white : Color.primary)
                                    : (isImmersive ? Color.white.opacity(0.70) : Color.primary.opacity(0.58))
                            )
                            .shadow(color: isImmersive ? Color.black.opacity(0.28) : .clear, radius: 4, y: 1)
                            .frame(width: 68, height: 30)
                            .background {
                                if isSelected {
                                    Color.clear
                                        .modifier(HollowLiquidGlassModifier(shape: Capsule(), onVideo: isImmersive))
                                        .matchedGeometryEffect(id: "activeTabGlass", in: tabGlassNS)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(height: 54)
    }

    private func topIconButton(
        icon: String,
        active: Bool = false,
        disabled: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(
                    disabled
                        ? (isImmersive ? Color.white.opacity(0.24) : Color.primary.opacity(0.22))
                        : (active
                            ? (isImmersive ? engine.ambientScene.ringAccent : Color.accentColor)
                            : (isImmersive ? Color.white.opacity(0.86) : Color.primary.opacity(0.74)))
                )
                .frame(width: 30, height: 30)
                .modifier(HollowLiquidGlassModifier(shape: Circle(), onVideo: isImmersive, subtle: !active))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
    }

    private var planMenu: some View {
        Menu {
            Section("学习计划") {
                if engine.plans.isEmpty {
                    Text("暂无学习计划")
                } else {
                    ForEach(engine.plans) { plan in
                        Button {
                            engine.switchPlan(to: plan.id)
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
            }
            Button("在 Finder 中打开 plans 文件夹") {
                NSWorkspace.shared.open(engine.store.plansDir)
            }
            Button("刷新本地计划") {
                engine.reloadPlansFromDisk()
            }
            Divider()
            Menu("背景场景（\(engine.ambientScene.label)）") {
                ForEach(AmbientScene.allCases) { scene in
                    Button {
                        engine.setAmbientScene(scene)
                    } label: {
                        if engine.ambientScene == scene {
                            Label(scene.label, systemImage: "checkmark")
                        } else {
                            Label(scene.label, systemImage: scene.icon)
                        }
                    }
                }
                Divider()
                Button("选择循环背景视频 (.mp4 / .mov)...") {
                    engine.pickCustomBackgroundVideo()
                    activeTab = .now
                }
            }
            Divider()
            Button("复制 Agent MCP 配置") {
                engine.copyMCPConfigToPasteboard()
            }
            if engine.hasPlans {
                Divider()
                Button("删除当前计划...", role: .destructive) {
                    confirmDeletePlan = true
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(engine.activePlan.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isImmersive ? Color.white.opacity(0.95) : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isImmersive ? Color.white.opacity(0.72) : Color.secondary)
            }
            .padding(.horizontal, 14)
            .frame(height: 30)
            .frame(maxWidth: 230, alignment: .leading)
            .modifier(HollowLiquidGlassModifier(shape: Capsule(), onVideo: isImmersive))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("切换、导入或管理 Study Plan")
    }

    private func handleDroppedVideo(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
            let ext = url.pathExtension.lowercased()
            guard ["mp4", "mov", "m4v"].contains(ext) else { return }
            Task { @MainActor in
                engine.setCustomVideoURL(url)
            }
        }
        return true
    }
}

/// Real hollowed Liquid Glass on macOS 26+ (refractive clear glass, no dark notch box!) with clean macOS 14-15 fallback.
private struct HollowLiquidGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let onVideo: Bool
    var subtle: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(
                    shape
                        .fill(
                            onVideo
                                ? (subtle ? Color.white.opacity(0.08) : Color.white.opacity(0.14))
                                : (subtle ? Color.primary.opacity(0.05) : Color.primary.opacity(0.09))
                        )
                        .overlay(
                            shape.stroke(
                                onVideo ? Color.white.opacity(0.24) : Color(nsColor: .separatorColor),
                                lineWidth: 0.75
                            )
                        )
                )
        }
    }
}

/// Native macOS window dragging area strictly confined to the empty top bar space.
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView {
        DragNSView()
    }
    func updateNSView(_ nsView: DragNSView, context: Context) {}

    final class DragNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
