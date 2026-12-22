import Foundation
import SwiftData

/// The saved counter. A new entity: adding it to the container is a lightweight migration and no existing model
/// changes. Every field is optional (nil = default), so a later addition never breaks an existing store.
@Model
public final class ProgressRecord {
    @Attribute(.unique) public var id: UUID
    public var energy: Int?
    public var activeDays: Int?
    public var tasksCompleted: Int?
    public var focusMinutes: Int?
    public var lastActiveDay: Date?
    public var highestStageRaw: Int?
    /// Raw value of `GrowingElement`. Nil = not chosen yet.
    public var elementRaw: String?
    /// Nil is read as "on".
    public var enabledFlag: Bool?
    /// Nil is read as "on".
    public var animatesGrowthFlag: Bool?

    public init(id: UUID = UUID()) {
        self.id = id
        self.energy = nil
        self.activeDays = nil
        self.tasksCompleted = nil
        self.focusMinutes = nil
        self.lastActiveDay = nil
        self.highestStageRaw = nil
        self.elementRaw = nil
        self.enabledFlag = nil
        self.animatesGrowthFlag = nil
    }

    /// The value type of this record.
    public var state: ProgressState {
        get {
            ProgressState(
                energy: energy ?? 0, activeDays: activeDays ?? 0, tasksCompleted: tasksCompleted ?? 0,
                focusMinutes: focusMinutes ?? 0, lastActiveDay: lastActiveDay,
                highestStage: highestStageRaw.flatMap(GrowthStage.init(rawValue:)) ?? .seed,
                element: elementRaw.flatMap(GrowingElement.init(rawValue:)),
                isEnabled: enabledFlag ?? true, animatesGrowth: animatesGrowthFlag ?? true)
        }
        set {
            energy = newValue.energy
            activeDays = newValue.activeDays
            tasksCompleted = newValue.tasksCompleted
            focusMinutes = newValue.focusMinutes
            lastActiveDay = newValue.lastActiveDay
            highestStageRaw = newValue.highestStage.rawValue
            elementRaw = newValue.element?.rawValue
            enabledFlag = newValue.isEnabled
            animatesGrowthFlag = newValue.animatesGrowth
        }
    }
}

/// Reads and writes the progress counter on the device. Nothing leaves the device.
@MainActor
public final class ProgressStore {
    private let context: ModelContext
    private let now: () -> Date
    private let calendar: Calendar

    public init(context: ModelContext, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.calendar = calendar
        self.now = now
    }

    /// The saved state, or an empty one when nothing was saved yet.
    public func state() throws -> ProgressState {
        try fetch()?.state ?? ProgressState()
    }

    /// Records one action done now. Returns what it changed.
    @discardableResult
    public func record(_ activity: ProgressActivity) throws -> ProgressUpdate {
        let record = try fetchOrCreate()
        var value = record.state
        let update = value.record(activity, on: now(), calendar: calendar)
        record.state = value
        try context.save()
        return update
    }

    public func chooseElement(_ element: GrowingElement) throws {
        try change { $0.element = element }
    }

    /// Turns the element and the counting on or off. Nothing already earned is removed.
    public func setEnabled(_ enabled: Bool) throws {
        try change { $0.isEnabled = enabled }
    }

    public func setAnimatesGrowth(_ animates: Bool) throws {
        try change { $0.animatesGrowth = animates }
    }

    /// "Erase my progress": the record goes, a fresh start comes back (the person's choice only).
    public func erase() throws {
        for record in try context.fetch(FetchDescriptor<ProgressRecord>()) { context.delete(record) }
        try context.save()
    }

    private func change(_ work: (inout ProgressState) -> Void) throws {
        let record = try fetchOrCreate()
        var value = record.state
        work(&value)
        record.state = value
        try context.save()
    }

    private func fetch() throws -> ProgressRecord? {
        try context.fetch(FetchDescriptor<ProgressRecord>()).first
    }

    private func fetchOrCreate() throws -> ProgressRecord {
        if let existing = try fetch() { return existing }
        let record = ProgressRecord()
        context.insert(record)
        return record
    }
}
