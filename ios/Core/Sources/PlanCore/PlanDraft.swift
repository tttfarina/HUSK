import Foundation
import PlannerCore

/// What the person changed by hand in the preview. Applied on top of the generated program,
/// so "lighter" or "more sessions" can regenerate without losing these choices.
public struct ProgramEdits: Codable, Equatable, Sendable {
    public var removed: Set<String>
    public var moved: [String: CalendarDay]

    public init(removed: Set<String> = [], moved: [String: CalendarDay] = [:]) {
        self.removed = removed
        self.moved = moved
    }
}

public struct WeekPreview: Identifiable, Equatable, Sendable {
    public let index: Int
    public let startDay: CalendarDay
    public let endDay: CalendarDay
    /// Placed items of this week, in chronological order.
    public let occurrences: [PlannedOccurrence]
    public let isLighter: Bool

    public var id: Int { index }
    public var sessionCount: Int { occurrences.filter { $0.kind == .session }.count }
    public var sessionMinutes: Int { occurrences.filter { $0.kind == .session }.reduce(0) { $0 + $1.durationMinutes } }
}

public struct PlanPreview: Equatable, Sendable {
    /// The program as it would be created: edits applied, blocks placed. Items without room are in `unplaced`.
    public let program: Program
    public let weeks: [WeekPreview]
    public let unplaced: [UnplacedOccurrence]
    /// True when a safety rule had to shorten or drop something.
    public let guardrailsAdjusted: Bool

    public var isEmpty: Bool { program.occurrences.isEmpty }
}

public enum MoveCheck: Equatable, Sendable {
    case allowed
    case unknownOccurrence
    case beforeStart
    /// Would leave a week without a rest day, or with too many sessions or minutes.
    case breaksWeeklyLimit
}

/// The program being built in the preview: generation input plus manual edits.
public struct PlanDraft: Sendable {
    public var input: ProgramInput
    public var edits: ProgramEdits

    public init(input: ProgramInput, edits: ProgramEdits = ProgramEdits()) {
        self.input = input
        self.edits = edits
    }

    /// The generated program with the edits applied and the safety rules enforced, before placement.
    public func editedProgram() -> Program {
        var program = ProgramGenerator.generate(input)
        program.occurrences = program.occurrences
            .filter { !edits.removed.contains($0.key) }
            .map { occurrence in
                var copy = occurrence
                if let day = edits.moved[occurrence.key] { copy.day = day }
                return copy
            }
        return Guardrails.enforce(program).program
    }

    public func preview(
        existing: [CalendarDay: [PlannerBlock]],
        dayBounds: ClockWindow = ClockWindow(start: TimelineRange.default.startMinute, end: TimelineRange.default.endMinute)
    ) -> PlanPreview {
        let edited = editedProgram()
        let adjusted = Guardrails.enforce(ProgramGenerator.generateUnchecked(input)).changedAnything
        let result = PlanScheduler.place(edited.occurrences, existing: existing, dayBounds: dayBounds)

        var placedProgram = edited
        placedProgram.occurrences = result.placed
        var byWeek: [Int: [PlannedOccurrence]] = [:]
        for occurrence in result.placed {
            byWeek[edited.weekIndex(of: occurrence.day), default: []].append(occurrence)
        }
        let lastWeek = Swift.max(edited.weekCount - 1, byWeek.keys.max() ?? 0)
        let weeks = (0...lastWeek).map { index -> WeekPreview in
            let items = Program.ordered(byWeek[index] ?? [])
            return WeekPreview(
                index: index,
                startDay: edited.startDay.adding(days: index * 7),
                endDay: edited.startDay.adding(days: index * 7 + 6),
                occurrences: items.sorted { a, b in
                    if a.day != b.day { return a.day < b.day }
                    return (a.startMinute ?? -1, a.key) < (b.startMinute ?? -1, b.key)
                },
                isLighter: items.contains { $0.isLighterWeek })
        }
        return PlanPreview(program: placedProgram, weeks: weeks, unplaced: result.unplaced, guardrailsAdjusted: adjusted)
    }

    /// Can this occurrence go to `day` without breaking a safety rule or leaving before the start?
    public func checkMove(key: String, to day: CalendarDay) -> MoveCheck {
        let current = editedProgram()
        guard let index = current.occurrences.firstIndex(where: { $0.key == key }) else { return .unknownOccurrence }
        guard day >= current.startDay, day >= input.today else { return .beforeStart }
        var candidate = current
        candidate.occurrences[index].day = day
        let before = Guardrails.violations(in: current)
        let after = Guardrails.violations(in: candidate)
        return after.isSubset(of: before) ? .allowed : .breaksWeeklyLimit
    }

    public mutating func remove(key: String) {
        edits.removed.insert(key)
        edits.moved[key] = nil
    }

    /// Moves an occurrence if allowed. Returns what was decided.
    @discardableResult
    public mutating func move(key: String, to day: CalendarDay) -> MoveCheck {
        let check = checkMove(key: key, to: day)
        if check == .allowed { edits.moved[key] = day }
        return check
    }
}
