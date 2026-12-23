import Foundation
import TaskCore

/// The parts of a day shown by the "Day" tab, in display order.
public enum DayPeriod: String, CaseIterable, Sendable, Identifiable {
    /// Planned for the day but without a start time.
    case anytime
    /// Starts before 12:00.
    case morning
    /// Starts from 12:00 to 17:59.
    case afternoon
    /// Starts at 18:00 or later.
    case evening

    public var id: String { rawValue }

    public static let afternoonStart = 12 * 60
    public static let eveningStart = 18 * 60

    /// The period of a start time (minutes since midnight). No start time = anytime.
    public init(startMinute: Int?) {
        guard let startMinute else { self = .anytime; return }
        if startMinute < Self.afternoonStart { self = .morning }
        else if startMinute < Self.eveningStart { self = .afternoon }
        else { self = .evening }
    }

    /// The start proposed for something added to this part of the day. `minute` is the present time when the day is
    /// today: nothing is proposed in the past as long as the part is not over. Nil = no start time.
    public func suggestedStart(notBefore minute: Int? = nil) -> Int? {
        let usual: Int
        let end: Int
        switch self {
        case .anytime: return nil
        case .morning: (usual, end) = (9 * 60, Self.afternoonStart)
        case .afternoon: (usual, end) = (14 * 60, Self.eveningStart)
        case .evening: (usual, end) = (19 * 60, PlannerLogic.minutesPerDay - 60)
        }
        guard let minute, minute > usual else { return usual }
        let next = (minute + 14) / 15 * 15
        return next < end ? next : usual
    }
}

/// Pure rules of the "Day" tab (week strip and sections). No UI code.
public enum DaySections {
    /// The tasks planned on `day`, grouped by period. Every period is present (possibly empty).
    /// Inside a period: by start time, then creation date, then title.
    public static func sections(
        for tasks: [TaskItem], on day: Date, calendar: Calendar = .current
    ) -> [DayPeriod: [TaskItem]] {
        var result: [DayPeriod: [TaskItem]] = [:]
        for period in DayPeriod.allCases { result[period] = [] }
        for task in tasks {
            guard let planned = task.plannedDate, calendar.isDate(planned, inSameDayAs: day) else { continue }
            result[DayPeriod(startMinute: task.startMinuteOfDay), default: []].append(task)
        }
        for period in DayPeriod.allCases {
            result[period] = result[period]?.sorted(by: areInOrder)
        }
        return result
    }

    static func areInOrder(_ a: TaskItem, _ b: TaskItem) -> Bool {
        let (sa, sb) = (a.startMinuteOfDay ?? Int.max, b.startMinuteOfDay ?? Int.max)
        if sa != sb { return sa < sb }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        if a.title != b.title { return a.title < b.title }
        return a.id.uuidString < b.id.uuidString
    }

    /// The seven days of the week that contains `date`, starting at the calendar's first weekday, as start-of-day dates.
    public static func week(containing date: Date, calendar: Calendar = .current) -> [Date] {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: -offset, to: day) else { return [day] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
}
