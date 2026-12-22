import Foundation
import TaskCore

extension TaskItem {
    /// True when the task has both a day and a start time.
    public var isPlannerBlock: Bool { plannedDate != nil && startMinuteOfDay != nil }

    public var blockIcon: BlockIcon {
        blockIconRaw.flatMap(BlockIcon.init(rawValue:)) ?? .default
    }

    public var blockColor: BlockColor {
        blockColorRaw.flatMap(BlockColor.init(rawValue:)) ?? .default
    }

    /// Plain-value copy for the planner, or nil if the task is not placed on the timeline
    /// (or has an impossible start time).
    public var plannerBlock: PlannerBlock? {
        guard isPlannerBlock, let start = startMinuteOfDay,
              (0..<PlannerLogic.minutesPerDay).contains(start) else { return nil }
        return PlannerBlock(
            id: id,
            title: title,
            startMinute: start,
            durationMinutes: max(estimatedMinutes, 1),
            isDone: state == .done,
            needsReplanning: needsReplanning,
            icon: blockIcon,
            color: blockColor
        )
    }
}
