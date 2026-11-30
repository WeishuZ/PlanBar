import AppKit
import SwiftUI

final class PlanBarAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for win in sender.windows where win.identifier?.rawValue.contains("main") == true {
                win.makeKeyAndOrderFront(nil)
            }
        }
        sender.activate()
        return true
    }
}

@main
struct PlanBarApp: App {
    @NSApplicationDelegateAdaptor(PlanBarAppDelegate.self) private var appDelegate
    @State private var engine = FocusEngine()

    var body: some Scene {
        // 1. Spacious Native macOS Desktop Workspace (Linear-style NavigationSplitView + Liquid Glass)
        Window("PlanBar", id: "main") {
            DesktopWorkspaceView(engine: engine)
        }
        .defaultSize(width: 980, height: 680)
        .windowToolbarStyle(.unified)

        // 2. Ultra-Minimal Forest-Style Menu Bar Companion (Title + 25m Timer + Break/Continue/Switch)
        MenuBarExtra {
            MenuBarPopoverView(engine: engine)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: engine.menuBarIcon)
                if !engine.menuBarText.isEmpty {
                    Text(engine.menuBarText)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
