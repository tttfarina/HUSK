import SwiftUI
import PlannerCore
import TaskCore

/// A task opened from "Today" or from the agenda: everything that can be done with it, off the main screens.
struct TaskDetailSheet: View {
    let task: TaskItem
    /// The model of the day the task was opened from.
    let plannerModel: PlannerViewModel
    let todayModel: TodayViewModel
    let level: FocusLevel
    let onChanged: () -> Void

    @State private var showsTimer = false
    @State private var isEditing = false
    @State private var blockBeingEdited: PlannerBlock?
    @State private var confirmsDelete = false
    /// Deleted once the sheet is gone: nothing on screen reads the task any more.
    @State private var deletesOnClose = false
    @Environment(\.dismiss) private var dismiss

    private var block: PlannerBlock? { plannerModel.blocks.first { $0.id == task.id } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DSSpace.m) {
                    // The remaining time follows the clock.
                    TimelineView(.everyMinute) { context in card(at: context.date) }
                    SoftButton(title: "task.edit", systemImage: "pencil", kind: .secondary) { isEditing = true }
                    if let block, !block.isDone {
                        SoftButton(title: "todo.detail.schedule", systemImage: "clock", kind: .secondary) {
                            blockBeingEdited = block
                        }
                    }
                    SoftButton(title: "task.delete", systemImage: "trash", kind: .secondary) { confirmsDelete = true }
                }
                .padding(DSSpace.l)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $isEditing, onDismiss: changed) {
            TaskEditSheet(model: todayModel, task: task)
        }
        .sheet(item: $blockBeingEdited, onDismiss: changed) { block in
            BlockEditSheet(model: plannerModel, block: block, defaultStart: block.startMinute)
        }
        .fullScreenCover(isPresented: $showsTimer, onDismiss: changed) {
            TimerView(task: task, store: plannerModel.store)
        }
        .confirmationDialog(
            Text("task.delete.confirm.title"), isPresented: $confirmsDelete, titleVisibility: .visible
        ) {
            Button("task.delete", role: .destructive) {
                deletesOnClose = true
                dismiss()
            }
            Button("task.form.cancel", role: .cancel) {}
        } message: {
            Text("task.delete.confirm.message")
        }
        .alert(Text("error.save.title"), isPresented: Bindable(todayModel).saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
        .onDisappear {
            guard deletesOnClose else { return }
            deletesOnClose = false
            todayModel.delete(task)
            onChanged()
        }
    }

    private func card(at date: Date) -> some View {
        let current = block
        let minute = plannerModel.nowMinute(at: date)
        let isRunning = current.map { plannerModel.status(of: $0, at: date) == .current } ?? false
        let next = minute.flatMap { now in
            plannerModel.blocks.first { !$0.isDone && !$0.needsReplanning && $0.startMinute > now }
        }
        return NowCard(
            task: task,
            minutesRemaining: isRunning ? current.flatMap { value in minute.map { value.endMinute - $0 } } : nil,
            level: level,
            canShiftNext: isRunning && next != nil,
            actions: NowCard.Actions(
                start: { showsTimer = true },
                done: {
                    todayModel.toggleDone(task)
                    changed()
                    dismiss()
                },
                toggleStep: { todayModel.toggleStep($0); changed() },
                adjustMinutes: { adjust(by: $0, atMinute: minute) },
                shiftNext: {
                    if let next { plannerModel.move(id: next.id, byMinutes: PlannerLogic.snapStep) }
                    changed()
                },
                notToday: {
                    putAside()
                    dismiss()
                },
                restore: {
                    plannerModel.restore(id: task.id)
                    changed()
                    dismiss()
                }))
    }

    private func changed() {
        if plannerModel.saveFailed {
            plannerModel.saveFailed = false
            todayModel.saveFailed = true // one calm message
        }
        onChanged()
    }

    private func adjust(by delta: Int, atMinute minute: Int?) {
        if let block {
            // On another day nothing has started yet: the whole duration can change.
            let duration = NowNextFocus.adjustedDuration(of: block, by: delta, atMinute: minute ?? block.startMinute)
            plannerModel.updateBlock(
                id: block.id, title: block.title, startMinute: block.startMinute,
                duration: min(TaskLimits.maxMinutes, duration), icon: block.icon, color: block.color)
        } else {
            let minutes = min(TaskLimits.maxMinutes, max(PlannerLogic.minDuration, task.estimatedMinutes + delta))
            todayModel.update(
                task, title: task.title, minutes: minutes, plannedDate: task.plannedDate, steps: drafts)
        }
        changed()
    }

    /// "Not today": a block waits in the list to replan, a task without a time just loses its day.
    private func putAside() {
        if let block {
            plannerModel.skipToday(id: block.id)
        } else {
            todayModel.update(
                task, title: task.title, minutes: task.estimatedMinutes, plannedDate: nil, steps: drafts)
        }
        changed()
    }

    private var drafts: [StepDraft] {
        task.orderedSteps.map { StepDraft(id: $0.id, title: $0.title, isDone: $0.isDone) }
    }
}
