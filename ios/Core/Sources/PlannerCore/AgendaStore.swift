import Foundation
import SwiftData
import TaskCore

/// What the composer collects before a task exists.
public struct TaskDraft: Equatable, Sendable {
    public var title = ""
    public var drawing: String?
    /// Key of the colour chosen by hand. Nil = the colour of the app.
    public var color: String?
    public var period: DayPeriod
    public var day: Date
    public var minutes = 30
    public var frequency: RepeatFrequency?
    public var weekdays: Set<Int> = []

    public init(period: DayPeriod, day: Date) {
        self.period = period
        self.day = day
    }

    public var rule: RepeatRule? { frequency.flatMap { RepeatRule($0, weekdays: weekdays).valid } }
}

/// The gestures of the calendar: add, carry to another moment or day, change the duration, repeat. When a task takes
/// the place of the next ones, they are pushed later, never lost. Works on the device only.
@MainActor
public final class AgendaStore {
    public let store: TaskStore
    private let context: ModelContext
    private let now: () -> Date
    private let calendar: Calendar

    /// Repeated tasks are written this many days ahead.
    public static let horizonDays = 60

    public init(
        store: TaskStore, context: ModelContext, now: @escaping () -> Date = Date.init, calendar: Calendar = .current
    ) {
        self.store = store
        self.context = context
        self.now = now
        self.calendar = calendar
    }

    // MARK: Reading

    /// The tasks planned on a day, timed ones first in order, then those without a time.
    public func tasks(on day: Date) throws -> [TaskItem] {
        try store.allTasks().filter { $0.plannedDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
            .sorted(by: DaySections.areInOrder)
    }

    /// Every planned task by day (start of day), for the week and the month.
    public func tasksByDay() throws -> [Date: [TaskItem]] {
        var days: [Date: [TaskItem]] = [:]
        for task in try store.allTasks() {
            guard let planned = task.plannedDate else { continue }
            days[calendar.startOfDay(for: planned), default: []].append(task)
        }
        return days.mapValues { $0.sorted(by: DaySections.areInOrder) }
    }

    public func rules() throws -> [UUID: RepeatRule] {
        var rules: [UUID: RepeatRule] = [:]
        for series in try context.fetch(FetchDescriptor<RepeatSeries>()) { rules[series.id] = series.rule }
        return rules
    }

    // MARK: Adding

    @discardableResult
    public func add(_ draft: TaskDraft) throws -> TaskItem {
        var day = calendar.startOfDay(for: draft.day)
        let rule = draft.rule
        if let rule, rule.frequency.usesWeekdays {
            // The first day that fits.
            let next = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: day) }
                .first { rule.weekdays.contains(RepeatRule.weekday(of: $0, calendar: calendar)) }
            day = next ?? day
        }
        let task = try store.createOrganized(
            title: draft.title, domain: .other, estimatedMinutes: draft.minutes, plannedDate: day)
        task.drawingRaw = draft.drawing
        task.blockColorRaw = draft.color
        if draft.period != .anytime {
            let others = try timed(on: day, except: task)
            task.startMinuteOfDay = freeStart(in: draft.period, day: day, minutes: draft.minutes, others: others)
        }
        try context.save()
        if let rule { try setRule(task, rule) }
        return task
    }

    /// Starts something right now (a routine, a step of a recipe). Later tasks are pushed.
    @discardableResult
    public func startNow(title: String, minutes: Int) throws -> TaskItem {
        let date = now()
        let task = try store.createBlock(
            title: title, plannedDate: calendar.startOfDay(for: date),
            startMinute: PlannerLogic.minuteOfDay(date, calendar: calendar), minutes: minutes, iconRaw: nil, colorRaw: nil)
        try pushAfter(task)
        return task
    }

    // MARK: Moving

    /// Puts a task in a part of the day, just before `next` (nil = at the end). Returns how many tasks were pushed.
    @discardableResult
    public func move(_ task: TaskItem, to period: DayPeriod, on day: Date, before next: TaskItem? = nil) throws -> Int {
        let day = calendar.startOfDay(for: day)
        guard period != .anytime else {
            try store.setSchedule(task, plannedDate: day, startMinute: nil)
            try followSeries(task)
            return 0
        }
        let others = try timed(on: day, except: task)
        let inside = others.filter { DayPeriod(startMinute: $0.startMinuteOfDay) == period }
        let index = next.flatMap { wanted in inside.firstIndex { $0.id == wanted.id } } ?? inside.count
        let following = inside.indices.contains(index) ? inside[index] : nil
        let previous = index > 0 ? inside[index - 1] : nil
        let bounds = period.bounds
        let minutes = task.estimatedMinutes
        var start: Int
        if let previous {
            let end = (previous.startMinuteOfDay ?? 0) + previous.estimatedMinutes
            let usual = previous.state == .done || following != nil ? 0 : period.usualStart
            start = max(end, min(usual, bounds.upperBound - minutes))
        } else if let following {
            start = max(period == .morning ? 7 * 60 : bounds.lowerBound, (following.startMinuteOfDay ?? 0) - minutes)
        } else {
            start = period.usualStart
        }
        let date = now()
        let minute = PlannerLogic.minuteOfDay(date, calendar: calendar)
        if calendar.isDate(day, inSameDayAs: date), minute < bounds.upperBound, start < minute, following?.state != .done {
            let current = others.first { isRunning($0, at: minute) }
            start = max(start, current.map { ($0.startMinuteOfDay ?? 0) + $0.estimatedMinutes } ?? Self.nextQuarter(minute))
        }
        start = max(0, min(bounds.upperBound - 5, start))
        try store.setSchedule(task, plannedDate: day, startMinute: start)
        let pushed = try pushAfter(task)
        try followSeries(task)
        return pushed
    }

    /// Same time, another day.
    public func move(_ task: TaskItem, toDay day: Date) throws {
        try store.setSchedule(task, plannedDate: calendar.startOfDay(for: day), startMinute: task.startMinuteOfDay)
    }

    // MARK: Changing

    @discardableResult
    public func setMinutes(_ task: TaskItem, _ minutes: Int) throws -> Int {
        try store.setEstimatedMinutes(task, min(max(minutes, TaskLimits.minMinutes), TaskLimits.maxMinutes))
        let pushed = try pushAfter(task)
        try followSeries(task)
        return pushed
    }

    public func rename(_ task: TaskItem, _ title: String) throws {
        task.title = try TaskValidation.validatedTitle(TaskValidation.collapsingWhitespace(title))
        task.modifiedAt = now()
        try context.save()
        try followSeries(task)
    }

    /// Repeats a task, changes how it repeats, or makes it happen once (nil). The past is never touched.
    public func setRule(_ task: TaskItem, _ rule: RepeatRule?) throws {
        guard let planned = task.plannedDate else { return }
        let day = calendar.startOfDay(for: planned)
        if let old = try series(of: task) {
            try deleteFollowing(old.id, after: day)
            // Another series may still own earlier days: they simply stay as they are.
            context.delete(old)
            for earlier in try store.allTasks() where earlier.seriesID == old.id { earlier.seriesID = nil }
        }
        task.seriesID = nil
        if let rule = rule?.valid {
            let series = RepeatSeries(rule: rule, task: task, anchor: day)
            context.insert(series)
            task.seriesID = series.id
            try write(series, through: horizon)
        }
        try context.save()
    }

    /// Writes the repeated tasks up to two months ahead, or up to `date` when the person looks further.
    public func refreshSeries(through date: Date? = nil) throws {
        let limit = max(horizon, date.map { calendar.startOfDay(for: $0) } ?? .distantPast)
        for series in try context.fetch(FetchDescriptor<RepeatSeries>()) where series.writtenThrough < limit {
            try write(series, through: limit)
        }
        try context.save()
    }

    // MARK: Private

    private var horizon: Date {
        let today = calendar.startOfDay(for: now())
        return calendar.date(byAdding: .day, value: Self.horizonDays, to: today) ?? today
    }

    private func series(of task: TaskItem) throws -> RepeatSeries? {
        guard let id = task.seriesID else { return nil }
        return try context.fetch(FetchDescriptor<RepeatSeries>()).first { $0.id == id }
    }

    private func write(_ series: RepeatSeries, through limit: Date) throws {
        guard let first = calendar.date(byAdding: .day, value: 1, to: series.writtenThrough) else { return }
        let rule = series.rule
        var day = first
        while day <= limit {
            if rule.occurs(on: day, anchor: series.anchor, calendar: calendar) {
                let task = TaskItem(
                    title: series.title, estimatedMinutes: series.minutes, plannedDate: day, createdAt: now())
                copy(series, to: task)
                context.insert(task)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        series.writtenThrough = limit
    }

    private func copy(_ series: RepeatSeries, to task: TaskItem) {
        task.title = series.title
        task.estimatedMinutes = series.minutes
        task.startMinuteOfDay = series.startMinute
        task.drawingRaw = series.drawingRaw
        task.blockColorRaw = series.colorRaw
        task.domainRaw = series.domainRaw
        task.seriesID = series.id
    }

    /// A change made on one day is kept for the following ones.
    public func followSeries(_ task: TaskItem) throws {
        guard let series = try series(of: task), let planned = task.plannedDate else { return }
        series.title = task.title
        series.minutes = task.estimatedMinutes
        series.startMinute = task.startMinuteOfDay
        series.drawingRaw = task.drawingRaw
        series.colorRaw = task.blockColorRaw
        let day = calendar.startOfDay(for: planned)
        for other in try store.allTasks() where other.seriesID == series.id && other.id != task.id && other.state != .done {
            if let date = other.plannedDate, calendar.startOfDay(for: date) > day { copy(series, to: other) }
        }
        try context.save()
    }

    private func deleteFollowing(_ id: UUID, after day: Date) throws {
        for task in try store.allTasks() where task.seriesID == id && task.state != .done {
            if let date = task.plannedDate, calendar.startOfDay(for: date) > day { context.delete(task) }
        }
    }

    private func timed(on day: Date, except task: TaskItem) throws -> [TaskItem] {
        try tasks(on: day).filter { $0.startMinuteOfDay != nil && $0.id != task.id }
    }

    private func isRunning(_ task: TaskItem, at minute: Int) -> Bool {
        guard task.state != .done, let start = task.startMinuteOfDay else { return false }
        return start <= minute && minute < start + task.estimatedMinutes
    }

    static func nextQuarter(_ minute: Int) -> Int { (minute + 14) / 15 * 15 }

    /// First free place from the usual start of the period.
    private func freeStart(in period: DayPeriod, day: Date, minutes: Int, others: [TaskItem]) -> Int {
        let date = now()
        let minute = PlannerLogic.minuteOfDay(date, calendar: calendar)
        var start = period.usualStart
        if calendar.isDate(day, inSameDayAs: date), minute < period.bounds.upperBound {
            start = max(start, Self.nextQuarter(minute))
        }
        for other in others where other.state != .done {
            let begin = other.startMinuteOfDay ?? 0
            if begin < start + minutes && begin + other.estimatedMinutes > start { start = begin + other.estimatedMinutes }
        }
        return min(start, period.bounds.upperBound - 5)
    }

    /// Pushes the tasks that `task` now covers, one after the other, until there is room again.
    @discardableResult
    private func pushAfter(_ task: TaskItem) throws -> Int {
        guard let start = task.startMinuteOfDay, let day = task.plannedDate else { return 0 }
        var end = start + task.estimatedMinutes
        var count = 0
        for other in try timed(on: day, except: task) {
            guard let begin = other.startMinuteOfDay, other.state != .done, begin >= start else { continue }
            if begin >= end { break }
            other.startMinuteOfDay = min(end, PlannerLogic.minutesPerDay - 1)
            other.modifiedAt = now()
            end += other.estimatedMinutes
            count += 1
        }
        if count > 0 { try context.save() }
        return count
    }
}

extension DayPeriod {
    public var bounds: Range<Int> {
        switch self {
        case .anytime: return 0..<PlannerLogic.minutesPerDay
        case .morning: return 0..<Self.afternoonStart
        case .afternoon: return Self.afternoonStart..<Self.eveningStart
        case .evening: return Self.eveningStart..<PlannerLogic.minutesPerDay
        }
    }

    /// 9:00, 14:00, 19:00.
    public var usualStart: Int { suggestedStart() ?? 9 * 60 }
}
