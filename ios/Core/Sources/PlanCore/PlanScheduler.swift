import Foundation
import PlannerCore

/// A block that found no free slot on its day, with the next day where it would fit.
public struct UnplacedOccurrence: Equatable, Sendable {
    public let occurrence: PlannedOccurrence
    public let suggestedDay: CalendarDay?
}

public struct PlacementResult: Equatable, Sendable {
    /// Every occurrence that has a place: blocks with their start time, plain tasks unchanged.
    public let placed: [PlannedOccurrence]
    public let unplaced: [UnplacedOccurrence]
}

/// Gives a start time to each block of a program, never overlapping a block that already exists
/// (nor another block of the program). Deterministic: same input, same slots.
/// Times are wall-clock minutes, so a block planned at 18:00 stays at 18:00 across a clock change.
public enum PlanScheduler {
    /// Looked at when a block does not fit: the next days, to propose another date.
    public static let suggestionDays = 7
    static let step = 15

    public static func place(
        _ occurrences: [PlannedOccurrence],
        existing: [CalendarDay: [PlannerBlock]],
        dayBounds: ClockWindow = ClockWindow(start: TimelineRange.default.startMinute, end: TimelineRange.default.endMinute)
    ) -> PlacementResult {
        // Same rule as the planner: done blocks and blocks "to replan" do not take room.
        var busy: [CalendarDay: [PlannerBlock]] = existing.mapValues { blocks in
            blocks.filter { !$0.isDone && !$0.needsReplanning }
        }
        var placed: [PlannedOccurrence] = []
        var unplaced: [UnplacedOccurrence] = []

        for original in Program.ordered(occurrences) {
            var occurrence = original
            guard let window = original.window else {
                occurrence.startMinute = nil
                placed.append(occurrence)
                continue
            }
            let minutes = original.durationMinutes
            if let start = freeStart(on: original.day, minutes: minutes, windows: [window, dayBounds], busy: busy) {
                occurrence.startMinute = start
                busy[original.day, default: []].append(
                    PlannerBlock(title: "", startMinute: start, durationMinutes: minutes))
                placed.append(occurrence)
            } else {
                occurrence.startMinute = nil
                let suggestion = (1...suggestionDays)
                    .map { original.day.adding(days: $0) }
                    .first { freeStart(on: $0, minutes: minutes, windows: [window, dayBounds], busy: busy) != nil }
                unplaced.append(UnplacedOccurrence(occurrence: occurrence, suggestedDay: suggestion))
            }
        }
        return PlacementResult(placed: Program.ordered(placed), unplaced: unplaced)
    }

    /// First start (on the quarter-hour grid) that fits in one of the windows, tried in order.
    static func freeStart(
        on day: CalendarDay, minutes: Int, windows: [ClockWindow], busy: [CalendarDay: [PlannerBlock]]
    ) -> Int? {
        let blocks = busy[day] ?? []
        for window in windows {
            var candidate = PlannerLogic.roundedUpToQuarter(window.start)
            while candidate + minutes <= Swift.min(window.end, PlannerLogic.minutesPerDay) {
                let probe = PlannerBlock(title: "", startMinute: candidate, durationMinutes: minutes)
                if !blocks.contains(where: { $0.overlaps(probe) }) { return candidate }
                candidate += step
            }
        }
        return nil
    }
}
