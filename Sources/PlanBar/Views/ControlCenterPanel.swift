import AppKit
import Observation
import PlanBarCore
import SwiftUI

/// Native macOS 26 Tahoe Control Center-grade floating glass panel anchored to NSStatusItem.
/// Uses Apple's real AppKit `NSGlassEffectView` on a borderless transparent `NSPanel`
/// (escaping legacy SwiftUI MenuBarExtra/NSPopover milky boxes completely!).
@MainActor
final class ControlCenterStatusController: NSObject {
    private let engine: FocusEngine
    private let onOpenMainWindow: () -> Void

    private var statusItem: NSStatusItem!
    private var panel: FloatingGlassPanel!
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var observationTask: Task<Void, Never>?

    private let panelSize = NSSize(width: 284, height: 150)

    init(engine: FocusEngine, onOpenMainWindow: @escaping () -> Void) {
        self.engine = engine
        self.onOpenMainWindow = onOpenMainWindow
        super.init()
        setupStatusItem()
        setupPanel()
        startObservingEngine()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageLeading
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        button.target = self
        button.action = #selector(togglePanel(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseUp])
        refreshStatusButton()
    }

    private func setupPanel() {
        let contentView = MenuBarPopoverView(
            engine: engine,
            onOpenMainWindow: { [weak self] in
                self?.hidePanel(animated: false)
                self?.onOpenMainWindow()
            }
        )
        panel = FloatingGlassPanel(size: panelSize, rootView: contentView)
    }

    private func startObservingEngine() {
        observationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                self.refreshStatusButton()
                await withCheckedContinuation { continuation in
                    withObservationTracking {
                        _ = self.engine.menuBarIcon
                        _ = self.engine.menuBarText
                    } onChange: {
                        continuation.resume()
                    }
                }
            }
        }
    }

    private func refreshStatusButton() {
        guard let button = statusItem.button else { return }
        let symConfig = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
        let img = NSImage(systemSymbolName: engine.menuBarIcon, accessibilityDescription: "PlanBar")?
            .withSymbolConfiguration(symConfig)
        img?.isTemplate = true
        button.image = img

        let text = engine.menuBarText
        if text.isEmpty {
            button.title = ""
        } else {
            button.title = " " + text
        }
    }

    @objc private func togglePanel(_ sender: AnyObject?) {
        if panel.isVisible {
            hidePanel(animated: true)
        } else {
            showPanel()
        }
    }

    func showPanel() {
        positionPanelUnderStatusItem()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        installDismissMonitors()
    }

    func hidePanel(animated: Bool) {
        removeDismissMonitors()
        guard panel.isVisible else { return }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    self?.panel.orderOut(nil)
                }
            }
        } else {
            panel.orderOut(nil)
        }
    }

    private func positionPanelUnderStatusItem() {
        guard let button = statusItem.button,
              let btnWindow = button.window else { return }

        let btnRectInWindow = button.convert(button.bounds, to: nil)
        let btnRectOnScreen = btnWindow.convertToScreen(btnRectInWindow)
        let screenFrame = btnWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero

        var x = btnRectOnScreen.midX - panelSize.width / 2.0
        // Keep a crisp 10pt margin from screen edges just like macOS Control Center
        x = min(max(x, screenFrame.minX + 10), screenFrame.maxX - panelSize.width - 10)
        let y = btnRectOnScreen.minY - panelSize.height - 6.0

        panel.setFrame(NSRect(x: x, y: y, width: panelSize.width, height: panelSize.height), display: true)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hidePanel(animated: true)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown && event.keyCode == 53 { // Escape
                self.hidePanel(animated: true)
                return nil
            }
            if event.type == .leftMouseDown {
                // Click inside another PlanBar window (e.g. Main Window) dismisses the floating control center panel
                if let win = event.window,
                   win !== self.panel,
                   win !== self.statusItem.button?.window,
                   !String(describing: type(of: win)).contains("Menu") {
                    self.hidePanel(animated: true)
                }
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localKeyMonitor {
            NSEvent.removeMonitor(m)
            localKeyMonitor = nil
        }
    }
}

/// Borderless, transparent, floating NSPanel backed directly by macOS 26 Tahoe's native `NSGlassEffectView`.
final class FloatingGlassPanel: NSPanel {
    init<Content: View>(size: NSSize, rootView: Content) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        let bounds = NSRect(origin: .zero, size: size)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = []
        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.cornerRadius = 24
        hostingView.layer?.masksToBounds = true

        if #available(macOS 26.0, *) {
            // Wrap NSGlassEffectView inside a transparent container with hasShadow = false
            // so WindowServer never draws a rectangular 1px border around the curved glass corners!
            let container = NSView(frame: bounds)
            container.wantsLayer = true
            container.layer?.backgroundColor = NSColor.clear.cgColor

            let glass = NSGlassEffectView(frame: bounds)
            glass.autoresizingMask = [.width, .height]
            glass.style = .regular
            glass.cornerRadius = 24
            glass.contentView = hostingView
            container.addSubview(glass)
            contentView = container
        } else {
            let vfx = NSVisualEffectView(frame: bounds)
            vfx.autoresizingMask = [.width, .height]
            vfx.material = .hudWindow
            vfx.blendingMode = .behindWindow
            vfx.state = .active
            vfx.wantsLayer = true
            vfx.layer?.cornerRadius = 22
            vfx.layer?.masksToBounds = true
            vfx.addSubview(hostingView)
            contentView = vfx
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
