import SwiftUI
import TaskCore

/// One task as a soft row: a round check, the title, its duration, and a play button for the timer.
/// Meant to sit in a card (see `dsListCard`). Done tasks are calmer, never struck out harshly.
struct TaskRow: View {
    let task: TaskItem
    let onToggleDone: () -> Void
    let onStartTimer: () -> Void

    private var isDone: Bool { task.state == .done }

    var body: some View {
        HStack(spacing: DSSpace.s) {
            Button(action: onToggleDone) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isDone ? DSColor.done : DSColor.textSecondary)
                    .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(isDone ? "task.undone" : "task.done"))

            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(task.title)
                    .font(DSFont.body)
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? DSColor.textSecondary : DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                HStack(spacing: DSSpace.s) {
                    Label {
                        Text("task.row.minutes \(task.estimatedMinutes)")
                    } icon: {
                        Image(systemName: "clock")
                    }
                    if !task.steps.isEmpty {
                        Text("task.row.steps \(task.completedStepCount) \(task.steps.count)")
                    }
                    if task.state == .inProgress {
                        Text("task.state.inProgress")
                            .foregroundStyle(DSColor.done)
                    }
                }
                .font(DSFont.caption)
                .foregroundStyle(DSColor.textSecondary)
            }
            Spacer(minLength: 0)

            if !isDone {
                Button(action: onStartTimer) {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(DSColor.accent)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("task.timer.open"))
            }
        }
    }
}
