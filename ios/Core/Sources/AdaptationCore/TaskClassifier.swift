import Foundation
import TaskCore

/// A commitment is kept whatever happens to the day; a flexible (optional) task can be moved.
public enum TaskNature: String, Equatable, Sendable {
    case commitment
    case flexible
}

/// What makes a task demanding: a duration at or above `minutes`, an important box (Urgent+Important or just
/// Important), or a domain of the closed list of the bank.
public struct DemandingRules: Equatable, Sendable {
    public static let defaultMinutes = 45

    public var minutes: Int
    public var domainRaws: Set<String>

    public init(minutes: Int = DemandingRules.defaultMinutes, domainRaws: Set<String> = []) {
        self.minutes = minutes
        self.domainRaws = domainRaws
    }
}

/// The rules that sort the tasks of a day. Pure functions of values.
public enum TaskClassifier {
    /// Commitment: a fixed hour, a deadline today (or earlier), or the box Urgent+Important. Anything else is flexible (facultatif).
    public static func nature(of task: TaskSnapshot, on day: Date, calendar: Calendar) -> TaskNature {
        if task.startMinute != nil { return .commitment }
        if task.quadrant == .now { return .commitment }
        if let due = task.dueDate, calendar.startOfDay(for: due) <= calendar.startOfDay(for: day) {
            return .commitment
        }
        return .flexible
    }

    /// A commitment that a fixed hour alone does not make: a deadline today (or earlier) or the box Urgent+Important.
    /// "Something came up" may propose to move a task with a fixed hour that falls in its window, but never one of these.
    public static func isDeadlineCommitment(_ task: TaskSnapshot, on day: Date, calendar: Calendar) -> Bool {
        if task.quadrant == .now { return true }
        if let due = task.dueDate, calendar.startOfDay(for: due) <= calendar.startOfDay(for: day) { return true }
        return false
    }

    /// Demanding: long (`rules.minutes` or more), important (boxes Urgent+Important and Important), or of a marked domain.
    public static func isDemanding(_ task: TaskSnapshot, rules: DemandingRules) -> Bool {
        if task.minutes >= rules.minutes { return true }
        if task.quadrant == .now || task.quadrant == .plan { return true }
        return rules.domainRaws.contains(task.domainRaw)
    }
}
