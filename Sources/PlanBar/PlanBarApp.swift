import AppKit
import SwiftUI

@MainActor
final class PlanBarAppDelegate: NSObject, NSApplicationDelegate {
    private var statusController: ControlCenterStatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        statusController = ControlCenterStatusController(
            engine: FocusEngine.shared,
            onOpenMainWindow: { [weak self] in
                self?.bringMainWindowToFront()
            }
        )
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            bringMainWindowToFront()
        } else {
            sender.activate()
        }
        return true
    }

    func bringMainWindowToFront() {
        for win in NSApp.windows where !(win is FloatingGlassPanel) && win.canBecomeMain {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        // Fallback: ask SwiftUI scene to open if closed
        NSApp.activate()
    }
}

/// Removes the grey macOS titlebar strip completely so the full-bleed canvas extends seamlessly behind traffic lights.
struct SeamlessWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { [weak v] in
            guard let win = v?.window else { return }
            configure(win)
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let win = nsView.window {
            configure(win)
        }
    }

    private func configure(_ win: NSWindow) {
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        if !win.styleMask.contains(.fullSizeContentView) {
            win.styleMask.insert(.fullSizeContentView)
        }
        win.isMovableByWindowBackground = false
        win.toolbar = nil
    }
}

@main
struct PlanBarApp: App {
    @NSApplicationDelegateAdaptor(PlanBarAppDelegate.self) private var appDelegate
    @State private var engine = FocusEngine.shared

    var body: some Scene {
        Window("PlanBar", id: "main") {
            DesktopWorkspaceView(engine: engine)
                .background(SeamlessWindowConfigurator())
        }
        .defaultSize(width: 960, height: 680)
        .windowStyle(.hiddenTitleBar)
    }
}
