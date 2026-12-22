import Foundation

/// Visual timer logic. Pure value type: time comes from dates passed in, never from a clock.
/// Remaining time is derived from (accumulated elapsed + time since last start), so it stays
/// correct if the app is suspended.
public struct TaskTimer: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case idle, running, paused, finished
    }

    /// Longest allowed total duration, in seconds (600 min, plus room for extensions).
    public static let maxDuration: TimeInterval = 24 * 3600

    public private(set) var duration: TimeInterval
    private var elapsedBeforeRun: TimeInterval = 0
    private var runningSince: Date?
    private var hasStarted = false

    public init(minutes: Int) {
        self.duration = TimeInterval(min(max(minutes, TaskLimits.minMinutes), TaskLimits.maxMinutes) * 60)
    }

    /// Seconds elapsed at `date`, clamped to 0...duration. A clock that goes backwards
    /// never produces negative elapsed time.
    public func elapsed(at date: Date) -> TimeInterval {
        var total = elapsedBeforeRun
        if let start = runningSince {
            total += max(0, date.timeIntervalSince(start))
        }
        return min(max(total, 0), duration)
    }

    public func remaining(at date: Date) -> TimeInterval {
        duration - elapsed(at: date)
    }

    /// Fraction of time left, 1 (full disc) down to 0 (empty).
    public func remainingFraction(at date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return remaining(at: date) / duration
    }

    public func phase(at date: Date) -> Phase {
        if !hasStarted { return .idle }
        if remaining(at: date) <= 0 { return .finished }
        return runningSince == nil ? .paused : .running
    }

    /// Whole minutes left, rounded up (59 s left -> 1). Used for spoken values.
    public func remainingWholeMinutes(at date: Date) -> Int {
        Int((remaining(at: date) / 60).rounded(.up))
    }

    /// Starts from the beginning, or resumes when paused. Ignored when already running or finished.
    public mutating func start(at date: Date) {
        guard runningSince == nil, remaining(at: date) > 0 else { return }
        runningSince = date
        hasStarted = true
    }

    /// Alias for readability in callers.
    public mutating func resume(at date: Date) { start(at: date) }

    /// Freezes the elapsed time. Ignored unless running.
    public mutating func pause(at date: Date) {
        guard let start = runningSince else { return }
        elapsedBeforeRun = min(elapsedBeforeRun + max(0, date.timeIntervalSince(start)), duration)
        runningSince = nil
    }

    /// Back to the full duration, not started.
    public mutating func reset() {
        elapsedBeforeRun = 0
        runningSince = nil
        hasStarted = false
    }

    /// Adds time (e.g. 5 minutes after the end). Capped at `maxDuration`. Non-positive values ignored.
    /// If the timer had finished while running, it keeps running from now.
    public mutating func extend(byMinutes minutes: Int, at date: Date) {
        guard minutes > 0 else { return }
        let wasRunning = runningSince != nil
        if wasRunning { pause(at: date) }
        duration = min(duration + TimeInterval(minutes * 60), Self.maxDuration)
        if wasRunning { start(at: date) }
    }
}

public enum TimerFormat {
    /// "m:ss", or "h:mm:ss" from one hour. Seconds are rounded up so "0:00" only appears at the very end.
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return "\(h):" + twoDigits(m) + ":" + twoDigits(s) }
        return "\(m):" + twoDigits(s)
    }

    private static func twoDigits(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
}
