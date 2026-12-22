import SwiftUI
import TaskCore

/// The "Focus" tab: pick a duration, optionally a task, and start the existing visual timer.
struct FocusView: View {
    let store: TaskStore
    let todayModel: TodayViewModel
    /// Duration asked by the assistant ("timer 25 minutes"). Applied once, then cleared.
    @Binding var requestedMinutes: Int?

    private static let presets = [5, 10, 15, 25, 45, 60]

    @State private var minutes = 25
    @State private var chosenTask: TaskItem?
    @State private var running: RunningTimer?
    @State private var tasks: [TaskItem] = []

    /// What the full-screen timer runs. A free timer uses a task that is never saved.
    private struct RunningTimer: Identifiable {
        let id = UUID()
        let task: TaskItem
        let minutes: Int
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Text("\(minutes)")
                        .font(.system(size: 72, weight: .semibold, design: .rounded).monospacedDigit())
                        .accessibilityLabel(Text("task.row.minutes \(minutes)"))
                    Text("focus.minutes").foregroundStyle(.secondary)
                    Stepper(value: $minutes, in: 1...TaskLimits.maxMinutes, step: 5) {
                        Text("focus.adjust")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                        ForEach(Self.presets, id: \.self) { preset in
                            Button { minutes = preset } label: {
                                Text("\(preset)").frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .tint(minutes == preset ? Color.accentColor : Color.secondary)
                            .accessibilityLabel(Text("task.row.minutes \(preset)"))
                        }
                    }
                    taskPicker
                    Button(action: start) {
                        Label("focus.start", systemImage: "play.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding()
            }
            .navigationTitle(Text("tab.focus"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { reloadTasks(); applyRequested() }
        .onChange(of: requestedMinutes) { applyRequested() }
        .fullScreenCover(item: $running, onDismiss: { todayModel.reload(); reloadTasks() }) { item in
            TimerView(task: item.task, store: store, minutes: item.minutes)
        }
    }

    private var taskPicker: some View {
        Picker(selection: $chosenTask) {
            Text("focus.task.none").tag(TaskItem?.none)
            ForEach(tasks) { task in
                Text(task.title).tag(TaskItem?.some(task))
            }
        } label: {
            Text("focus.task.label")
        }
        .pickerStyle(.menu)
        .frame(minHeight: 44)
        .onChange(of: chosenTask) {
            if let task = chosenTask { minutes = task.estimatedMinutes }
        }
    }

    private func reloadTasks() {
        tasks = ((try? store.allTasks()) ?? []).filter { $0.state != .done }
        if let chosenTask, !tasks.contains(where: { $0.id == chosenTask.id }) { self.chosenTask = nil }
    }

    private func applyRequested() {
        if let requested = requestedMinutes {
            minutes = min(max(requested, 1), TaskLimits.maxMinutes)
            requestedMinutes = nil
        }
    }

    private func start() {
        if let chosenTask {
            running = RunningTimer(task: chosenTask, minutes: minutes)
        } else {
            // Free timer: a task that is never inserted in the store, so nothing is saved.
            let free = TaskItem(title: L10n.string("focus.free.title"), estimatedMinutes: minutes)
            running = RunningTimer(task: free, minutes: minutes)
        }
    }
}
