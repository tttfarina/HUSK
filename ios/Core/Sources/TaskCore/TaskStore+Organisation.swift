import Foundation
import SwiftData

/// Domain, priority square and manual order. Same rule as the rest of the store:
/// validate first, then mutate; a refused input leaves data unchanged.
extension TaskStore {
    /// Creates a task in a domain, with a quadrant (default: not sorted) and an optional room.
    /// Line breaks in `title` are collapsed; a title over the limit throws (never cut).
    @discardableResult
    public func createOrganized(
        title: String,
        domain: TaskDomain,
        quadrant: PriorityQuadrant = .unclassified,
        room: HouseRoom? = nil,
        estimatedMinutes: Int = TaskLimits.defaultMinutes,
        plannedDate: Date? = nil
    ) throws -> TaskItem {
        let validTitle = try TaskValidation.validatedTitle(TaskValidation.collapsingWhitespace(title))
        let minutes = try TaskValidation.validatedMinutes(estimatedMinutes)
        let task = TaskItem(
            title: validTitle,
            estimatedMinutes: minutes,
            plannedDate: plannedDate,
            createdAt: now()
        )
        task.domain = domain
        task.quadrant = quadrant
        task.room = domain == .housework ? room : nil
        context.insert(task)
        try context.save()
        return task
    }

    /// Finds a task by id (nil if it no longer exists).
    public func task(id: UUID) throws -> TaskItem? {
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate<TaskItem> { $0.id == id })
        return try context.fetch(descriptor).first
    }

    /// Moves a task to another box, at the end of it. The target box is renumbered
    /// (0, 1, 2...) in its current display order and the task gets the next number,
    /// so the result does not depend on creation dates. "Not sorted" keeps no manual
    /// position (order of arrival).
    public func setQuadrant(_ task: TaskItem, _ quadrant: PriorityQuadrant) throws {
        if task.quadrant != quadrant {
            if quadrant == .unclassified {
                task.manualOrder = nil
            } else {
                let box = try context.fetch(FetchDescriptor<TaskItem>())
                    .filter { $0.id != task.id && $0.state != .done && $0.quadrant == quadrant }
                    .sorted { a, b in
                        let (oa, ob) = (a.manualOrder ?? Int.max, b.manualOrder ?? Int.max)
                        if oa != ob { return oa < ob }
                        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
                        if a.title != b.title { return a.title < b.title }
                        return a.id.uuidString < b.id.uuidString
                    }
                for (index, other) in box.enumerated() { other.manualOrder = index }
                task.manualOrder = box.count
            }
            task.quadrant = quadrant
        }
        task.modifiedAt = now()
        try context.save()
    }

    /// Changes the domain. The room only makes sense for housework, so it is cleared otherwise.
    public func setDomain(_ task: TaskItem, _ domain: TaskDomain) throws {
        task.domain = domain
        if domain != .housework { task.room = nil }
        task.modifiedAt = now()
        try context.save()
    }

    /// Sets or clears the room. Ignored (no change) when the task is not housework.
    public func setRoom(_ task: TaskItem, _ room: HouseRoom?) throws {
        guard task.domain == .housework else { return }
        task.room = room
        task.modifiedAt = now()
        try context.save()
    }

    /// Stores the order chosen by hand: position = index in `ordered`.
    public func applyManualOrder(_ ordered: [TaskItem]) throws {
        for (index, task) in ordered.enumerated() {
            task.manualOrder = index
        }
        try context.save()
    }

    /// Plans a task for a day (keeps its other fields).
    public func plan(_ task: TaskItem, on date: Date) throws {
        task.plannedDate = date
        task.modifiedAt = now()
        try context.save()
    }

    /// Plans a task on a day and sets or clears its start time (a block of the day planner when both are set).
    /// Validates the start first: a refused input leaves the task unchanged. Clears "to replan". Used by the
    /// assistant to move a task, and to put it back with the previous values.
    public func setSchedule(_ task: TaskItem, plannedDate: Date?, startMinute: Int?, minutes: Int? = nil) throws {
        if let startMinute, !(0..<1440).contains(startMinute) { throw TaskError.invalidStart }
        let validMinutes = try minutes.map { try TaskValidation.validatedMinutes($0) }
        task.plannedDate = plannedDate
        task.startMinuteOfDay = plannedDate == nil ? nil : startMinute
        if let validMinutes { task.estimatedMinutes = validMinutes }
        task.needsReplanningFlag = nil
        task.modifiedAt = now()
        try context.save()
    }

    /// Adds steps at the end of a task and returns the new steps' ids (for an undo). Blank titles are dropped.
    @discardableResult
    public func appendSteps(_ task: TaskItem, titles: [String]) throws -> [UUID] {
        let existing = task.orderedSteps.map { StepDraft(id: $0.id, title: $0.title, isDone: $0.isDone) }
        let added = titles.map { StepDraft(title: $0) }
        let valid = try TaskValidation.validatedSteps(existing + added)
        let before = Set(task.steps.map(\.id))
        try update(
            task, title: task.title, estimatedMinutes: task.estimatedMinutes, plannedDate: task.plannedDate, steps: valid)
        return task.steps.map(\.id).filter { !before.contains($0) }
    }

    /// Removes steps by id (used to undo `appendSteps`). Unknown ids are ignored.
    public func removeSteps(_ task: TaskItem, ids: [UUID]) throws {
        let remove = Set(ids)
        let kept = task.orderedSteps.filter { !remove.contains($0.id) }
            .map { StepDraft(id: $0.id, title: $0.title, isDone: $0.isDone) }
        try update(
            task, title: task.title, estimatedMinutes: task.estimatedMinutes, plannedDate: task.plannedDate, steps: kept)
    }

    /// Sets or clears the planned day (keeps its other fields). Used to put a task back where it was.
    public func setPlannedDate(_ task: TaskItem, _ date: Date?) throws {
        task.plannedDate = date
        task.modifiedAt = now()
        try context.save()
    }

    /// Sets or clears the deadline (keeps its other fields).
    public func setDueDate(_ task: TaskItem, _ date: Date?) throws {
        task.dueDate = date
        task.modifiedAt = now()
        try context.save()
    }

    /// Changes only the estimated duration (used when the person accepts a learned duration).
    /// A refused duration leaves the task unchanged.
    public func setEstimatedMinutes(_ task: TaskItem, _ minutes: Int) throws {
        let valid = try TaskValidation.validatedMinutes(minutes)
        task.estimatedMinutes = valid
        task.modifiedAt = now()
        try context.save()
    }
}
