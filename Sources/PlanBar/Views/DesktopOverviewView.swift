import PlanBarCore
import SwiftUI

/// High-legibility native macOS Time Overview & 12-Week Study Activity page.
struct DesktopOverviewView: View {
    @Bindable var engine: FocusEngine
    var onSelectMilestone: (MilestoneItem) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("时间总览与活动")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(
                            engine.hasPlans
                                ? "\(engine.activePlan.title) · 已完成 \(engine.completedCount) / \(engine.totalCount) 个 Milestone"
                                : "未导入计划 · 随时可以纯专注计时，或从左上角菜单导入计划"
                        )
                            .font(.system(size: 13))
                            .foregroundStyle(.primary.opacity(0.72))
                    }
                    Spacer()
                    if let next = engine.currentMilestone {
                        Button("继续下一站") {
                            onSelectMilestone(next)
                        }
                        .controlSize(.large)
                        .buttonStyle(.borderedProminent)
                    }
                }

                Divider()

                HStack(spacing: 0) {
                    statColumn(title: "今日专注", value: DateUtil.formatDuration(engine.todayMinutes))
                    Divider().frame(height: 36)
                    statColumn(title: "本周专注", value: DateUtil.formatDuration(engine.thisWeekMinutes))
                    Divider().frame(height: 36)
                    statColumn(title: "累计专注", value: DateUtil.formatDuration(engine.totalMinutes))
                    Divider().frame(height: 36)
                    statColumn(title: "完成进度", value: "\(Int(round(engine.planProgressRatio * 100)))%")
                }
                .padding(.vertical, 6)

                Divider()

                // 12-Week Study Activity Heatmap
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("近 12 周学习活动")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))
                        Spacer()
                        HStack(spacing: 4) {
                            Text("少").font(.system(size: 11)).foregroundStyle(.primary.opacity(0.65))
                            ForEach([0, 25, 50, 100], id: \.self) { m in
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(heatColor(for: m))
                                    .frame(width: 11, height: 11)
                            }
                            Text("多").font(.system(size: 11)).foregroundStyle(.primary.opacity(0.65))
                        }
                    }

                    let days = engine.activityGrid84Days
                    LazyHGrid(
                        rows: Array(repeating: GridItem(.fixed(15), spacing: 4), count: 7),
                        spacing: 4
                    ) {
                        ForEach(days) { day in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(heatColor(for: day.minutes))
                                .frame(width: 15, height: 15)
                                .help("\(day.dateKey)：\(day.minutes) 分钟")
                        }
                    }

                    if !engine.activePlanTagBreakdown.isEmpty {
                        HStack(spacing: 12) {
                            ForEach(engine.activePlanTagBreakdown) { item in
                                Text("\(item.tag) \(DateUtil.formatDuration(item.minutes))")
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(.primary.opacity(0.75))
                            }
                        }
                        .padding(.top, 4)
                    }
                }

                Divider()

                // Recent Sessions
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("最近专注记录")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.85))
                        Spacer()
                        Text("共 \(engine.progress.sessions.count) 次")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.65))
                    }

                    if engine.progress.sessions.isEmpty {
                        Text("还没有专注记录。从左侧选一个 Milestone，按 ⌘↩ 或点击工具栏开始专注。")
                            .font(.system(size: 14))
                            .foregroundStyle(.primary.opacity(0.70))
                            .padding(.vertical, 6)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(engine.progress.sessions.prefix(15).enumerated()), id: \.element.id) { idx, session in
                                HStack(spacing: 10) {
                                    Text(session.date)
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(.primary.opacity(0.62))
                                    if let tag = session.tag {
                                        Text(tag)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.primary.opacity(0.72))
                                    }
                                    Text(session.milestoneTitle)
                                        .font(.system(size: 14))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("+\(session.minutes)m")
                                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.green)
                                }
                                .padding(.vertical, 8)

                                if idx < min(15, engine.progress.sessions.count) - 1 {
                                    Divider().opacity(0.6)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func statColumn(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.primary.opacity(0.68))
            Text(value)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heatColor(for minutes: Int) -> Color {
        if minutes >= 100 { return .green }
        if minutes >= 50 { return .green.opacity(0.75) }
        if minutes >= 25 { return .green.opacity(0.50) }
        if minutes > 0 { return .green.opacity(0.30) }
        return Color.primary.opacity(0.11)
    }
}
