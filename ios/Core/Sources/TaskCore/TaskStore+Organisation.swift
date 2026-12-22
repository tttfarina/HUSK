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

    /// Moves a task to another box. The manual position is dropped: the task goes
    /// to the end of its new box (order of arrival).
    public func setQuadrant(_ task: TaskItem, _ quadrant: PriorityQuadrant) throws {
        if task.quadrant != quadrant {
            task.quadrant = quadrant
            task.manualOrder = nil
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
}
