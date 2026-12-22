import Foundation
import PlannerCore

/// What an occurrence is, for the safety rules. Only `.session` counts as training or study load.
public enum OccurrenceKind: String, Codable, Sendable {
    case session
    case task
    case rest
    case routine
    case review
}

/// A range of minutes since midnight, inclusive start, exclusive end.
public struct ClockWindow: Codable, Hashable, Sendable {
    public var start: Int
    public var end: Int

    public init(start: Int, end: Int) {
        self.start = start
        self.end = end
    }
}

/// One dated session or task of a program, before it exists as a task of the planner.
/// `key` is stable: the same answers give the same keys (so edits and tests can refer to them).
public struct PlannedOccurrence: Identifiable, Codable, Hashable, Sendable {
    public let key: String
    public let proposalID: String
    /// Position of the proposal among the chosen ones: earlier proposals get the first choice of slots.
    public let proposalOrder: Int
    public var day: CalendarDay
    /// Wall-clock start. Nil until placed, and for plain tasks (which have no time).
    public var startMinute: Int?
    public var durationMinutes: Int
    /// Where the block would like to be. Nil for a plain task.
    public var window: ClockWindow?
    public var title: BankText
    public let kind: OccurrenceKind
    public let weekIndex: Int
    /// A recovery or taper week: lighter on purpose.
    public let isLighterWeek: Bool
    public let icon: BlockIcon
    public let color: BlockColor

    public var id: String { key }
    public var isBlock: Bool { window != nil }

    public init(
        key: String, proposalID: String, proposalOrder: Int, day: CalendarDay, startMinute: Int? = nil,
        durationMinutes: Int, window: ClockWindow?, title: BankText, kind: OccurrenceKind,
        weekIndex: Int, isLighterWeek: Bool = false, icon: BlockIcon = .task, color: BlockColor = .blue
    ) {
        self.key = key
        self.proposalID = proposalID
        self.proposalOrder = proposalOrder
        self.day = day
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.window = window
        self.title = title
        self.kind = kind
        self.weekIndex = weekIndex
        self.isLighterWeek = isLighterWeek
        self.icon = icon
        self.color = color
    }
}

/// The dated content of a plan. Weeks are windows of seven days counted from `startDay`.
public struct Program: Codable, Equatable, Sendable {
    public var occurrences: [PlannedOccurrence]
    public var startDay: CalendarDay
    /// Last day of the horizon, included.
    public var endDay: CalendarDay
    public var weekCount: Int
    public var templateID: String?

    public init(occurrences: [PlannedOccurrence], startDay: CalendarDay, endDay: CalendarDay, weekCount: Int, templateID: String?) {
        self.occurrences = occurrences
        self.startDay = startDay
        self.endDay = endDay
        self.weekCount = weekCount
        self.templateID = templateID
    }

    /// Index of the 7-day window (counted from the start day) that contains a day. Negative before the start.
    public func weekIndex(of day: CalendarDay) -> Int {
        let delta = startDay.days(until: day)
        return delta >= 0 ? delta / 7 : -((-delta + 6) / 7)
    }

    /// Chronological, with a stable tie-break.
    public static func ordered(_ occurrences: [PlannedOccurrence]) -> [PlannedOccurrence] {
        occurrences.sorted { a, b in
            if a.day != b.day { return a.day < b.day }
            if a.proposalOrder != b.proposalOrder { return a.proposalOrder < b.proposalOrder }
            return a.key < b.key
        }
    }
}

/// "Lighter" and "more sessions" asked in the preview. Part of the input of the generation.
public struct PlanAdjustments: Codable, Equatable, Sendable {
    public static let maxLighter = 3
    public static let maxExtraSessions = 2

    public var lighter: Int
    public var extraSessions: Int

    public init(lighter: Int = 0, extraSessions: Int = 0) {
        self.lighter = Swift.min(Swift.max(lighter, 0), Self.maxLighter)
        self.extraSessions = Swift.min(Swift.max(extraSessions, 0), Self.maxExtraSessions)
    }

    public static let none = PlanAdjustments()
}
