import SwiftUI
import TaskCore

struct TaskRow: View {
    let task: TaskItem
    let onToggleDone: () -> Void
    let onStartTimer: () -> Void

    private var isDone: Bool { task.state == .done }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onToggleDone) {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isDone ? Color.teal : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(isDone ? "task.undone" : "task.done"))

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.body)
                    .strikethrough(isDone)
                    .foregroundStyle(isDone ? .secondary : .primary)
                HStack(spacing: 8) {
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
                            .foregroundStyle(Color.teal)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)

            if !isDone {
                Button(action: onStartTimer) {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("task.timer.open"))
            }
        }
        .padding(.vertical, 4)
    }
}
