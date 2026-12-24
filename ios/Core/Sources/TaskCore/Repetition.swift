import Foundation
import SwiftData

/// How often a task comes back. Raw values are stored on disk: never rename them.
public enum RepeatFrequency: String, CaseIterable, Codable, Sendable, Identifiable {
    case weekly, biweekly, monthly, yearly
    public var id: String { rawValue }
    public var usesWeekdays: Bool { self == .weekly || self == .biweekly }
}

/// The rule of a repeated task. Weekdays go from 0 (Monday) to 6 (Sunday).
public struct RepeatRule: Equatable, Hashable, Codable, Sendable {
    public var frequency: RepeatFrequency
    public var weekdays: Set<Int>

    public init(_ frequency: RepeatFrequency, weekdays: Set<Int> = []) {
        self.frequency = frequency
        self.weekdays = weekdays.filter { (0...6).contains($0) }
    }

    /// Nil when the rule would never happen.
    public var valid: RepeatRule? { frequency.usesWeekdays && weekdays.isEmpty ? nil : self }

    /// 0 = Monday ... 6 = Sunday, whatever the first weekday of the calendar.
    public static func weekday(of date: Date, calendar: Calendar) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// True when the task happens on `day`. `anchor` is the first day of the series; nothing happens before it.
    public func occurs(on day: Date, anchor: Date, calendar: Calendar) -> Bool {
        let start = calendar.startOfDay(for: anchor)
        let target = calendar.startOfDay(for: day)
        guard target >= start else { return false }
        switch frequency {
        case .weekly:
            return weekdays.contains(Self.weekday(of: target, calendar: calendar))
        case .biweekly:
            guard weekdays.contains(Self.weekday(of: target, calendar: calendar)) else { return false }
            let monday = calendar.date(
                byAdding: .day, value: -Self.weekday(of: start, calendar: calendar), to: start) ?? start
            let days = calendar.dateComponents([.day], from: monday, to: target).day ?? 0
            return (days / 7) % 2 == 0
        case .monthly:
            // The 31st becomes the last day of a shorter month.
            let wanted = calendar.component(.day, from: start)
            let last = calendar.range(of: .day, in: .month, for: target)?.count ?? 31
            return calendar.component(.day, from: target) == min(wanted, last)
        case .yearly:
            guard calendar.component(.month, from: target) == calendar.component(.month, from: start) else { return false }
            let wanted = calendar.component(.day, from: start)
            let last = calendar.range(of: .day, in: .month, for: target)?.count ?? 31
            return calendar.component(.day, from: target) == min(wanted, last)
        }
    }
}

/// A task that comes back: what to write on each day it happens. The occurrences are ordinary tasks with its id.
@Model
public final class RepeatSeries {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var minutes: Int
    public var startMinute: Int?
    public var drawingRaw: String?
    public var colorRaw: String?
    public var domainRaw: String?
    public var frequencyRaw: String
    public var weekdaysRaw: [Int]
    public var anchor: Date
    /// Last day already written (start of day).
    public var writtenThrough: Date

    public init(id: UUID = UUID(), rule: RepeatRule, task: TaskItem, anchor: Date) {
        self.id = id
        self.title = task.title
        self.minutes = task.estimatedMinutes
        self.startMinute = task.startMinuteOfDay
        self.drawingRaw = task.drawingRaw
        self.colorRaw = task.blockColorRaw
        self.domainRaw = task.domainRaw
        self.frequencyRaw = rule.frequency.rawValue
        self.weekdaysRaw = rule.weekdays.sorted()
        self.anchor = anchor
        self.writtenThrough = anchor
    }

    /// A copy that is not kept in the store, used while the series itself is replaced.
    public convenience init(rule: RepeatRule, copying other: RepeatSeries) {
        self.init(rule: rule, task: TaskItem(title: other.title), anchor: other.anchor)
        copyTask(of: other)
    }

    /// What is written on each day, without the rule.
    public func copyTask(of other: RepeatSeries) {
        title = other.title
        minutes = other.minutes
        startMinute = other.startMinute
        drawingRaw = other.drawingRaw
        colorRaw = other.colorRaw
        domainRaw = other.domainRaw
    }

    /// True when this day is not like the others: something was changed on it only.
    public func differs(from task: TaskItem) -> Bool {
        title != task.title || minutes != task.estimatedMinutes || startMinute != task.startMinuteOfDay
            || drawingRaw != task.drawingRaw || colorRaw != task.blockColorRaw
    }

    public var rule: RepeatRule {
        RepeatRule(RepeatFrequency(rawValue: frequencyRaw) ?? .weekly, weekdays: Set(weekdaysRaw))
    }
}

/// A list made by the person, or the settings of a list of the app (new name, hidden).
@Model
public final class UserList {
    @Attribute(.unique) public var id: UUID
    public var name: String
    /// Raw value of `TodoList` when this only renames or hides a list of the app.
    public var builtInRaw: String?
    public var isHidden: Bool
    public var position: Int
    public var createdAt: Date

    public init(
        id: UUID = UUID(), name: String, builtInRaw: String? = nil, isHidden: Bool = false, position: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.builtInRaw = builtInRaw
        self.isHidden = isHidden
        self.position = position
        self.createdAt = createdAt
    }
}

public struct RoutineStep: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var minutes: Int

    public init(id: UUID = UUID(), title: String, minutes: Int = 10) {
        self.id = id
        self.title = title
        self.minutes = minutes
    }
}

/// A routine: steps that follow each other. The ticks only count for the day they were made.
@Model
public final class Routine {
    @Attribute(.unique) public var id: UUID
    public var name: String
    /// 0 = Monday ... 6 = Sunday.
    public var weekdaysRaw: [Int]
    public var stepsData: Data?
    public var doneDay: Date?
    public var doneRaw: [String]
    public var position: Int
    public var createdAt: Date

    public init(
        id: UUID = UUID(), name: String, weekdays: Set<Int> = Set(0...6), steps: [RoutineStep] = [], position: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.weekdaysRaw = weekdays.sorted()
        self.stepsData = try? JSONEncoder().encode(steps)
        self.doneDay = nil
        self.doneRaw = []
        self.position = position
        self.createdAt = createdAt
    }

    public var steps: [RoutineStep] {
        get { stepsData.flatMap { try? JSONDecoder().decode([RoutineStep].self, from: $0) } ?? [] }
        set { stepsData = try? JSONEncoder().encode(newValue) }
    }

    public var weekdays: Set<Int> {
        get { Set(weekdaysRaw) }
        set { weekdaysRaw = newValue.sorted() }
    }

    public var totalMinutes: Int { steps.reduce(0) { $0 + $1.minutes } }

    public func isDone(_ step: RoutineStep, on day: Date, calendar: Calendar = .current) -> Bool {
        guard let doneDay, calendar.isDate(doneDay, inSameDayAs: day) else { return false }
        return doneRaw.contains(step.id.uuidString)
    }

    /// Ticks or unticks a step. Yesterday's ticks are forgotten.
    public func toggle(_ step: RoutineStep, on day: Date, calendar: Calendar = .current) {
        if doneDay.map({ calendar.isDate($0, inSameDayAs: day) }) != true {
            doneDay = calendar.startOfDay(for: day)
            doneRaw = []
        }
        if let index = doneRaw.firstIndex(of: step.id.uuidString) { doneRaw.remove(at: index) }
        else { doneRaw.append(step.id.uuidString) }
    }

    public func reset() {
        doneDay = nil
        doneRaw = []
    }
}

extension Sequence where Element == TaskItem {
    /// Without the copies of repeated tasks: they are written weeks ahead and must not fill the lists and reviews.
    public var withoutRepeats: [TaskItem] { filter { $0.seriesID == nil } }

    /// Repeated tasks only count on their own day.
    public func repeatsOnly(on day: Date, calendar: Calendar) -> [TaskItem] {
        filter { task in
            task.seriesID == nil || (task.plannedDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false)
        }
    }
}
