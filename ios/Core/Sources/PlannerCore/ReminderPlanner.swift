import Foundation

/// What a reminder needs to know about a task.
public struct ReminderTask: Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let day: Date
    public let startMinute: Int?
    public let isDone: Bool

    public init(id: UUID, title: String, day: Date, startMinute: Int?, isDone: Bool) {
        self.id = id
        self.title = title
        self.day = day
        self.startMinute = startMinute
        self.isDone = isDone
    }
}

/// One notification to leave with the phone.
public struct Reminder: Equatable, Sendable {
    public let taskID: UUID
    public let title: String
    /// Year, month, day, hour and minute on the clock of the phone: it follows the person who travels.
    public let moment: DateComponents
    /// 0 = at the start of the task.
    public let minutesBefore: Int
}

/// Chooses the reminders: one per task that has a time and is not done. Nothing is said about what is past.
public enum ReminderPlanner {
    /// iOS keeps 64 waiting notifications for an app. The next ones are written again each time the app opens.
    public static let maxWaiting = 60
    /// Minutes before the start the person can choose.
    public static let leads = [0, 5, 10, 15]

    public static func reminders(
        for tasks: [ReminderTask], minutesBefore lead: Int, now: Date, calendar: Calendar
    ) -> [Reminder] {
        let planned: [(date: Date, task: ReminderTask, lead: Int)] = tasks.compactMap { task in
            guard !task.isDone, let minute = task.startMinute else { return nil }
            let start = PlannerLogic.date(on: task.day, atMinute: minute, calendar: calendar)
            guard start > now else { return nil }
            let early = start.addingTimeInterval(TimeInterval(-max(0, lead) * 60))
            // Too late to say it before: it is said at the start.
            return early > now ? (early, task, max(0, lead)) : (start, task, 0)
        }
        return planned.sorted { ($0.date, $0.task.title) < ($1.date, $1.task.title) }.prefix(maxWaiting).map {
            Reminder(
                taskID: $0.task.id, title: $0.task.title,
                moment: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0.date),
                minutesBefore: $0.lead)
        }
    }
}
