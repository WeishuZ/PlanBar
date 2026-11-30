import AppKit
import PlanBarCore
import SwiftUI

/// Pure native macOS Menu Bar popover (Apple Clock / Control Center restraint).
struct MenuBarPopoverView: View {
    @Bindable var engine: FocusEngine
    @Environment(\.openWindow) private var openWindow
    @State private var showOverview = false

    var body: some View {
        VStack(spacing: 0) {
            // Native compact popover header
            HStack(spacing: 8) {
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
                    Button("打开主窗口") {
                        openWindow(id: "main")
                        NSApp.activate()
                    }
                    Divider()
                    Button("退出 PlanBar", role: .destructive) {
                        NSApp.terminate(nil)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(engine.activePlan.title)
                            .font(.headline)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                Button {
                    openWindow(id: "main")
                    NSApp.activate()
                } label: {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("打开主窗口")

                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        showOverview.toggle()
                    }
                } label: {
                    Image(systemName: showOverview ? "timer" : "chart.bar")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(showOverview ? "返回番茄钟" : "查看概览")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            if showOverview {
                OverviewView(engine: engine) {
                    withAnimation(.snappy(duration: 0.18)) { showOverview = false }
                }
                .padding(14)
            } else {
                FocusRingView(engine: engine) {
                    withAnimation(.snappy(duration: 0.18)) { showOverview = true }
                }
                .padding(14)
            }
        }
        .frame(width: 316)
    }
}
