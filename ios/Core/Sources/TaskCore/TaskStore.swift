import Foundation
import SwiftData

/// Reads and writes tasks on the device (no network).
/// Every method validates first, then mutates: a refused input leaves data unchanged.
@MainActor
public final class TaskStore {
    // Internal (not private) so extensions in other files of this module can reuse them.
    let context: ModelContext
    let now: () -> Date
    /// Called after a task of the store went from "not done" to "done" (any path: list, timer, assistant).
    /// Used by the progress counter. Never called for a task that is not saved.
    public var onTaskCompleted: ((TaskItem) -> Void)?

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
        let wasDone = task.state == .done
        task.state = state
        if state == .done { task.needsReplanningFlag = nil }
        task.modifiedAt = now()
        try context.save()
        if state == .done, !wasDone, task.modelContext != nil { onTaskCompleted?(task) }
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

    // MARK: Day planner blocks

    /// Creates a task that is directly a block of the day planner.
    @discardableResult
    public func createBlock(
        title: String,
        plannedDate: Date,
        startMinute: Int,
        minutes: Int,
        iconRaw: String?,
        colorRaw: String?
    ) throws -> TaskItem {
        let validTitle = try TaskValidation.validatedTitle(title)
        let validMinutes = try TaskValidation.validatedMinutes(minutes)
        let validStart = try Self.validatedStart(startMinute)
        let task = TaskItem(
            title: validTitle,
            estimatedMinutes: validMinutes,
            plannedDate: plannedDate,
            createdAt: now()
        )
        task.startMinuteOfDay = validStart
        task.blockIconRaw = iconRaw
        task.blockColorRaw = colorRaw
        context.insert(task)
        try context.save()
        return task
    }

    /// Changes the title, time, duration and look of a block. Steps are left alone.
    /// Clears "to replan": editing the time is a way of replanning.
    public func updateBlock(
        _ task: TaskItem,
        title: String,
        plannedDate: Date,
        startMinute: Int,
        minutes: Int,
        iconRaw: String?,
        colorRaw: String?
    ) throws {
        let validTitle = try TaskValidation.validatedTitle(title)
        let validMinutes = try TaskValidation.validatedMinutes(minutes)
        let validStart = try Self.validatedStart(startMinute)
        task.title = validTitle
        task.estimatedMinutes = validMinutes
        task.plannedDate = plannedDate
        task.startMinuteOfDay = validStart
        task.blockIconRaw = iconRaw
        task.blockColorRaw = colorRaw
        task.needsReplanningFlag = nil
        task.modifiedAt = now()
        try context.save()
    }

    /// Moves several blocks to other days in one save, keeping their start time.
    /// Everything is checked first: a refused input leaves all blocks unchanged.
    public func moveBlocks(_ moves: [(task: TaskItem, plannedDate: Date)]) throws {
        for move in moves {
            guard let start = move.task.startMinuteOfDay else { throw TaskError.invalidStart }
            _ = try Self.validatedStart(start)
        }
        let date = now()
        for move in moves {
            move.task.plannedDate = move.plannedDate
            move.task.needsReplanningFlag = nil
            move.task.modifiedAt = date
        }
        try context.save()
    }

    /// "Not today" (true) or back in the day (false).
    public func setNeedsReplanning(_ task: TaskItem, _ value: Bool) throws {
        task.needsReplanningFlag = value ? true : nil
        task.modifiedAt = now()
        try context.save()
    }

    private static func validatedStart(_ minute: Int) throws -> Int {
        guard (0..<1440).contains(minute) else { throw TaskError.invalidStart }
        return minute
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
