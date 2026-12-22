import Foundation
import PlannerCore
import TaskCore

public enum DayLoadLevel: String, CaseIterable, Equatable, Sendable {
    case light
    case balanced
    case heavy

    /// One level up, capped at heavy.
    var raised: DayLoadLevel {
        switch self {
        case .light: return .balanced
        case .balanced, .heavy: return .heavy
        }
    }

    /// Id of the fixed sentence of the bank for this level.
    public var messageID: String {
        switch self {
        case .light: return AdaptationMessage.loadLight
        case .balanced: return AdaptationMessage.loadBalanced
        case .heavy: return AdaptationMessage.loadHeavy
        }
    }
}

/// The simple gauge of a day.
public struct DayLoad: Equatable, Sendable {
    public let level: DayLoadLevel
    /// Open tasks still to do, in minutes.
    public let plannedMinutes: Int
    /// Time left in the day (profile hours), in minutes.
    public let availableMinutes: Int
    public let demandingCount: Int
    /// Planned over available, in percent (999 at most; 999 when nothing is available but something is planned).
    public let percent: Int

    /// Share of the bar to fill, 0 to 100.
    public var barPercent: Int { min(percent, 100) }
    /// Nothing left to do: the gauge has nothing to say.
    public var isEmpty: Bool { plannedMinutes == 0 }
}

/// Pure rules of the gauge, of the time available and of the planning budget.
public enum DayLoadGauge {
    /// The level of a day. Planned time against available time: up to 40 % light, up to 80 % balanced, above heavy.
    /// Three demanding tasks or more raise the level by one. Nothing planned is always light.
    public static func level(plannedMinutes: Int, availableMinutes: Int, demandingCount: Int) -> DayLoadLevel {
        guard plannedMinutes > 0 else { return .light }
        guard availableMinutes > 0 else { return .heavy }
        let percent = plannedMinutes * 100 / availableMinutes
        var level: DayLoadLevel
        if percent <= AdaptationLimits.lightMaxPercent {
            level = .light
        } else if percent <= AdaptationLimits.balancedMaxPercent {
            level = .balanced
        } else {
            level = .heavy
        }
        if demandingCount >= AdaptationLimits.demandingCountForHeavier { level = level.raised }
        return level
    }

    /// Time left in `day`, in minutes: the hours of the profile, from now when `day` is today. Zero once they are over.
    public static func availableMinutes(on day: Date, now: Date, calendar: Calendar, range: TimelineRange) -> Int {
        guard calendar.isDate(day, inSameDayAs: now) else { return range.durationMinutes }
        let minute = PlannerLogic.minuteOfDay(now, calendar: calendar)
        return max(0, range.endMinute - max(minute, range.startMinute))
    }

    /// The tasks that still count on `day`: planned that day, not done, not put aside ("not today"), and (today)
    /// not a block whose time has already passed.
    public static func countedTasks(
        _ tasks: [TaskSnapshot], on day: Date, now: Date, calendar: Calendar
    ) -> [TaskSnapshot] {
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let minute = PlannerLogic.minuteOfDay(now, calendar: calendar)
        return tasks.filter { task in
            guard task.isOpen, !task.needsReplanning, let planned = task.plannedDate,
                  calendar.isDate(planned, inSameDayAs: day) else { return false }
            if isToday, let end = task.endMinute, end <= minute { return false }
            return true
        }
    }

    public static func evaluate(
        tasks: [TaskSnapshot], day: Date, now: Date, calendar: Calendar, range: TimelineRange, rules: DemandingRules
    ) -> DayLoad {
        let counted = countedTasks(tasks, on: day, now: now, calendar: calendar)
        let planned = counted.reduce(0) { $0 + $1.minutes }
        let available = availableMinutes(on: day, now: now, calendar: calendar, range: range)
        let demanding = counted.filter { TaskClassifier.isDemanding($0, rules: rules) }.count
        let percent = available > 0 ? min(planned * 100 / available, 999) : (planned > 0 ? 999 : 0)
        return DayLoad(
            level: level(plannedMinutes: planned, availableMinutes: available, demandingCount: demanding),
            plannedMinutes: planned, availableMinutes: available, demandingCount: demanding, percent: percent)
    }

    // MARK: Planning budget

    /// The planner never uses more than 80 % of the available time: this is that share, in minutes.
    public static func planningCap(availableMinutes: Int) -> Int {
        max(0, availableMinutes) * AdaptationLimits.balancedMaxPercent / 100
    }

    /// Minutes that can still be added to a day that already holds `plannedMinutes`.
    public static func remainingBudget(availableMinutes: Int, plannedMinutes: Int) -> Int {
        max(0, planningCap(availableMinutes: availableMinutes) - plannedMinutes)
    }

    /// Minutes the planner can still add to `day`: 80 % of the available time, minus what is already planned.
    public static func remainingBudget(
        tasks: [TaskSnapshot], on day: Date, now: Date, calendar: Calendar, range: TimelineRange
    ) -> Int {
        let planned = countedTasks(tasks, on: day, now: now, calendar: calendar).reduce(0) { $0 + $1.minutes }
        let available = availableMinutes(on: day, now: now, calendar: calendar, range: range)
        return remainingBudget(availableMinutes: available, plannedMinutes: planned)
    }

    // MARK: Rest

    /// Demanding blocks (fixed hour) right after which another block starts within 15 minutes: a short break
    /// can be suggested there. Only a suggestion.
    public static func blocksNeedingABreak(_ tasks: [TaskSnapshot], rules: DemandingRules) -> Set<UUID> {
        let blocks = tasks.filter { $0.isOpen && $0.startMinute != nil }
            .sorted { ($0.startMinute ?? 0, $0.id.uuidString) < ($1.startMinute ?? 0, $1.id.uuidString) }
        var result = Set<UUID>()
        for (index, block) in blocks.enumerated() where TaskClassifier.isDemanding(block, rules: rules) {
            guard let end = block.endMinute else { continue }
            if let next = blocks.dropFirst(index + 1).first?.startMinute, next - end < AdaptationLimits.breakGapMinutes {
                result.insert(block.id)
            }
        }
        return result
    }
}
