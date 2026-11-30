import PlanBarCore
import SwiftUI

/// Compact Menu Bar Overview & Activity view (pure native macOS).
struct OverviewView: View {
    @Bindable var engine: FocusEngine
    var onSelectToFocus: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                statCell(label: "今日", value: DateUtil.formatDuration(engine.todayMinutes))
                Divider().frame(height: 24)
                statCell(label: "本周", value: DateUtil.formatDuration(engine.thisWeekMinutes))
                Divider().frame(height: 24)
                statCell(label: "累计", value: DateUtil.formatDuration(engine.totalMinutes))
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("近 12 周活动")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if engine.hasPlans {
                        Text("\(engine.completedCount)/\(engine.totalCount)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                let days = engine.activityGrid84Days
                LazyHGrid(
                    rows: Array(repeating: GridItem(.fixed(10), spacing: 3), count: 7),
                    spacing: 3
                ) {
                    ForEach(days) { day in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(heatColor(for: day.minutes))
                            .frame(width: 10, height: 10)
                            .help("\(day.dateKey)：\(day.minutes) 分钟")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }

            Divider()

            if engine.hasPlans {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(engine.activePlan.milestones) { item in
                            let done = engine.completedSet.contains(item.id)
                            let active = engine.currentMilestone?.id == item.id
                            HStack(spacing: 8) {
                                Button {
                                    engine.toggleMilestoneDone(item)
                                } label: {
                                    Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                        .font(.caption)
                                        .foregroundStyle(done ? .green : .secondary)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    engine.selectMilestone(item)
                                    onSelectToFocus()
                                } label: {
                                    Text(item.title)
                                        .font(.caption)
                                        .strikethrough(done)
                                        .foregroundStyle(done ? .secondary : .primary)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(active ? Color.accentColor.opacity(0.14) : Color.clear)
                            )
                        }
                    }
                }
                .frame(height: 164)
            } else {
                VStack(spacing: 8) {
                    Text("暂无学习计划")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.80))
                    Button("导入学习计划 (.md / .json)...") {
                        engine.importStudyPlan()
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
        }
    }

    private func statCell(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.primary.opacity(0.68))
        }
        .frame(maxWidth: .infinity)
    }

    private func heatColor(for minutes: Int) -> Color {
        if minutes >= 100 { return .green }
        if minutes >= 50 { return .green.opacity(0.75) }
        if minutes >= 25 { return .green.opacity(0.50) }
        if minutes > 0 { return .green.opacity(0.30) }
        return Color.primary.opacity(0.11)
    }
}
