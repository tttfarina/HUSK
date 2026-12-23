import SwiftUI
import TaskCore

/// The "Today" tab: what to do now, one calm list.
struct TodayView: View {
    @Bindable var model: TodayViewModel
    @State private var isCreating = false
    @State private var taskBeingEdited: TaskItem?
    @State private var timerTask: TaskItem?
    @State private var taskToDelete: TaskItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            Group {
                if model.today.isEmpty && model.unscheduled.isEmpty {
                    TodayEmptyView()
                } else {
                    list
                }
            }
            .navigationTitle(Text("today.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isCreating = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel(Text("task.add"))
                }
            }
            .animation(reduceMotion ? nil : .default, value: model.today.map(\.id))
        }
        .onAppear { model.reload() }
        .sheet(isPresented: $isCreating) {
            TaskEditSheet(model: model, task: nil)
        }
        .sheet(item: $taskBeingEdited) { task in
            TaskEditSheet(model: model, task: task)
        }
        .fullScreenCover(item: $timerTask, onDismiss: { model.reload() }) { task in
            TimerView(task: task, store: model.store)
        }
        .confirmationDialog(Text("task.delete.confirm.title"), isPresented: deleteDialogBinding, titleVisibility: .visible) {
            Button("task.delete", role: .destructive) {
                if let task = taskToDelete { model.delete(task) }
                taskToDelete = nil
            }
            Button("task.form.cancel", role: .cancel) { taskToDelete = nil }
        } message: {
            Text("task.delete.confirm.message")
        }
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(get: { taskToDelete != nil }, set: { if !$0 { taskToDelete = nil } })
    }

    private var list: some View {
        List {
            if !model.today.isEmpty {
                Section { rows(model.today, isUnscheduled: false) }
            }
            if !model.unscheduled.isEmpty {
                Section(header: Text("today.section.unscheduled")) {
                    rows(model.unscheduled, isUnscheduled: true)
                }
            }
        }
        .dsScreenBackground()
    }

    private func rows(_ tasks: [TaskItem], isUnscheduled: Bool) -> some View {
        ForEach(tasks) { task in
            TaskRow(
                task: task,
                onToggleDone: { model.toggleDone(task) },
                onStartTimer: { timerTask = task }
            )
            .contentShape(Rectangle())
            .onTapGesture { taskBeingEdited = task }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { taskToDelete = task } label: {
                    Label("task.delete", systemImage: "trash")
                }
            }
            .swipeActions(edge: .leading) {
                if isUnscheduled {
                    Button { model.planForToday(task) } label: {
                        Label("task.plan.today", systemImage: "calendar.badge.plus")
                    }
                    .tint(DSColor.accent)
                }
            }
            .accessibilityAction(named: Text("task.edit")) { taskBeingEdited = task }
            .accessibilityAction(named: Text("task.delete")) { taskToDelete = task }
        }
    }
}

private struct TodayEmptyView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sun.max")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("today.empty.title")
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
            Text("today.empty.hint")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .accessibilityElement(children: .combine)
    }
}
