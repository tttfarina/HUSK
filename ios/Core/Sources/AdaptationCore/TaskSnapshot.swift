import Foundation
import TaskCore

/// Every threshold of AdaptationCore, in one place. Whole numbers only: no floating point in a decision.
public enum AdaptationLimits {
    // MARK: Learned durations
    /// Fewer observations than this: nothing is learned.
    public static let minObservations = 3
    /// Only the most recent observations of a category are read.
    public static let maxObservations = 20
    /// Learned ratio (actual / estimated) bounds, in thousandths: 0.5 to 3.
    public static let minRatioMilli = 500
    public static let maxRatioMilli = 3000
    /// A ratio farther from the median than this many times the spread is ignored.
    public static let outlierFactor = 3
    /// Floor of the spread (thousandths), so that a very regular history does not turn a small gap into an outlier.
    public static let minToleranceMilli = 100
    /// A learned duration is only proposed when it differs from the estimate by at least this many minutes...
    public static let proposalMinGapMinutes = 5
    /// ... and by at least this share of the estimate.
    public static let proposalMinGapPercent = 20

    // MARK: Load of a day
    /// Planned time up to this share of the available time (percent) is a light day.
    public static let lightMaxPercent = 40
    /// Up to this share it is a balanced day; above it, a heavy day. Also the share the planner never exceeds.
    public static let balancedMaxPercent = 80
    /// This many demanding tasks raise the day by one level.
    public static let demandingCountForHeavier = 3
    /// Gap (minutes) under which a task that follows a demanding block leaves no room to breathe.
    public static let breakGapMinutes = 15

    // MARK: Quick actions
    /// "Something came up, later": the window starts this many minutes after now, rounded up to the quarter hour.
    public static let laterOffsetMinutes = 120
    /// A moved task goes to one of the next days, as long as that day stays under `balancedMaxPercent`.
    public static let spillDays = 3

    // MARK: End of day
    /// End of day when the profile gives nothing.
    public static let defaultEndOfDayMinute = 20 * 60
    /// The end of day is this long before the bedtime of the profile.
    public static let endOfDayBeforeBedMinutes = 60
    public static let earliestEndOfDayMinute = 18 * 60
    public static let latestEndOfDayMinute = 22 * 60 + 30
    /// More tasks than this: one grouped card instead of one card per task.
    public static let groupingThreshold = 3
}

/// A plain copy of what the rules read from a task, so that every decision is a pure function of values.
public struct TaskSnapshot: Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var minutes: Int
    public var state: TaskState
    public var plannedDate: Date?
    /// Start time (minutes since midnight). Non-nil = fixed hour.
    public var startMinute: Int?
    public var quadrant: PriorityQuadrant
    public var domainRaw: String
    public var dueDate: Date?
    public var needsReplanning: Bool
    public var createdAt: Date
    public var manualOrder: Int?

    public init(
        id: UUID = UUID(), title: String, minutes: Int = TaskLimits.defaultMinutes, state: TaskState = .todo,
        plannedDate: Date? = nil, startMinute: Int? = nil, quadrant: PriorityQuadrant = .unclassified,
        domainRaw: String = TaskDomain.other.rawValue, dueDate: Date? = nil, needsReplanning: Bool = false,
        createdAt: Date = Date(timeIntervalSince1970: 0), manualOrder: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.minutes = minutes
        self.state = state
        self.plannedDate = plannedDate
        self.startMinute = startMinute
        self.quadrant = quadrant
        self.domainRaw = domainRaw
        self.dueDate = dueDate
        self.needsReplanning = needsReplanning
        self.createdAt = createdAt
        self.manualOrder = manualOrder
    }

    public init(_ task: TaskItem) {
        self.init(
            id: task.id, title: task.title, minutes: task.estimatedMinutes, state: task.state,
            plannedDate: task.plannedDate, startMinute: task.startMinuteOfDay, quadrant: task.quadrant,
            domainRaw: task.domain.rawValue, dueDate: task.dueDate, needsReplanning: task.needsReplanning,
            createdAt: task.createdAt, manualOrder: task.manualOrder)
    }

    /// End of a task with a fixed hour (minutes since midnight).
    public var endMinute: Int? { startMinute.map { $0 + max(minutes, 1) } }

    public var isOpen: Bool { state != .done }

    /// Display and decision order: the more important first, then the manual order, creation, id. Deterministic.
    static func priorityPrecedes(_ a: TaskSnapshot, _ b: TaskSnapshot) -> Bool {
        if a.quadrant.rank != b.quadrant.rank { return a.quadrant.rank < b.quadrant.rank }
        let (oa, ob) = (a.manualOrder ?? Int.max, b.manualOrder ?? Int.max)
        if oa != ob { return oa < ob }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    /// Order of a day list: fixed hours first (by hour), then the others by priority.
    static func dayOrderPrecedes(_ a: TaskSnapshot, _ b: TaskSnapshot) -> Bool {
        switch (a.startMinute, b.startMinute) {
        case let (x?, y?):
            if x != y { return x < y }
            return priorityPrecedes(a, b)
        case (_?, nil): return true
        case (nil, _?): return false
        case (nil, nil): return priorityPrecedes(a, b)
        }
    }
}
