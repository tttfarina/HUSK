import Foundation
import TaskCore

/// Pure rules for the priority square (Eisenhower matrix). No UI, no storage.
/// Done tasks are ignored everywhere: the square only shows what is still to do.
public enum Prioritizer {
    /// "Everything is urgent" is only flagged from this many classified tasks.
    public static let urgentOverloadThreshold = 4
    /// Gentle cap of "now" tasks suggested for one day.
    public static let todaySuggestionLimit = 3

    /// Tasks still to do, optionally of one domain (nil = all domains).
    public static func open(_ tasks: [TaskItem], domain: TaskDomain? = nil) -> [TaskItem] {
        tasks.filter { $0.state != .done && (domain == nil || $0.domain == domain) }
    }

    /// Display order: box (now, plan, quick, later, not sorted), then manual position,
    /// then order of creation. The last tie-breakers only make the result stable.
    public static func areInOrder(_ a: TaskItem, _ b: TaskItem) -> Bool {
        let (qa, qb) = (a.quadrant.rank, b.quadrant.rank)
        if qa != qb { return qa < qb }
        let (oa, ob) = (a.manualOrder ?? Int.max, b.manualOrder ?? Int.max)
        if oa != ob { return oa < ob }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        if a.title != b.title { return a.title < b.title }
        return a.id.uuidString < b.id.uuidString
    }

    /// Open tasks in display order.
    public static func ordered(_ tasks: [TaskItem], domain: TaskDomain? = nil) -> [TaskItem] {
        open(tasks, domain: domain).sorted(by: areInOrder)
    }

    /// Open tasks of one box, in display order.
    public static func tasks(in quadrant: PriorityQuadrant, from tasks: [TaskItem], domain: TaskDomain? = nil) -> [TaskItem] {
        ordered(tasks, domain: domain).filter { $0.quadrant == quadrant }
    }

    /// The "To sort" list: open tasks without a box, oldest first.
    public static func toClassify(_ tasks: [TaskItem], domain: TaskDomain? = nil) -> [TaskItem] {
        self.tasks(in: .unclassified, from: tasks, domain: domain)
    }

    /// Number of open tasks per box (always has the 5 keys).
    public static func counts(_ tasks: [TaskItem], domain: TaskDomain? = nil) -> [PriorityQuadrant: Int] {
        var result: [PriorityQuadrant: Int] = [:]
        for quadrant in PriorityQuadrant.allCases { result[quadrant] = 0 }
        for task in open(tasks, domain: domain) { result[task.quadrant, default: 0] += 1 }
        return result
    }

    /// True when enough tasks are classified and every one of them is "now".
    /// Only drives a soft hint: nothing is ever blocked.
    public static func hasTooManyUrgent(_ tasks: [TaskItem], domain: TaskDomain? = nil) -> Bool {
        let classified = open(tasks, domain: domain).filter { $0.quadrant.isClassified }
        return classified.count >= urgentOverloadThreshold && classified.allSatisfy { $0.quadrant == .now }
    }

    /// Up to 3 "now" tasks to keep for today, counting those already planned today.
    /// Tasks already planned today are not suggested again.
    public static func suggestionForToday(
        _ tasks: [TaskItem], domain: TaskDomain? = nil, now: Date, calendar: Calendar
    ) -> [TaskItem] {
        let nowTasks = self.tasks(in: .now, from: tasks, domain: domain)
        let plannedToday = nowTasks.filter { task in
            guard let date = task.plannedDate else { return false }
            return calendar.isDate(date, inSameDayAs: now)
        }
        let slots = max(0, todaySuggestionLimit - plannedToday.count)
        let candidates = nowTasks.filter { $0.plannedDate == nil || !calendar.isDate($0.plannedDate!, inSameDayAs: now) }
        return Array(candidates.prefix(slots))
    }
}
