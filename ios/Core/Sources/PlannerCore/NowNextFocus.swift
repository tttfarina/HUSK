import Foundation

/// How much of the day is shown. Three levels rather than all or nothing: the person chooses, nothing is judged,
/// and what is not shown stays where it is.
public enum FocusLevel: String, CaseIterable, Identifiable, Sendable {
    /// One thing, one step.
    case low
    /// The next few things of the day.
    case gentle
    /// Everything.
    case full

    public static let `default`: FocusLevel = .gentle
    public var id: String { rawValue }

    /// How many open tasks of today are listed. Nil = all of them.
    public var dayLimit: Int? {
        switch self {
        case .low: return 1
        case .gentle: return 6
        case .full: return nil
        }
    }

    /// The open things of the day this level shows: what runs or comes next first, then what has no time, then the
    /// blocks whose time has passed. `untimed` are the open tasks without a start time, in display order.
    public func visibleIDs(blocks: [PlannerBlock], untimed: [UUID], atMinute minute: Int) -> Set<UUID> {
        let open = PlannerLogic.sorted(blocks.filter { !$0.isDone && !$0.needsReplanning })
        let ordered = open.filter { $0.endMinute > minute }.map(\.id) + untimed
            + open.filter { $0.endMinute <= minute }.map(\.id)
        return Set(ordered.prefix(dayLimit ?? ordered.count))
    }

    /// Positions of the steps to show. With low energy, only the first one left (none once all are done).
    public func visibleSteps(isDone: [Bool]) -> [Int] {
        guard self == .low else { return Array(isDone.indices) }
        return isDone.firstIndex(of: false).map { [$0] } ?? []
    }
}

/// "Now / Next" for the first screen: the running block, or else the first open task of the day that has no time.
public struct NowNextFocus: Equatable, Sendable {
    public let nowID: UUID?
    /// The running block, when "now" is a block with a time.
    public let block: PlannerBlock?
    public let minutesRemaining: Int?
    /// Blocks still to come, in chronological order.
    public let upcoming: [PlannerBlock]
    public let minutesUntilNext: Int?
    /// Free minutes between the running block and the next one, when short enough to be a transition.
    public let transitionMinutes: Int?

    /// A longer gap is free time, not a transition.
    public static let maxTransition = 30

    /// `untimed` are the open tasks of today without a start time, in display order.
    public init(blocks: [PlannerBlock], untimed: [UUID], atMinute minute: Int) {
        let snapshot = PlannerLogic.snapshot(of: blocks, atMinute: minute)
        let later = PlannerLogic.sorted(
            blocks.filter { !$0.isDone && !$0.needsReplanning && $0.startMinute > minute })
        block = snapshot.current
        nowID = snapshot.current?.id ?? untimed.first
        minutesRemaining = snapshot.minutesRemaining
        upcoming = later
        minutesUntilNext = snapshot.minutesUntilNext
        if let current = snapshot.current, let next = later.first {
            let gap = next.startMinute - current.endMinute
            transitionMinutes = (1...Self.maxTransition).contains(gap) ? gap : nil
        } else {
            transitionMinutes = nil
        }
    }

    /// Duration after a "5 minutes more / less" tap. A running block never ends in the past.
    public static func adjustedDuration(of block: PlannerBlock, by delta: Int, atMinute minute: Int) -> Int {
        let elapsed = max(0, minute - block.startMinute)
        let floor = max(PlannerLogic.minDuration, min(block.durationMinutes, elapsed + PlannerLogic.snapStep))
        return max(floor, block.durationMinutes + delta)
    }
}
