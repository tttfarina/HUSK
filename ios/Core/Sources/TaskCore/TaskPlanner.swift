import Foundation

/// What the "Today" screen shows.
public struct TodayPlan {
    /// Planned today, or planned earlier and not finished (carried over without any "late" label).
    public let today: [TaskItem]
    /// Not planned for any day.
    public let unscheduled: [TaskItem]
}

public enum TaskPlanner {
    /// Builds the Today plan. `now` and `calendar` are injected (no real clock).
    /// Order: in progress, to do, done; then planned date, then creation date, then title.
    /// Done tasks planned on an earlier day are not shown; tasks planned in the future are not shown.
    public static func plan(for tasks: [TaskItem], now: Date, calendar: Calendar) -> TodayPlan {
        let startOfToday = calendar.startOfDay(for: now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return TodayPlan(today: [], unscheduled: [])
        }
        var today: [TaskItem] = []
        var unscheduled: [TaskItem] = []
        for task in tasks {
            guard let planned = task.plannedDate else {
                if task.state != .done { unscheduled.append(task) }
                continue
            }
            if planned >= startOfTomorrow { continue }
            // A repeated task is not carried over: its next day is already there.
            if planned < startOfToday && (task.state == .done || task.seriesID != nil) { continue }
            today.append(task)
        }
        return TodayPlan(today: today.sorted(by: areInDisplayOrder), unscheduled: unscheduled.sorted(by: areInDisplayOrder))
    }

    static func rank(_ state: TaskState) -> Int {
        switch state {
        case .inProgress: return 0
        case .todo: return 1
        case .done: return 2
        }
    }

    static func areInDisplayOrder(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if rank(a.state) != rank(b.state) { return rank(a.state) < rank(b.state) }
        let da = a.plannedDate ?? .distantFuture
        let db = b.plannedDate ?? .distantFuture
        if da != db { return da < db }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.title < b.title
    }
}
