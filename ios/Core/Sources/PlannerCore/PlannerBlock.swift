import Foundation

/// State of a block on the timeline. There is deliberately no "late" state.
public enum BlockStatus: Equatable, Sendable {
    case upcoming
    case current
    case done
    case toReplan
}

/// A block of the day, as plain values (no SwiftData). Minutes are wall-clock minutes since local midnight.
public struct PlannerBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var startMinute: Int
    public var durationMinutes: Int
    public var isDone: Bool
    public var needsReplanning: Bool
    public var icon: BlockIcon
    public var color: BlockColor

    public init(
        id: UUID = UUID(),
        title: String,
        startMinute: Int,
        durationMinutes: Int,
        isDone: Bool = false,
        needsReplanning: Bool = false,
        icon: BlockIcon = .default,
        color: BlockColor = .default
    ) {
        self.id = id
        self.title = title
        self.startMinute = startMinute
        self.durationMinutes = durationMinutes
        self.isDone = isDone
        self.needsReplanning = needsReplanning
        self.icon = icon
        self.color = color
    }

    /// End in minutes since midnight. May exceed 1440 for a block that crosses midnight.
    public var endMinute: Int { startMinute + durationMinutes }

    /// End as drawn on the day: cut at midnight.
    public var visibleEndMinute: Int { min(endMinute, PlannerLogic.minutesPerDay) }

    /// Minutes that continue on the next day (0 for a block that ends before midnight).
    public var spillMinutes: Int { max(0, endMinute - PlannerLogic.minutesPerDay) }

    /// Two blocks overlap when they share time. A block ending when another starts does not overlap it.
    public func overlaps(_ other: PlannerBlock) -> Bool {
        startMinute < other.endMinute && other.startMinute < endMinute
    }
}
