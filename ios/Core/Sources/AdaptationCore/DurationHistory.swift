import Foundation
import SwiftData
import TaskCore

/// What was measured for one finished task. Light and erasable; stays on the device (no synchronisation).
/// A new entity: adding it to the container is a lightweight migration, no existing model changes.
@Model
public final class DurationRecord {
    @Attribute(.unique) public var id: UUID
    /// The task it was measured on (nil once forgotten).
    public var taskID: UUID?
    /// Raw value of the task's domain: the "kind of task" durations are learned for.
    public var categoryRaw: String
    public var estimatedMinutes: Int
    public var actualMinutes: Int
    /// Raw value of `TaskFeeling`. Nil = the question was skipped.
    public var feelingRaw: String?
    public var date: Date

    public var feeling: TaskFeeling? {
        get { feelingRaw.flatMap(TaskFeeling.init(rawValue:)) }
        set { feelingRaw = newValue?.rawValue }
    }

    public init(
        id: UUID = UUID(), taskID: UUID?, categoryRaw: String, estimatedMinutes: Int, actualMinutes: Int, date: Date
    ) {
        self.id = id
        self.taskID = taskID
        self.categoryRaw = categoryRaw
        self.estimatedMinutes = estimatedMinutes
        self.actualMinutes = actualMinutes
        self.feelingRaw = nil
        self.date = date
    }
}

public enum AdaptationError: Error, Equatable, Sendable {
    case invalidDuration
}

/// Reads and writes the duration history on the device. Nothing leaves the device.
@MainActor
public final class DurationHistoryStore {
    let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
    }

    /// Longest actual duration kept (one day): a forgotten timer must not distort what is learned.
    public static let maxActualMinutes = 24 * 60

    /// Keeps what the timer measured for a finished task.
    @discardableResult
    public func record(taskID: UUID?, category: TaskDomain, estimatedMinutes: Int, actualMinutes: Int) throws -> DurationRecord {
        guard TaskValidation.isValidDuration(estimatedMinutes),
              (1...Self.maxActualMinutes).contains(actualMinutes) else { throw AdaptationError.invalidDuration }
        let record = DurationRecord(
            taskID: taskID, categoryRaw: category.rawValue, estimatedMinutes: estimatedMinutes,
            actualMinutes: actualMinutes, date: now())
        context.insert(record)
        try context.save()
        return record
    }

    /// The answer to "Easier / As planned / Harder". Nil clears it.
    public func setFeeling(_ record: DurationRecord, _ feeling: TaskFeeling?) throws {
        record.feeling = feeling
        try context.save()
    }

    public func record(id: UUID) throws -> DurationRecord? {
        let descriptor = FetchDescriptor<DurationRecord>(predicate: #Predicate<DurationRecord> { $0.id == id })
        return try context.fetch(descriptor).first
    }

    /// Observations of a kind of task, from the oldest to the newest.
    public func observations(for category: TaskDomain) throws -> [DurationObservation] {
        let raw = category.rawValue
        let descriptor = FetchDescriptor<DurationRecord>(
            predicate: #Predicate<DurationRecord> { $0.categoryRaw == raw },
            sortBy: [SortDescriptor(\.date)])
        return try context.fetch(descriptor).map {
            DurationObservation(estimatedMinutes: $0.estimatedMinutes, actualMinutes: $0.actualMinutes)
        }
    }

    /// What can be proposed for a task of this kind and estimate (nil: not enough history or no real gap).
    public func proposal(for category: TaskDomain, estimatedMinutes: Int) -> LearnedDuration? {
        guard let list = try? observations(for: category) else { return nil }
        return DurationLearning.proposal(forEstimated: estimatedMinutes, observations: list)
    }

    public func count() throws -> Int {
        try context.fetchCount(FetchDescriptor<DurationRecord>())
    }

    /// "Erase what the app learned about my durations": every record goes, nothing else is touched.
    public func clearAll() throws {
        for record in try context.fetch(FetchDescriptor<DurationRecord>()) { context.delete(record) }
        try context.save()
    }
}
