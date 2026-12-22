import Foundation
import SwiftData

public enum PlanState: String, Codable, Sendable {
    case active
    case paused
    /// "Delete this plan" was used: future blocks are gone, done ones stay. The record is kept as history.
    case removed
    case completed
}

/// A plan stored on the device: the goal, what was chosen and answered, and the program that was created.
/// Everything except the id and the goal is optional or has a default, so adding or changing fields
/// later is a lightweight migration. The tasks it created carry its `id` in `TaskItem.planID`.
@Model
public final class PlanRecord {
    @Attribute(.unique) public var id: UUID
    public var goalText: String
    public var familyID: String?
    public var templateID: String?
    public var bankVersion: Int?
    /// "fr" or "en": the language the task titles were written in.
    public var languageRaw: String?
    public var stateRaw: String?
    public var startDayISO: String?
    public var endDayISO: String?
    /// JSON of `[String]`.
    public var proposalIDsJSON: String?
    /// JSON of `PlanAnswers`.
    public var answersJSON: String?
    /// JSON of `Program` (as created, with start times).
    public var programJSON: String?
    /// While paused: the day it was paused (ISO) and the keys of the occurrences removed from the planner (JSON `[String]`).
    public var pausedOnISO: String?
    public var pausedKeysJSON: String?
    public var createdAt: Date?
    public var modifiedAt: Date?

    public init(id: UUID = UUID(), goalText: String, createdAt: Date = Date()) {
        self.id = id
        self.goalText = goalText
        self.familyID = nil
        self.templateID = nil
        self.bankVersion = nil
        self.languageRaw = nil
        self.stateRaw = PlanState.active.rawValue
        self.startDayISO = nil
        self.endDayISO = nil
        self.proposalIDsJSON = nil
        self.answersJSON = nil
        self.programJSON = nil
        self.pausedOnISO = nil
        self.pausedKeysJSON = nil
        self.createdAt = createdAt
        self.modifiedAt = createdAt
    }

    public var state: PlanState {
        get { stateRaw.flatMap(PlanState.init(rawValue:)) ?? .active }
        set { stateRaw = newValue.rawValue }
    }

    public var startDay: CalendarDay? { startDayISO.flatMap(CalendarDay.init(iso:)) }
    public var endDay: CalendarDay? { endDayISO.flatMap(CalendarDay.init(iso:)) }
    public var pausedOn: CalendarDay? { pausedOnISO.flatMap(CalendarDay.init(iso:)) }

    public var proposalIDs: [String] {
        get { Self.decode([String].self, proposalIDsJSON) ?? [] }
        set { proposalIDsJSON = Self.encode(newValue) }
    }

    public var answers: PlanAnswers {
        get { Self.decode(PlanAnswers.self, answersJSON) ?? PlanAnswers() }
        set { answersJSON = Self.encode(newValue) }
    }

    public var program: Program? {
        get { Self.decode(Program.self, programJSON) }
        set { programJSON = newValue.flatMap { Self.encode($0) } }
    }

    public var pausedKeys: [String] {
        get { Self.decode([String].self, pausedKeysJSON) ?? [] }
        set { pausedKeysJSON = Self.encode(newValue) }
    }

    static func encode<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)).flatMap { String(data: $0, encoding: .utf8) }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ json: String?) -> T? {
        guard let data = json?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
