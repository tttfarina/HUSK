import Foundation

/// The closed list of things the assistant understands. Nothing here deletes or sends anything.
/// Raw values are the ids of the intent bank (`Banks/intents.json`): never rename them.
public enum IntentKind: String, CaseIterable, Codable, Sendable {
    case addTask
    case addShopping
    case brainDump
    case prioritize
    case planDay
    case createPlan
    case startTimer
    case postponeUnfinished
    case findNote
    case openArchives
    /// "I'm tired": quick action, the app proposes to lighten the day (see AdaptationCore).
    case feelTired
    /// "I'm short on time".
    case shortOnTime
    /// "Something came up".
    case unexpected
}

/// The three quick actions of the day (spec adaptation-quotidienne.md). The intention only names the action: what is
/// proposed (and nothing is written before the person approves) is built by AdaptationCore.
public enum QuickActionKind: String, CaseIterable, Codable, Sendable {
    case tired
    case shortOnTime
    case unexpected

    public init(_ kind: IntentKind) {
        switch kind {
        case .feelTired: self = .tired
        case .shortOnTime: self = .shortOnTime
        default: self = .unexpected
        }
    }

    /// The intention that leads to this quick action.
    public var intentKind: IntentKind {
        switch self {
        case .tired: return .feelTired
        case .shortOnTime: return .shortOnTime
        case .unexpected: return .unexpected
        }
    }
}

/// A day named in a request. Weekdays use `Calendar` numbering (1 = Sunday ... 7 = Saturday).
public enum DayReference: Equatable, Hashable, Codable, Sendable {
    case today
    case tomorrow
    case dayAfterTomorrow
    /// The next such weekday, strictly after today.
    case weekday(Int)

    /// The date meant, from an injected "now". Today keeps `now` itself (like the existing "plan for today");
    /// the other days are at the start of the day.
    public func date(from now: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: now)
        switch self {
        case .today:
            return now
        case .tomorrow:
            return calendar.date(byAdding: .day, value: 1, to: start) ?? now
        case .dayAfterTomorrow:
            return calendar.date(byAdding: .day, value: 2, to: start) ?? now
        case .weekday(let target):
            let current = calendar.component(.weekday, from: start)
            var delta = (target - current + 7) % 7
            if delta == 0 { delta = 7 }
            return calendar.date(byAdding: .day, value: delta, to: start) ?? now
        }
    }
}

/// One article of a shopping request.
public struct ShoppingEntry: Equatable, Hashable, Codable, Sendable {
    public var name: String
    public var quantity: String?

    public init(name: String, quantity: String? = nil) {
        self.name = name
        self.quantity = quantity
    }
}

/// What was read in the request. Every field is optional: a missing one is asked for on the card.
public struct IntentParameters: Equatable, Codable, Sendable {
    /// Title of the task, goal of the plan.
    public var title: String?
    /// Articles to buy.
    public var items: [ShoppingEntry]
    /// Duration, in minutes.
    public var minutes: Int?
    public var day: DayReference?
    /// What to look for in the notes.
    public var query: String?
    /// The family of the plan bank (PlanCore) found for a goal, when known.
    public var planFamilyID: String?

    public init(
        title: String? = nil, items: [ShoppingEntry] = [], minutes: Int? = nil,
        day: DayReference? = nil, query: String? = nil, planFamilyID: String? = nil
    ) {
        self.title = title
        self.items = items
        self.minutes = minutes
        self.day = day
        self.query = query
        self.planFamilyID = planFamilyID
    }
}

/// An intention with the parameters read from the text.
public struct ResolvedIntent: Equatable, Codable, Sendable {
    public var kind: IntentKind
    public var parameters: IntentParameters

    public init(kind: IntentKind, parameters: IntentParameters = IntentParameters()) {
        self.kind = kind
        self.parameters = parameters
    }
}

/// One answer of a closed question: a label (key of the String Catalog) and what it leads to.
public struct ClarificationOption: Equatable, Sendable {
    public enum Choice: Equatable, Sendable {
        case intent(ResolvedIntent)
        /// Keep the text as a simple note.
        case note(String)
        /// Keep the text as a simple task.
        case task(String)
    }

    public let labelKey: String
    public let choice: Choice

    public init(labelKey: String, choice: Choice) {
        self.labelKey = labelKey
        self.choice = choice
    }
}

/// A closed question asked when the request fits several intentions. Two to four answers, never free text.
public struct Clarification: Equatable, Sendable {
    public let questionKey: String
    public let options: [ClarificationOption]

    public init(questionKey: String, options: [ClarificationOption]) {
        self.questionKey = questionKey
        self.options = options
    }
}

/// The request was not understood: the text can still be kept as a note or a task.
public struct NotUnderstood: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case unknown
        case tooLong
        case noWords
    }

    public let text: String
    public let reason: Reason
    /// What can be offered. Empty only when the text can be neither a note nor a task.
    public let canBeTask: Bool
    public let canBeNote: Bool

    /// The two ways to keep the text, as closed answers (task first, then note).
    public var options: [ClarificationOption] {
        var result: [ClarificationOption] = []
        if canBeTask { result.append(ClarificationOption(labelKey: "assistant.option.task", choice: .task(text))) }
        if canBeNote { result.append(ClarificationOption(labelKey: "assistant.option.note", choice: .note(text))) }
        return result
    }
}

/// What the resolver decides. Pure value: no identifier, no date, so the same text always gives the same result.
public enum IntentResolution: Equatable, Sendable {
    /// Blank text.
    case empty
    case intent(ResolvedIntent)
    case clarification(Clarification)
    case notUnderstood(NotUnderstood)
    /// "How do you work?" / "Are you an AI?": answered with the fixed honest sentence.
    case aboutAssistant
}
