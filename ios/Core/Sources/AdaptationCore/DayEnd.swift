import Foundation
import Observation
import PlannerCore
import TaskCore

/// What was chosen for a task at the end of the day. "Reschedule" can be tomorrow or a day picked by the person.
public enum DayEndChoice: Equatable, Sendable {
    case postpone
    case split
    case edit
    case delete
    case leaveAsIs
}

/// How the unfinished tasks are shown.
public enum DayEndLayout: Equatable, Sendable {
    /// Nothing to ask.
    case none
    /// One card "What to do with X?" per task (three tasks or fewer).
    case individual
    /// One card for all, with a choice per task (more than three).
    case grouped
}

/// "Leave as is": the tasks the person chose to keep where they are. A task comes back only once its day changes.
/// Plain data that the app keeps in its settings. Nothing leaves the device.
public struct DayEndMemory: Codable, Equatable, Sendable {
    /// Task id -> the planned day (seconds since 1970) it had when it was left as it was.
    private(set) var leftAsIs: [String: Double] = [:]

    public init() {}

    public static func decode(_ data: Data?) -> DayEndMemory {
        guard let data, let value = try? JSONDecoder().decode(DayEndMemory.self, from: data) else { return DayEndMemory() }
        return value
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public mutating func leave(taskID: UUID, plannedDate: Date) {
        leftAsIs[taskID.uuidString] = plannedDate.timeIntervalSince1970
    }

    public func isLeftAsIs(taskID: UUID, plannedDate: Date) -> Bool {
        leftAsIs[taskID.uuidString] == plannedDate.timeIntervalSince1970
    }

    /// Forgets what is no longer useful (tasks that are gone or done).
    public mutating func keepOnly(_ ids: Set<UUID>) {
        let kept = Set(ids.map(\.uuidString))
        leftAsIs = leftAsIs.filter { kept.contains($0.key) }
    }

    public var count: Int { leftAsIs.count }
}

/// The rules of the end of the day. Pure functions.
public enum DayEndRules {
    /// Minute of the end of day: an hour before the bedtime of the profile (between 18:00 and 22:30), else 20:00.
    public static func triggerMinute(bedtimeMinute: Int?) -> Int {
        guard let bedtime = bedtimeMinute, (0..<PlannerLogic.minutesPerDay).contains(bedtime),
              bedtime >= AdaptationLimits.earliestEndOfDayMinute else { return AdaptationLimits.defaultEndOfDayMinute }
        let target = bedtime - AdaptationLimits.endOfDayBeforeBedMinutes
        return min(max(target, AdaptationLimits.earliestEndOfDayMinute), AdaptationLimits.latestEndOfDayMinute)
    }

    /// The tasks to ask about: planned, not done, not put aside ("not today"), not left as they are, and either
    /// planned on an earlier day, or planned today once the end of the day has come. Oldest day first.
    public static func pending(
        tasks: [TaskSnapshot], now: Date, calendar: Calendar, triggerMinute: Int, memory: DayEndMemory = DayEndMemory()
    ) -> [TaskSnapshot] {
        let today = calendar.startOfDay(for: now)
        let atEndOfDay = PlannerLogic.minuteOfDay(now, calendar: calendar) >= triggerMinute
        return tasks.filter { task in
            guard task.isOpen, !task.needsReplanning, let planned = task.plannedDate else { return false }
            if memory.isLeftAsIs(taskID: task.id, plannedDate: planned) { return false }
            let plannedDay = calendar.startOfDay(for: planned)
            if plannedDay < today { return true }
            return plannedDay == today && atEndOfDay
        }.sorted { a, b in
            let (da, db) = (a.plannedDate ?? .distantPast, b.plannedDate ?? .distantPast)
            let (sa, sb) = (calendar.startOfDay(for: da), calendar.startOfDay(for: db))
            if sa != sb { return sa < sb }
            return TaskSnapshot.dayOrderPrecedes(a, b)
        }
    }

    public static func layout(count: Int) -> DayEndLayout {
        if count <= 0 { return .none }
        return count > AdaptationLimits.groupingThreshold ? .grouped : .individual
    }
}

/// The end of day as the screen sees it: which tasks to ask about, and the answers (through `TaskStore`).
/// There is no count of "missed" tasks anywhere: only the tasks to decide on. The last postponement can be undone.
@MainActor
@Observable
public final class DayEndReview {
    public private(set) var pending: [TaskItem] = []
    public private(set) var layout: DayEndLayout = .none
    public private(set) var saveFailed = false
    /// The task last rescheduled, with its day before: "Put back as before".
    public private(set) var lastPostponed: PostponeUndo?

    /// What is needed to put the last rescheduled task back.
    public struct PostponeUndo {
        public let task: TaskItem
        public let previous: Date?
    }

    @ObservationIgnored private let store: TaskStore
    @ObservationIgnored private let saveMemory: (Data?) -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var memory: DayEndMemory

    public init(
        store: TaskStore, loadMemory: () -> Data?, saveMemory: @escaping (Data?) -> Void,
        now: @escaping () -> Date = Date.init, calendar: Calendar = .current
    ) {
        self.store = store
        self.saveMemory = saveMemory
        self.now = now
        self.calendar = calendar
        self.memory = DayEndMemory.decode(loadMemory())
    }

    /// Looks at the tasks again. `bedtimeMinute`: from the profile, if any.
    public func refresh(bedtimeMinute: Int?) {
        let all: [TaskItem]
        do { all = try store.allTasks().withoutRepeats } catch {
            saveFailed = true
            return
        }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let list = DayEndRules.pending(
            tasks: all.map(TaskSnapshot.init), now: now(), calendar: calendar,
            triggerMinute: DayEndRules.triggerMinute(bedtimeMinute: bedtimeMinute), memory: memory)
        pending = list.compactMap { byID[$0.id] }
        layout = DayEndRules.layout(count: pending.count)
        // Forget the tasks that are done or gone.
        let openIDs = Set(all.filter { $0.state != .done }.map(\.id))
        memory.keepOnly(openIDs)
        saveMemory(memory.encoded())
    }

    /// Reschedules to `day` (tomorrow, or the day the person picked). Can be undone once.
    public func postpone(_ task: TaskItem, to day: Date) {
        let previous = task.plannedDate
        guard run({ try store.setPlannedDate(task, calendar.startOfDay(for: day)) }) else { return }
        lastPostponed = PostponeUndo(task: task, previous: previous)
        remove(task)
    }

    /// The day after today, as the start of that day.
    public func tomorrow() -> Date {
        PlannerLogic.nextDay(after: now(), calendar: calendar)
    }

    public func delete(_ task: TaskItem) {
        guard run({ try store.delete(task) }) else { return }
        if lastPostponed?.task === task { lastPostponed = nil }
        remove(task)
    }

    /// "Leave as it is": the task stays where it is and is not asked about again until its day changes.
    public func leaveAsIs(_ task: TaskItem) {
        if let planned = task.plannedDate {
            memory.leave(taskID: task.id, plannedDate: planned)
            saveMemory(memory.encoded())
        }
        remove(task)
    }

    public var canUndo: Bool { lastPostponed != nil }

    /// Puts the last rescheduled task back where it was.
    public func undoLastPostpone() {
        guard let last = lastPostponed else { return }
        guard run({ try store.setPlannedDate(last.task, last.previous) }) else { return }
        lastPostponed = nil
    }

    /// Erases what was left as it is (used with the other erasing setting; harmless otherwise).
    public func clearMemory() {
        memory = DayEndMemory()
        saveMemory(nil)
    }

    private func remove(_ task: TaskItem) {
        pending.removeAll { $0 === task }
        layout = DayEndRules.layout(count: pending.count)
    }

    private func run(_ work: () throws -> Void) -> Bool {
        do {
            try work()
            return true
        } catch {
            saveFailed = true
            return false
        }
    }
}
