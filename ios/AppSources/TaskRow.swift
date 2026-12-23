import SwiftUI
import PlannerCore
import TaskCore

/// One task as a soft row: a round check, the title, its duration, and a play button for the timer.
/// Meant to sit in a list (see `dsListCard`). Done tasks are calmer, never struck out. The details wrap with large text.
struct TaskRow: View {
    let task: TaskItem
    let onToggleDone: () -> Void
    let onStartTimer: () -> Void

    private var isDone: Bool { task.state == .done }

    /// "11:00 · 20 min", or only the duration when the task has no time.
    private var timing: String {
        let minutes = PlannerFormat.minutes(task.estimatedMinutes)
        guard let start = task.startMinuteOfDay else { return minutes }
        let time = PlannerFormat.time(PlannerLogic.date(on: Date(), atMinute: start, calendar: .current))
        return "\(time) · \(minutes)"
    }

    var body: some View {
        HStack(spacing: DSSpace.s) {
            Button(action: onToggleDone) {
                CheckMark(isDone: isDone)
                    .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(isDone ? "task.undone" : "task.done"))

            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(task.title)
                    .font(DSFont.body)
                    .foregroundStyle(isDone ? DSColor.textSecondary : DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                FlowLayout(spacing: DSSpace.m) {
                    CategoryLabel(domain: task.domain)
                    Text(timing)
                    if !task.steps.isEmpty {
                        Text("task.row.steps \(task.completedStepCount) \(task.steps.count)")
                    }
                    if task.state == .inProgress {
                        Text("task.state.inProgress")
                            .foregroundStyle(DSColor.done)
                    }
                }
                .font(DSFont.footnote.monospacedDigit())
                .foregroundStyle(DSColor.textSecondary)
            }
            Spacer(minLength: 0)

            if !isDone {
                Button(action: onStartTimer) {
                    Image(systemName: "play")
                        .font(DSFont.icon)
                        .foregroundStyle(DSColor.accentText)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("task.timer.open"))
            }
        }
    }
}
