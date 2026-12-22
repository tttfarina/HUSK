import Foundation
import SwiftData

/// What PlanCore asks the task store to create: one block (with a start time) or one plain task (without).
public struct PlanTaskDraft: Equatable, Sendable {
    public var occurrenceKey: String
    public var title: String
    public var minutes: Int
    /// Start of the day, in the caller's calendar (same convention as planner blocks).
    public var plannedDate: Date
    /// Wall-clock minute since midnight. Nil = a task of that day, not placed on the timeline.
    public var startMinute: Int?
    public var iconRaw: String?
    public var colorRaw: String?

    public init(
        occurrenceKey: String, title: String, minutes: Int, plannedDate: Date,
        startMinute: Int?, iconRaw: String?, colorRaw: String?
    ) {
        self.occurrenceKey = occurrenceKey
        self.title = title
        self.minutes = minutes
        self.plannedDate = plannedDate
        self.startMinute = startMinute
        self.iconRaw = iconRaw
        self.colorRaw = colorRaw
    }
}

/// Tasks created by a plan. Same rule as the rest of the store: validate everything first,
/// then insert, then save once; a refused input leaves data unchanged.
extension TaskStore {
    /// Creates all the tasks of a plan in one save.
    @discardableResult
    public func createPlanTasks(planID: UUID, drafts: [PlanTaskDraft]) throws -> [TaskItem] {
        var checked: [(draft: PlanTaskDraft, title: String, minutes: Int)] = []
        for draft in drafts {
            let title = try TaskValidation.validatedTitle(draft.title)
            let minutes = try TaskValidation.validatedMinutes(draft.minutes)
            if let start = draft.startMinute, !(0..<1440).contains(start) { throw TaskError.invalidStart }
            checked.append((draft, title, minutes))
        }
        let date = now()
        var created: [TaskItem] = []
        for item in checked {
            let task = TaskItem(
                title: item.title, estimatedMinutes: item.minutes,
                plannedDate: item.draft.plannedDate, createdAt: date)
            task.startMinuteOfDay = item.draft.startMinute
            task.blockIconRaw = item.draft.startMinute == nil ? nil : item.draft.iconRaw
            task.blockColorRaw = item.draft.startMinute == nil ? nil : item.draft.colorRaw
            task.planID = planID
            task.planOccurrenceKey = item.draft.occurrenceKey
            context.insert(task)
            created.append(task)
        }
        do {
            try context.save()
        } catch {
            for task in created { context.delete(task) }
            throw error
        }
        return created
    }

    /// Every task created by a plan, done or not, oldest planned date first.
    public func planTasks(planID: UUID) throws -> [TaskItem] {
        try context.fetch(FetchDescriptor<TaskItem>())
            .filter { $0.planID == planID }
            .sorted { ($0.plannedDate ?? .distantPast, $0.title) < ($1.plannedDate ?? .distantPast, $1.title) }
    }

    /// Removes the tasks of a plan that are still to do and planned from `startOfDay` on.
    /// Tasks already done, in progress or planned earlier stay (the history is kept). Returns the occurrence keys of the removed tasks.
    @discardableResult
    public func deleteFuturePlanTasks(planID: UUID, from startOfDay: Date) throws -> [String] {
        let all = try planTasks(planID: planID)
        let removable = all.filter { task in
            guard task.state == .todo, let planned = task.plannedDate else { return false }
            return planned >= startOfDay
        }
        let keys = removable.compactMap(\.planOccurrenceKey)
        for task in removable { context.delete(task) }
        try context.save()
        return keys
    }
}
