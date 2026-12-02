import PlanBarCore
import SwiftUI

/// Unified atmospheric Time Overview & 12-Week Activity page (⌘3)
/// matching the exact centered 740pt frosted card layout of Roadmap (⌘2) & Now (⌘1).
struct DesktopOverviewView: View {
    @Bindable var engine: FocusEngine
    var onSelectMilestone: (MilestoneItem) -> Void

    // Follows window's active ambient scene (frosted live video backdrop vs pure minimal native)
    private var isImmersive: Bool { engine.ambientScene.isImmersiveDark }
    private var primaryText: Color { isImmersive ? .white : .primary }
    private var secondaryText: Color { isImmersive ? Color.white.opacity(0.68) : Color.primary.opacity(0.68) }
    private var cardBackground: Color { isImmersive ? Color.black.opacity(0.24) : Color(nsColor: .controlBackgroundColor) }
    private var cardBorder: Color { isImmersive ? Color.white.opacity(0.13) : Color(nsColor: .separatorColor).opacity(0.75) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("回顾与活动")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(primaryText)
                        Text(
                            engine.hasPlans
                                ? "\(engine.activePlan.title) · 已完成 \(engine.completedCount) / \(engine.totalCount) 项任务"
                                : "未导入计划 · 随时可以纯专注计时，或从左上角菜单导入计划"
                        )
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                    }
                    Spacer()
                    if let next = engine.currentMilestone {
                        if isImmersive {
                            Button {
                                onSelectMilestone(next)
                            } label: {
                                Label("回到此刻舞台", systemImage: "play.fill")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Color(red: 0.06, green: 0.08, blue: 0.11))
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(Color.white.opacity(0.92)))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button("回到此刻舞台") {
                                onSelectMilestone(next)
                            }
                            .controlSize(.large)
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }

                // Stats Strip Card
                HStack(spacing: 0) {
                    statColumn(title: "今日专注", value: DateUtil.formatDuration(engine.todayMinutes))
                    Rectangle().fill(cardBorder).frame(width: 0.5, height: 36)
                    statColumn(title: "本周专注", value: DateUtil.formatDuration(engine.thisWeekMinutes))
                    Rectangle().fill(cardBorder).frame(width: 0.5, height: 36)
                    statColumn(title: "累计专注", value: DateUtil.formatDuration(engine.totalMinutes))
                    Rectangle().fill(cardBorder).frame(width: 0.5, height: 36)
                    statColumn(title: "完成进度", value: "\(Int(round(engine.planProgressRatio * 100)))%")
                }
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(cardBackground)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                )

                // 12-Week Study Activity Heatmap Card
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("近 12 周学习活动")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.90))
                        Spacer()
                        HStack(spacing: 4) {
                            Text("少").font(.system(size: 11)).foregroundStyle(secondaryText)
                            ForEach([0, 25, 50, 100], id: \.self) { m in
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(heatColor(for: m))
                                    .frame(width: 11, height: 11)
                            }
                            Text("多").font(.system(size: 11)).foregroundStyle(secondaryText)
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
                                    .foregroundStyle(secondaryText)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(cardBackground)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                )

                // Recent Sessions Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("最近专注记录")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(primaryText.opacity(0.90))
                        Spacer()
                        Text("共 \(engine.progress.sessions.count) 次")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundStyle(secondaryText)
                    }

                    if engine.progress.sessions.isEmpty {
                        Text("还没有专注记录。回到「此刻」舞台，按 ⌘↩ 开始你的第一轮专注。")
                            .font(.system(size: 13.5))
                            .foregroundStyle(secondaryText)
                            .padding(.vertical, 6)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(engine.progress.sessions.prefix(15).enumerated()), id: \.element.id) { idx, session in
                                HStack(spacing: 10) {
                                    Text(session.date)
                                        .font(.system(size: 12).monospacedDigit())
                                        .foregroundStyle(secondaryText)
                                    if let tag = session.tag {
                                        Text(tag)
                                            .font(.system(size: 12))
                                            .foregroundStyle(secondaryText)
                                    }
                                    Text(session.subtaskTitle ?? session.milestoneTitle)
                                        .font(.system(size: 14))
                                        .foregroundStyle(primaryText)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("+\(session.minutes)m")
                                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                                        .foregroundStyle(Color(red: 0.48, green: 0.90, blue: 0.68))
                                }
                                .padding(.vertical, 8)

                                if idx < min(15, engine.progress.sessions.count) - 1 {
                                    Rectangle()
                                        .fill(cardBorder.opacity(0.65))
                                        .frame(height: 0.5)
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(cardBackground)
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(cardBorder, lineWidth: 0.5))
                )
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 22)
            .frame(maxWidth: 740, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func statColumn(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(secondaryText)
            Text(value)
                .font(.system(size: 22, weight: .semibold).monospacedDigit())
                .foregroundStyle(primaryText)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heatColor(for minutes: Int) -> Color {
        if minutes >= 100 { return Color(red: 0.36, green: 0.88, blue: 0.60) }
        if minutes >= 50 { return Color(red: 0.36, green: 0.88, blue: 0.60).opacity(0.75) }
        if minutes >= 25 { return Color(red: 0.36, green: 0.88, blue: 0.60).opacity(0.52) }
        if minutes > 0 { return Color(red: 0.36, green: 0.88, blue: 0.60).opacity(0.32) }
        return isImmersive ? Color.white.opacity(0.10) : Color.primary.opacity(0.10)
    }
}
