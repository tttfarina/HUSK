import Foundation

// The contract of `POST /v1/assistant/turn`, as the app reads and writes it.
// Source of truth: backend/src/contract/assistant.ts and docs/api/openapi.yaml. The same numbers are used on both
// sides. The app never trusts the answer: it is decoded strictly (an unknown field, an unknown action type or a wrong
// type refuses the whole answer) and then checked against these bounds. A refused answer means a local answer.

/// Bounds of the contract (same values as the backend).
public enum OnlineLimits {
    public static let schemaVersion = 1

    // What the app sends.
    public static let maxMessageChars = 1000
    public static let maxItemsSent = 5
    public static let maxItemTitleSent = 60
    public static let maxHistorySent = 12
    public static let maxHistoryTextSent = 300

    // What the app accepts.
    public static let maxTitle = 80
    public static let maxReply = 600
    public static let maxActions = 8
    public static let maxSubtasks = 12
    public static let maxMilestones = 12
    public static let maxShoppingItems = 20
    public static let maxShoppingName = 60
    public static let maxNote = 300
    public static let maxReason = 120
    public static let maxChoices = 4
    public static let minChoices = 2
    public static let maxQuestion = 200
    public static let maxChoiceLabel = 40
    public static let minMinutes = 5
    public static let maxMinutes = 480
    /// Dates from today to this many days later.
    public static let windowDays = 730
    /// A milestone may fall at most this many days after the event (thanks, review).
    public static let maxAfterEventDays = 14
    public static let maxNewTasksTotal = 40
    /// Load of one day, in minutes, counting what the answer adds.
    public static let maxMinutesPerDay = 600
}

/// A day without a time zone ("2026-12-22"), as the contract writes it.
public struct CivilDate: Equatable, Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1,
              day <= Self.daysIn(month: month, year: year) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// "YYYY-MM-DD", strictly. Nil for anything else (no spaces, no time, no impossible day).
    public init?(iso: String) {
        let bytes = Array(iso.utf8)
        guard bytes.count == 10, bytes[4] == 0x2D, bytes[7] == 0x2D else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            var value = 0
            for index in range {
                let byte = bytes[index]
                guard byte >= 0x30, byte <= 0x39 else { return nil }
                value = value * 10 + Int(byte - 0x30)
            }
            return value
        }
        guard let y = number(0..<4), let m = number(5..<7), let d = number(8..<10) else { return nil }
        self.init(year: y, month: m, day: d)
    }

    /// The civil date of an instant in a calendar (its time zone decides the day).
    public init(date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = parts.year ?? 1970
        self.month = parts.month ?? 1
        self.day = parts.day ?? 1
    }

    public var iso: String {
        String(format: "%04ld-%02ld-%02ld", year, month, day)
    }

    /// The start of that day in the calendar.
    public func startOfDay(calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: day))
            .map { calendar.startOfDay(for: $0) }
    }

    /// Days from `other` to this day (negative when before). Computed on the civil calendar: no time zone, no DST.
    public func days(since other: CivilDate) -> Int {
        Self.dayNumber(self) - Self.dayNumber(other)
    }

    public static func < (a: CivilDate, b: CivilDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// Days since 0000-03-01 (the usual "days from civil" computation).
    private static func dayNumber(_ date: CivilDate) -> Int {
        let y = date.month <= 2 ? date.year - 1 : date.year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (date.month + 9) % 12
        let doy = (153 * mp + 2) / 5 + date.day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe
    }
}

/// "HH:MM" as minutes since midnight.
public enum ClockText {
    public static func minutes(from text: String) -> Int? {
        let bytes = Array(text.utf8)
        guard bytes.count == 5, bytes[2] == 0x3A else { return nil }
        func digit(_ index: Int) -> Int? {
            let byte = bytes[index]
            return byte >= 0x30 && byte <= 0x39 ? Int(byte - 0x30) : nil
        }
        guard let h1 = digit(0), let h2 = digit(1), let m1 = digit(3), let m2 = digit(4) else { return nil }
        let hours = h1 * 10 + h2
        let minutes = m1 * 10 + m2
        guard hours <= 23, minutes <= 59 else { return nil }
        return hours * 60 + minutes
    }

    public static func text(fromMinutes minutes: Int) -> String {
        let clamped = min(max(minutes, 0), 1439)
        return String(format: "%02ld:%02ld", clamped / 60, clamped % 60)
    }
}

// MARK: - Request

/// The body of a turn. Only what the contract allows: nothing else can be added, the type has no other field.
public struct TurnRequest: Encodable, Equatable, Sendable {
    public struct Item: Encodable, Equatable, Sendable {
        public enum Kind: String, Encodable, Sendable { case task, event }
        public let ref: String
        public let kind: Kind
        public let title: String
        public let date: String?
        public let startTime: String?
        public let durationMinutes: Int?
        public let done: Bool

        enum CodingKeys: String, CodingKey {
            case ref, kind, title, date, done
            case startTime = "start_time"
            case durationMinutes = "duration_minutes"
        }
    }

    public struct Context: Encodable, Equatable, Sendable {
        public let today: String
        public let localTime: String
        public let timezone: String
        public let language: String
        public let tone: String
        public let items: [Item]?

        enum CodingKeys: String, CodingKey {
            case today, timezone, language, tone, items
            case localTime = "local_time"
        }
    }

    public struct HistoryTurn: Encodable, Equatable, Sendable {
        public enum Role: String, Encodable, Sendable { case user, assistant }
        public let role: Role
        public let text: String
    }

    public let schemaVersion: Int
    public let message: String
    public let context: Context
    public let history: [HistoryTurn]?

    enum CodingKeys: String, CodingKey {
        case message, context, history
        case schemaVersion = "schema_version"
    }
}

// MARK: - Response

/// What the contract makes of a turn: a sentence, up to eight actions or one closed question, and a few counters.
public struct OnlineTurnResponse: Equatable, Sendable {
    public struct Meta: Equatable, Sendable {
        public let requestID: String?
        /// Online calls left today for this installation, when the server says.
        public let quotaRemaining: Int?
        public let droppedContextItems: Int?
        /// The server answered by itself (a greeting): no model was called.
        public let local: Bool?
        /// What the server decided about the request (contract 1.2, optional: nil when the server does not say, or says
        /// a value this version does not know). `outOfScope`: `reply` is a fixed sentence of the server.
        public let scope: OnlineScope?
        /// Why the request is outside the domain; only read when `scope` is `outOfScope`.
        public let outOfScopeKind: OutOfScopeKind?

        public init(
            requestID: String?, quotaRemaining: Int?, droppedContextItems: Int?, local: Bool?,
            scope: OnlineScope? = nil, outOfScopeKind: OutOfScopeKind? = nil
        ) {
            self.requestID = requestID
            self.quotaRemaining = quotaRemaining
            self.droppedContextItems = droppedContextItems
            self.local = local
            self.scope = scope
            self.outOfScopeKind = outOfScopeKind
        }
    }

    public let reply: String
    public let actions: [OnlineAction]
    public let clarification: OnlineClarification?
    public let meta: Meta
}

public struct OnlineClarification: Equatable, Sendable {
    public struct Choice: Equatable, Sendable {
        public let id: String
        public let label: String
    }

    public let question: String
    public let choices: [Choice]
}

public struct OnlineSubtask: Equatable, Sendable {
    public let title: String
    public let durationMinutes: Int
}

public struct OnlineMilestone: Equatable, Sendable {
    public let title: String
    public let date: String
    public let durationMinutes: Int
    public let subtasks: [OnlineSubtask]
}

/// The closed list of actions the server may propose. Nothing here writes anything: each one becomes a card.
public enum OnlineAction: Equatable, Sendable {
    case createTask(id: String?, title: String, date: String?, startTime: String?, durationMinutes: Int)
    case createSubtasks(id: String?, parentRef: String, subtasks: [OnlineSubtask])
    case createEventPlan(
        id: String?, title: String, eventKind: String, eventDate: String, eventStartTime: String?,
        milestones: [OnlineMilestone])
    case schedule(id: String?, ref: String, date: String, startTime: String?, durationMinutes: Int?)
    case reschedule(id: String?, ref: String, newDate: String, newStartTime: String?, reason: String)
    case addShopping(id: String?, names: [String])
    case addNote(id: String?, text: String)
}

/// Why an answer was refused. Carries no text of the answer (privacy): only the name of the rule.
public enum OnlineContractError: Error, Equatable, Sendable {
    case malformed
    case unsupportedVersion
    case outOfBounds(String)
}

// MARK: Strict decoding

private struct AnyKey: CodingKey {
    let stringValue: String
    let intValue: Int? = nil
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
    init(_ name: String) { self.stringValue = name }
}

/// A keyed container that refuses any key outside `allowed`.
private func strictContainer(_ decoder: Decoder, allowed: Set<String>) throws -> KeyedDecodingContainer<AnyKey> {
    let container = try decoder.container(keyedBy: AnyKey.self)
    for key in container.allKeys where !allowed.contains(key.stringValue) {
        throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "unknown field")
    }
    return container
}

extension KeyedDecodingContainer where K == AnyKey {
    fileprivate func value<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try decode(type, forKey: AnyKey(name))
    }

    fileprivate func optional<T: Decodable>(_ type: T.Type, _ name: String) throws -> T? {
        try decodeIfPresent(type, forKey: AnyKey(name))
    }
}

private struct WireSubtask: Decodable {
    let value: OnlineSubtask
    init(from decoder: Decoder) throws {
        let c = try strictContainer(decoder, allowed: ["title", "duration_minutes"])
        value = OnlineSubtask(title: try c.value(String.self, "title"), durationMinutes: try c.value(Int.self, "duration_minutes"))
    }
}

private struct WireMilestone: Decodable {
    let value: OnlineMilestone
    init(from decoder: Decoder) throws {
        let c = try strictContainer(decoder, allowed: ["title", "date", "duration_minutes", "subtasks"])
        let subtasks = try c.optional([WireSubtask].self, "subtasks") ?? []
        value = OnlineMilestone(
            title: try c.value(String.self, "title"), date: try c.value(String.self, "date"),
            durationMinutes: try c.value(Int.self, "duration_minutes"), subtasks: subtasks.map(\.value))
    }
}

private struct WireAction: Decodable {
    let value: OnlineAction

    init(from decoder: Decoder) throws {
        // The type decides which fields are allowed.
        let type = try decoder.container(keyedBy: AnyKey.self).value(String.self, "type")
        switch type {
        case "create_task":
            let c = try strictContainer(decoder, allowed: ["type", "id", "title", "date", "start_time", "duration_minutes"])
            value = .createTask(
                id: try c.optional(String.self, "id"), title: try c.value(String.self, "title"),
                date: try c.optional(String.self, "date"), startTime: try c.optional(String.self, "start_time"),
                durationMinutes: try c.value(Int.self, "duration_minutes"))
        case "create_subtasks":
            let c = try strictContainer(decoder, allowed: ["type", "id", "parent_ref", "subtasks"])
            value = .createSubtasks(
                id: try c.optional(String.self, "id"), parentRef: try c.value(String.self, "parent_ref"),
                subtasks: try c.value([WireSubtask].self, "subtasks").map(\.value))
        case "create_event_plan":
            let c = try strictContainer(
                decoder,
                allowed: ["type", "id", "title", "event_kind", "event_date", "event_start_time", "milestones"])
            value = .createEventPlan(
                id: try c.optional(String.self, "id"), title: try c.value(String.self, "title"),
                eventKind: try c.value(String.self, "event_kind"), eventDate: try c.value(String.self, "event_date"),
                eventStartTime: try c.optional(String.self, "event_start_time"),
                milestones: try c.value([WireMilestone].self, "milestones").map(\.value))
        case "schedule":
            let c = try strictContainer(decoder, allowed: ["type", "id", "ref", "date", "start_time", "duration_minutes"])
            value = .schedule(
                id: try c.optional(String.self, "id"), ref: try c.value(String.self, "ref"),
                date: try c.value(String.self, "date"), startTime: try c.optional(String.self, "start_time"),
                durationMinutes: try c.optional(Int.self, "duration_minutes"))
        case "reschedule":
            let c = try strictContainer(decoder, allowed: ["type", "id", "ref", "new_date", "new_start_time", "reason"])
            value = .reschedule(
                id: try c.optional(String.self, "id"), ref: try c.value(String.self, "ref"),
                newDate: try c.value(String.self, "new_date"), newStartTime: try c.optional(String.self, "new_start_time"),
                reason: try c.value(String.self, "reason"))
        case "add_shopping":
            let c = try strictContainer(decoder, allowed: ["type", "id", "items"])
            value = .addShopping(
                id: try c.optional(String.self, "id"), names: try c.value([WireName].self, "items").map(\.name))
        case "add_note":
            let c = try strictContainer(decoder, allowed: ["type", "id", "text"])
            value = .addNote(id: try c.optional(String.self, "id"), text: try c.value(String.self, "text"))
        default:
            // An action type the app does not know is never guessed at.
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "unknown action"))
        }
    }
}

private struct WireName: Decodable {
    let name: String
    init(from decoder: Decoder) throws {
        name = try strictContainer(decoder, allowed: ["name"]).value(String.self, "name")
    }
}

private struct WireChoice: Decodable {
    let value: OnlineClarification.Choice
    init(from decoder: Decoder) throws {
        let c = try strictContainer(decoder, allowed: ["id", "label"])
        value = .init(id: try c.value(String.self, "id"), label: try c.value(String.self, "label"))
    }
}

private struct WireClarification: Decodable {
    let value: OnlineClarification
    init(from decoder: Decoder) throws {
        let c = try strictContainer(decoder, allowed: ["question", "choices"])
        value = OnlineClarification(
            question: try c.value(String.self, "question"),
            choices: try c.value([WireChoice].self, "choices").map(\.value))
    }
}

private struct WireMeta: Decodable {
    let requestID: String?
    let quotaRemaining: Int?
    let droppedContextItems: Int?
    let local: Bool?
    /// Raw words: an unknown or malformed value is ignored (the field is optional and may grow), never an error.
    let scope: String?
    let outOfScopeKind: String?

    enum CodingKeys: String, CodingKey {
        case requestID = "request_id"
        case quotaRemaining = "quota_remaining"
        case droppedContextItems = "dropped_context_items"
        case local
        case scope
        case outOfScopeKind = "out_of_scope_kind"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requestID = try c.decodeIfPresent(String.self, forKey: .requestID)
        quotaRemaining = try c.decodeIfPresent(Int.self, forKey: .quotaRemaining)
        droppedContextItems = try c.decodeIfPresent(Int.self, forKey: .droppedContextItems)
        local = try c.decodeIfPresent(Bool.self, forKey: .local)
        let rawScope = try? c.decodeIfPresent(String.self, forKey: .scope)
        let rawKind = try? c.decodeIfPresent(String.self, forKey: .outOfScopeKind)
        scope = rawScope
        outOfScopeKind = rawKind
    }
}

private struct WireTurn: Decodable {
    let schemaVersion: Int
    let reply: String
    let actions: [OnlineAction]
    let clarification: OnlineClarification?
    let meta: OnlineTurnResponse.Meta

    init(from decoder: Decoder) throws {
        let c = try strictContainer(decoder, allowed: ["schema_version", "reply", "actions", "clarification", "meta"])
        schemaVersion = try c.value(Int.self, "schema_version")
        reply = try c.value(String.self, "reply")
        actions = try c.value([WireAction].self, "actions").map(\.value)
        clarification = try c.optional(WireClarification.self, "clarification")?.value
        // The counters of `meta` may grow: unknown fields there are ignored, the ones used are checked.
        let meta = try c.value(WireMeta.self, "meta")
        self.meta = .init(
            requestID: meta.requestID, quotaRemaining: meta.quotaRemaining,
            droppedContextItems: meta.droppedContextItems, local: meta.local,
            scope: meta.scope.flatMap(OnlineScope.init(rawValue:)),
            // A category this version does not know is "other": still a refusal, never a failure.
            outOfScopeKind: meta.outOfScopeKind.map { OutOfScopeKind(rawValue: $0) ?? .other })
    }
}

extension OnlineTurnResponse {
    /// Decodes and checks an answer. Throws `OnlineContractError`: the whole answer is refused on the first problem.
    public static func decode(_ data: Data) throws -> OnlineTurnResponse {
        let wire: WireTurn
        do {
            wire = try JSONDecoder().decode(WireTurn.self, from: data)
        } catch {
            throw OnlineContractError.malformed
        }
        guard wire.schemaVersion == OnlineLimits.schemaVersion else { throw OnlineContractError.unsupportedVersion }
        let response = OnlineTurnResponse(
            reply: wire.reply, actions: wire.actions, clarification: wire.clarification, meta: wire.meta)
        try OnlineContractValidator.validate(response)
        return response
    }
}

// MARK: Bounds

/// The rules of the contract that a JSON decoder cannot express: lengths, ranges, formats, exclusivity.
public enum OnlineContractValidator {
    public static func validate(_ response: OnlineTurnResponse) throws {
        try text(response.reply, max: OnlineLimits.maxReply, "reply")
        guard response.actions.count <= OnlineLimits.maxActions else { throw OnlineContractError.outOfBounds("actions") }
        if let clarification = response.clarification {
            // A question comes first: no action at the same time.
            guard response.actions.isEmpty else { throw OnlineContractError.outOfBounds("clarification.exclusive") }
            try text(clarification.question, max: OnlineLimits.maxQuestion, "clarification.question")
            let count = clarification.choices.count
            guard (OnlineLimits.minChoices...OnlineLimits.maxChoices).contains(count) else {
                throw OnlineContractError.outOfBounds("clarification.choices")
            }
            var ids = Set<String>()
            for choice in clarification.choices {
                guard isChoiceID(choice.id), ids.insert(choice.id).inserted else {
                    throw OnlineContractError.outOfBounds("clarification.id")
                }
                try text(choice.label, max: OnlineLimits.maxChoiceLabel, "clarification.label")
            }
        }
        if let remaining = response.meta.quotaRemaining, remaining < 0 { throw OnlineContractError.outOfBounds("meta.quota") }
        var actionIDs = Set<String>()
        for action in response.actions { try validate(action, ids: &actionIDs) }
    }

    private static func validate(_ action: OnlineAction, ids: inout Set<String>) throws {
        func register(_ id: String?) throws {
            guard let id else { return }
            guard isActionID(id), ids.insert(id).inserted else { throw OnlineContractError.outOfBounds("action.id") }
        }
        switch action {
        case let .createTask(id, title, date, startTime, minutes):
            try register(id)
            try text(title, max: OnlineLimits.maxTitle, "title")
            try optionalDate(date)
            try optionalClock(startTime)
            try duration(minutes)
        case let .createSubtasks(id, parentRef, subtasks):
            try register(id)
            guard isRef(parentRef) else { throw OnlineContractError.outOfBounds("parent_ref") }
            try validate(subtasks, minimum: 1)
        case let .createEventPlan(id, title, kind, eventDate, eventStart, milestones):
            try register(id)
            try text(title, max: OnlineLimits.maxTitle, "title")
            guard eventKinds.contains(kind) else { throw OnlineContractError.outOfBounds("event_kind") }
            guard CivilDate(iso: eventDate) != nil else { throw OnlineContractError.outOfBounds("event_date") }
            try optionalClock(eventStart)
            guard (1...OnlineLimits.maxMilestones).contains(milestones.count) else {
                throw OnlineContractError.outOfBounds("milestones")
            }
            for milestone in milestones {
                try text(milestone.title, max: OnlineLimits.maxTitle, "milestone.title")
                guard CivilDate(iso: milestone.date) != nil else { throw OnlineContractError.outOfBounds("milestone.date") }
                try duration(milestone.durationMinutes)
                try validate(milestone.subtasks, minimum: 0)
            }
        case let .schedule(id, ref, date, startTime, minutes):
            try register(id)
            guard isRef(ref) else { throw OnlineContractError.outOfBounds("ref") }
            guard CivilDate(iso: date) != nil else { throw OnlineContractError.outOfBounds("date") }
            try optionalClock(startTime)
            if let minutes { try duration(minutes) }
        case let .reschedule(id, ref, newDate, newStart, reason):
            try register(id)
            guard isRef(ref) else { throw OnlineContractError.outOfBounds("ref") }
            guard CivilDate(iso: newDate) != nil else { throw OnlineContractError.outOfBounds("new_date") }
            try optionalClock(newStart)
            try text(reason, max: OnlineLimits.maxReason, "reason")
        case let .addShopping(id, names):
            try register(id)
            guard (1...OnlineLimits.maxShoppingItems).contains(names.count) else {
                throw OnlineContractError.outOfBounds("items")
            }
            for name in names { try text(name, max: OnlineLimits.maxShoppingName, "items.name") }
        case let .addNote(id, noteText):
            try register(id)
            try text(noteText, max: OnlineLimits.maxNote, "text")
        }
    }

    private static func validate(_ subtasks: [OnlineSubtask], minimum: Int) throws {
        guard (minimum...OnlineLimits.maxSubtasks).contains(subtasks.count) else {
            throw OnlineContractError.outOfBounds("subtasks")
        }
        for subtask in subtasks {
            try text(subtask.title, max: OnlineLimits.maxTitle, "subtask.title")
            try duration(subtask.durationMinutes)
        }
    }

    private static func text(_ value: String, max: Int, _ field: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, value.count <= max else { throw OnlineContractError.outOfBounds(field) }
    }

    private static func duration(_ minutes: Int) throws {
        guard (OnlineLimits.minMinutes...OnlineLimits.maxMinutes).contains(minutes) else {
            throw OnlineContractError.outOfBounds("duration_minutes")
        }
    }

    private static func optionalDate(_ value: String?) throws {
        if let value, CivilDate(iso: value) == nil { throw OnlineContractError.outOfBounds("date") }
    }

    private static func optionalClock(_ value: String?) throws {
        if let value, ClockText.minutes(from: value) == nil { throw OnlineContractError.outOfBounds("time") }
    }

    static let eventKinds: Set<String> = [
        "moving", "birthday", "trip", "race", "appointment", "party", "exam", "work", "other"
    ]

    /// `^[A-Za-z0-9_-]{1,24}$`
    static func isRef(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard (1...24).contains(bytes.count) else { return false }
        return bytes.allSatisfy { isAlphanumeric($0) || $0 == 0x5F || $0 == 0x2D }
    }

    /// `^[a-z][a-z0-9_]{0,15}$`
    static func isActionID(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard (1...16).contains(bytes.count), let first = bytes.first, first >= 0x61, first <= 0x7A else { return false }
        return bytes.allSatisfy { ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x5F }
    }

    /// `^[a-z0-9_]{1,16}$`
    static func isChoiceID(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        guard (1...16).contains(bytes.count) else { return false }
        return bytes.allSatisfy { ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x5F }
    }

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }
}
