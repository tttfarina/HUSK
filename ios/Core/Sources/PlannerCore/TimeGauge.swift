import Foundation
import TaskCore

/// What the time gauge shows: the task of the moment and what is left of it, or the free time until the next one.
public enum GaugeState: Equatable {
    /// `left` in seconds, `share` from 1 (just started) to 0 (over).
    case task(UUID, left: TimeInterval, share: Double)
    /// `left` is nil when nothing else is planned today.
    case free(left: TimeInterval?, share: Double)
}

/// One instant and one day's tasks for the clock, the caption and VoiceOver.
public struct GaugeReading: Equatable {
    public let state: GaugeState
    public let currentTitle: String?
    public let nextTitle: String?
}

/// The clock of the gauge. A pause delays the end of the task; when it stops, the lost time is given back in whole
/// minutes (see `resume`) so that the calendar stays true.
public struct TimeGauge: Equatable {
    public private(set) var taskID: UUID?
    public private(set) var pausedAt: Date?
    /// Seconds already lost to pauses and not yet given back to the task.
    public private(set) var delay: TimeInterval = 0

    public init() {}

    public var isPaused: Bool { pausedAt != nil }

    public mutating func reading(tasks: [TaskItem], at date: Date, calendar: Calendar = .current) -> GaugeReading {
        let state = state(tasks: tasks, at: date, calendar: calendar)
        let current: String?
        if case .task(let id, _, _) = state {
            current = tasks.first { $0.id == id }?.title
        } else {
            current = nil
        }
        return GaugeReading(
            state: state, currentTitle: current, nextTitle: Self.next(tasks: tasks, at: date, calendar: calendar)?.title)
    }

    /// The most recent task that has started and is not over.
    public mutating func state(tasks: [TaskItem], at date: Date, calendar: Calendar = .current) -> GaugeState {
        let second = Self.secondOfDay(date, calendar: calendar)
        let timed = tasks.filter { $0.state != .done && $0.startMinuteOfDay != nil }
        func start(_ task: TaskItem) -> TimeInterval { TimeInterval(task.startMinuteOfDay ?? 0) * 60 }
        func lost(_ task: TaskItem) -> TimeInterval {
            task.id == taskID ? delay + (pausedAt.map { date.timeIntervalSince($0) } ?? 0) : 0
        }
        func end(_ task: TaskItem) -> TimeInterval { start(task) + TimeInterval(task.estimatedMinutes) * 60 + lost(task) }
        if let current = timed.filter({ start($0) <= second && second < end($0) }).max(by: { start($0) < start($1) }) {
            if current.id != taskID {
                taskID = current.id
                pausedAt = nil
                delay = 0
            }
            let left = end(current) - second
            return .task(current.id, left: left, share: min(1, left / (TimeInterval(current.estimatedMinutes) * 60)))
        }
        taskID = nil
        pausedAt = nil
        delay = 0
        guard let next = Self.next(tasks: tasks, at: date, calendar: calendar) else { return .free(left: nil, share: 1) }
        let left = start(next) - second
        return .free(left: left, share: min(1, left / 3600))
    }

    /// The first task that is still to start today.
    public static func next(tasks: [TaskItem], at date: Date, calendar: Calendar = .current) -> TaskItem? {
        let second = secondOfDay(date, calendar: calendar)
        func start(_ task: TaskItem) -> TimeInterval { TimeInterval(task.startMinuteOfDay ?? 0) * 60 }
        return tasks
            .filter { $0.state != .done && $0.startMinuteOfDay != nil && start($0) > second }
            .min { start($0) < start($1) }
    }

    /// The time shown by the clock, like the start of the tasks: a day with a clock change has 23 or 25 hours.
    private static func secondOfDay(_ date: Date, calendar: Calendar) -> TimeInterval {
        let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let whole = (parts.hour ?? 0) * 3600 + (parts.minute ?? 0) * 60 + (parts.second ?? 0)
        return TimeInterval(whole) + TimeInterval(parts.nanosecond ?? 0) / 1_000_000_000
    }

    public mutating func pause(at date: Date) {
        if taskID != nil, pausedAt == nil { pausedAt = date }
    }

    /// Ends the pause. Returns the whole minutes to add to the task; the seconds left over stay in the gauge.
    public mutating func resume(at date: Date) -> Int {
        guard let pausedAt else { return 0 }
        delay += max(0, date.timeIntervalSince(pausedAt))
        self.pausedAt = nil
        let minutes = Int(delay / 60)
        delay -= TimeInterval(minutes * 60)
        return minutes
    }

    /// "38:05", or "1:02:09" from one hour.
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds).rounded(.up))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
