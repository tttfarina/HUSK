import Foundation
import TaskCore

/// What the "Now / Next" banner shows.
public struct NowSnapshot: Equatable, Sendable {
    public let current: PlannerBlock?
    public let next: PlannerBlock?
    /// Minutes left in the current block (at least 1 while it runs).
    public let minutesRemaining: Int?
    /// Minutes before the next block starts.
    public let minutesUntilNext: Int?

    public static let empty = NowSnapshot(current: nil, next: nil, minutesRemaining: nil, minutesUntilNext: nil)
}

/// Pure planner rules. No clock is read here: dates and minutes are always passed in.
/// Minutes are wall-clock minutes since local midnight, which is what keeps a block at 08:00 on 08:00
/// when the clocks change.
public enum PlannerLogic {
    public static let minutesPerDay = 1440
    /// Drag and typed values snap to this step.
    public static let snapStep = 5
    /// Smallest duration offered by the planner.
    public static let minDuration = 5
    /// Default duration of a new block.
    public static let defaultDuration = 30

    // MARK: Order

    /// Chronological order (start, end, title, id) so that VoiceOver and the layout are stable.
    public static func sorted(_ blocks: [PlannerBlock]) -> [PlannerBlock] {
        blocks.sorted { a, b in
            if a.startMinute != b.startMinute { return a.startMinute < b.startMinute }
            if a.endMinute != b.endMinute { return a.endMinute < b.endMinute }
            if a.title != b.title { return a.title < b.title }
            return a.id.uuidString < b.id.uuidString
        }
    }

    // MARK: Status, now and next

    /// `minute` is nil when the day shown is not today: nothing is "current" then.
    public static func status(of block: PlannerBlock, atMinute minute: Int?) -> BlockStatus {
        if block.isDone { return .done }
        if block.needsReplanning { return .toReplan }
        if let minute, block.startMinute <= minute, minute < block.endMinute { return .current }
        return .upcoming
    }

    /// Current and next block at a minute of today. Done and "to replan" blocks are ignored.
    /// Stateless on purpose: if the clock goes back, the answer simply follows it.
    public static func snapshot(of blocks: [PlannerBlock], atMinute minute: Int) -> NowSnapshot {
        let active = sorted(blocks.filter { !$0.isDone && !$0.needsReplanning })
        let current = active.first { $0.startMinute <= minute && minute < $0.endMinute }
        let next = active.first { $0.startMinute > minute }
        return NowSnapshot(
            current: current,
            next: next,
            minutesRemaining: current.map { $0.endMinute - minute },
            minutesUntilNext: next.map { $0.startMinute - minute }
        )
    }

    /// The part of a block that crosses midnight, as a block starting at 00:00 on the next day.
    /// v1 does not create such blocks, but older or imported data might hold one.
    public static func continuation(of block: PlannerBlock) -> PlannerBlock? {
        guard block.spillMinutes > 0 else { return nil }
        var copy = block
        copy.startMinute = 0
        copy.durationMinutes = block.spillMinutes
        return copy
    }

    /// Share of the visible day already gone, from 0 to 1. For the discreet progress bar.
    public static func dayProgress(atMinute minute: Int, in range: TimelineRange) -> Double {
        let value = Double(minute - range.startMinute) / Double(range.durationMinutes)
        return min(max(value, 0), 1)
    }

    // MARK: Snapping and moving

    /// Nearest multiple of `step` (halves round up).
    public static func snapped(_ minute: Int, step: Int = snapStep) -> Int {
        guard step > 0 else { return minute }
        let (quotient, remainder) = minute.quotientAndRemainder(dividingBy: step)
        var base = quotient * step
        if remainder < 0 { base -= step }            // floor for negatives
        let rest = minute - base
        return rest * 2 >= step ? base + step : base
    }

    /// Latest start that keeps the block inside the range, on the snap grid when possible.
    public static func latestStart(duration: Int, in range: TimelineRange) -> Int {
        let upper = range.endMinute - duration
        guard upper > range.startMinute else { return range.startMinute }
        let onGrid = upper / snapStep * snapStep
        return max(onGrid, range.startMinute)
    }

    public static func clampedStart(_ start: Int, duration: Int, in range: TimelineRange) -> Int {
        min(max(start, range.startMinute), latestStart(duration: duration, in: range))
    }

    /// New start after dragging by `delta` minutes: snapped to 5 minutes and kept inside the range.
    public static func movedStart(from start: Int, byMinutes delta: Int, duration: Int, in range: TimelineRange) -> Int {
        clampedStart(snapped(start + delta), duration: duration, in: range)
    }

    /// Longest duration for a block starting at `start`, so it stays before the end of the range.
    public static func maxDuration(startingAt start: Int, in range: TimelineRange) -> Int {
        let room = max(range.endMinute - start, minDuration)
        return min(room, TaskLimits.maxMinutes)
    }

    // MARK: New blocks

    /// Next free quarter of an hour. From `nowMinute` (rounded up) when planning today, else from the start of the range.
    /// If nothing is free, falls back to the first candidate kept inside the range: overlap is allowed, never blocked.
    public static func defaultStart(
        existing: [PlannerBlock],
        nowMinute: Int?,
        duration: Int,
        in range: TimelineRange
    ) -> Int {
        let first = max(nowMinute.map(roundedUpToQuarter) ?? range.startMinute, range.startMinute)
        let busy = existing.filter { !$0.isDone && !$0.needsReplanning }
        var candidate = first
        while candidate + duration <= range.endMinute {
            let end = candidate + duration
            if !busy.contains(where: { $0.startMinute < end && candidate < $0.endMinute }) {
                return candidate
            }
            candidate += 15
        }
        return clampedStart(first, duration: duration, in: range)
    }

    public static func roundedUpToQuarter(_ minute: Int) -> Int { (minute + 14) / 15 * 15 }

    // MARK: Dates (injected calendar)

    /// Minutes since local midnight for a date.
    public static func minuteOfDay(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    public static func startOfDay(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }

    /// Start of the next calendar day (23 or 25 hours later on a clock-change day).
    public static func nextDay(after date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }

    public static func previousDay(before date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: -1, to: start) ?? start.addingTimeInterval(-86_400)
    }

    /// Date of a wall-clock minute on a day. A time skipped by a clock change (e.g. 02:30 in spring) becomes the next valid time.
    public static func date(on day: Date, atMinute minute: Int, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: day)
        if minute >= minutesPerDay { return nextDay(after: start, calendar: calendar) }
        let clamped = max(minute, 0)
        return calendar.date(bySettingHour: clamped / 60, minute: clamped % 60, second: 0, of: start)
            ?? start.addingTimeInterval(TimeInterval(clamped * 60))
    }

    // MARK: Replanning

    /// "Tomorrow" for "Les remettre à demain": the day after the day containing `now`.
    public static func replanTargetDay(now: Date, calendar: Calendar) -> Date {
        nextDay(after: now, calendar: calendar)
    }
}
