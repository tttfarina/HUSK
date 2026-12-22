import Foundation

/// The hours shown on the timeline, always whole hours inside one day.
public struct TimelineRange: Equatable, Sendable {
    public let startMinute: Int
    public let endMinute: Int

    /// Default when the profile gives nothing usable: 07:00 to 22:00.
    public static let `default` = TimelineRange(startMinute: 7 * 60, endMinute: 22 * 60)
    /// Shortest range accepted.
    public static let minimumSpan = 60

    /// Rounds the start down and the end up to a whole hour, then keeps at least one hour inside 00:00 to 24:00.
    public init(startMinute: Int, endMinute: Int) {
        let day = PlannerLogic.minutesPerDay
        let start = max(0, min(startMinute, day - Self.minimumSpan)) / 60 * 60
        let rawEnd = max(endMinute, start + Self.minimumSpan)
        let end = min(day, (rawEnd + 59) / 60 * 60)
        self.startMinute = start
        self.endMinute = end
    }

    public var durationMinutes: Int { endMinute - startMinute }

    /// Start minute of each hour row.
    public var hourStarts: [Int] { Array(stride(from: startMinute, to: endMinute, by: 60)) }

    public func contains(_ minute: Int) -> Bool { minute >= startMinute && minute < endMinute }

    /// Range built from the profile wake and sleep times (minutes since midnight), if usable.
    /// - A missing value uses the default one.
    /// - A bedtime at or before the wake time (after midnight) ends the timeline at midnight: v1 has no blocks past midnight.
    /// - A span shorter than two hours is not credible: back to the default.
    public static func fromProfile(wakeMinute: Int?, sleepMinute: Int?) -> TimelineRange {
        let day = PlannerLogic.minutesPerDay
        let start = wakeMinute ?? Self.default.startMinute
        var end = sleepMinute ?? Self.default.endMinute
        guard (0..<day).contains(start) else { return .default }
        if end <= start { end = day }
        guard end <= day, end - start >= 120 else { return .default }
        return TimelineRange(startMinute: start, endMinute: end)
    }

    /// The range widened so that every block is visible.
    public func covering(_ blocks: [PlannerBlock]) -> TimelineRange {
        var start = startMinute
        var end = endMinute
        for block in blocks {
            start = min(start, block.startMinute)
            end = max(end, block.visibleEndMinute)
        }
        return TimelineRange(startMinute: start, endMinute: end)
    }
}

/// Converts minutes to points and back. Pure maths, no UI types.
public struct TimelineGeometry: Equatable, Sendable {
    public let range: TimelineRange
    public let pointsPerMinute: Double
    /// Smallest drawn height of a block (touch target).
    public let minBlockHeight: Double

    public init(range: TimelineRange, pointsPerMinute: Double, minBlockHeight: Double = 44) {
        self.range = range
        self.pointsPerMinute = max(pointsPerMinute, 0.01)
        self.minBlockHeight = max(minBlockHeight, 0)
    }

    public var totalHeight: Double { Double(range.durationMinutes) * pointsPerMinute }

    /// Vertical position of a minute, clamped to the range.
    public func y(forMinute minute: Int) -> Double {
        let clamped = min(max(minute, range.startMinute), range.endMinute)
        return Double(clamped - range.startMinute) * pointsPerMinute
    }

    /// Height strictly proportional to the duration.
    public func proportionalHeight(forMinutes minutes: Int) -> Double {
        Double(max(minutes, 0)) * pointsPerMinute
    }

    /// Height to draw: proportional, but never below the touch target.
    public func displayHeight(forMinutes minutes: Int) -> Double {
        max(proportionalHeight(forMinutes: minutes), minBlockHeight)
    }

    /// Minute under a vertical position, rounded to the nearest minute and clamped to the range.
    public func minute(forY y: Double) -> Int {
        let raw = range.startMinute + Int((y / pointsPerMinute).rounded())
        return min(max(raw, range.startMinute), range.endMinute)
    }

    /// Minutes matching a vertical distance (a drag translation). Rounded to the nearest minute.
    public func minutes(forPoints points: Double) -> Int {
        Int((points / pointsPerMinute).rounded())
    }

    /// Position of the "now" marker, or nil when `minute` is outside the visible range.
    public func markerY(atMinute minute: Int) -> Double? {
        range.contains(minute) || minute == range.endMinute ? y(forMinute: minute) : nil
    }
}
