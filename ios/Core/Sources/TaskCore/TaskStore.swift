import Foundation
import SwiftData

/// Reads and writes tasks on the device (no network).
/// Every method validates first, then mutates: a refused input leaves data unchanged.
@MainActor
public final class TaskStore {
    private let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
    }

    /// Creates a task with its steps.
    @discardableResult
    public func create(
        title: String,
        estimatedMinutes: Int = TaskLimits.defaultMinutes,
        plannedDate: Date?,
        steps: [StepDraft] = []
    ) throws -> TaskItem {
        let validTitle = try TaskValidation.validatedTitle(title)
        let minutes = try TaskValidation.validatedMinutes(estimatedMinutes)
        let validSteps = try TaskValidation.validatedSteps(steps)
        let date = now()
        let task = TaskItem(
            title: validTitle,
            estimatedMinutes: minutes,
            plannedDate: plannedDate,
            createdAt: date
        )
        context.insert(task)
        apply(validSteps, to: task)
        try context.save()
        return task
    }

    /// Creates a task from a note's text: default duration, planned today.
    /// Throws `titleTooLong` rather than cutting the text, so the note stays intact.
    @discardableResult
    public func createFromNote(text: String) throws -> TaskItem {
        try create(
            title: TaskValidation.collapsingWhitespace(text),
            plannedDate: now()
        )
    }

    /// All tasks, oldest first. Filtering and ordering for display is done by `TaskPlanner`.
    public func allTasks() throws -> [TaskItem] {
        try context.fetch(FetchDescriptor<TaskItem>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    /// Replaces title, duration, date and steps. Steps are matched by id; others are created,
    /// missing ones removed, positions renumbered from 0.
    public func update(
        _ task: TaskItem,
        title: String,
        estimatedMinutes: Int,
        plannedDate: Date?,
        steps: [StepDraft]
    ) throws {
        let validTitle = try TaskValidation.validatedTitle(title)
        let minutes = try TaskValidation.validatedMinutes(estimatedMinutes)
        let validSteps = try TaskValidation.validatedSteps(steps)
        task.title = validTitle
        task.estimatedMinutes = minutes
        task.plannedDate = plannedDate
        apply(validSteps, to: task)
        task.modifiedAt = now()
        try context.save()
    }

    public func setState(_ task: TaskItem, _ state: TaskState) throws {
        task.state = state
        task.modifiedAt = now()
        try context.save()
    }

    /// Flips a step. Returns the new value.
    @discardableResult
    public func toggleStep(_ step: TaskStep) throws -> Bool {
        step.isDone.toggle()
        step.task?.modifiedAt = now()
        try context.save()
        return step.isDone
    }

    /// Deletes the task and its steps (cascade).
    public func delete(_ task: TaskItem) throws {
        context.delete(task)
        try context.save()
    }

    /// Drafts to a task's steps, no save.
    private func apply(_ drafts: [StepDraft], to task: TaskItem) {
        var existing: [UUID: TaskStep] = [:]
        for step in task.steps { existing[step.id] = step }
        var kept: [TaskStep] = []
        for (index, draft) in drafts.enumerated() {
            if let id = draft.id, let step = existing[id] {
                step.title = draft.title
                step.isDone = draft.isDone
                step.position = index
                kept.append(step)
            } else {
                let step = TaskStep(title: draft.title, position: index, isDone: draft.isDone)
                context.insert(step)
                kept.append(step)
            }
        }
        let keptIDs = Set(kept.map(\.id))
        for step in task.steps where !keptIDs.contains(step.id) {
            context.delete(step)
        }
        task.steps = kept
    }
}
