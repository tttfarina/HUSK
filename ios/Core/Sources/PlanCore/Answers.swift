import Foundation

/// An answer to a bank question. Dates are calendar days, times are minutes since midnight.
public enum AnswerValue: Codable, Hashable, Sendable {
    case day(CalendarDay)
    case number(Double)
    case choice(String)
    case multi([String])
    case time(Int)
    case range(start: Int, end: Int)
}

/// What the person answered so far, by question id. Stays on the device.
public struct PlanAnswers: Codable, Equatable, Sendable {
    public var values: [String: AnswerValue]
    /// "Skip this question": the default is used, and the question is not asked again by another proposal.
    public var skipped: Set<String>
    /// Answers taken from the profile (wake-up time, bedtime): never asked.
    public var known: Set<String>

    public init(values: [String: AnswerValue] = [:], skipped: Set<String> = [], known: Set<String> = []) {
        self.values = values
        self.skipped = skipped
        self.known = known
    }

    /// True when the question needs no more asking (answered, skipped, or known from the profile).
    public func isSettled(_ id: String) -> Bool {
        values[id] != nil || skipped.contains(id) || known.contains(id)
    }
}

// MARK: - Bounds

extension Question {
    /// The bank's own default (for a date: the rule, relative to `today`). Nil when there is none.
    public func bankDefault(today: CalendarDay) -> AnswerValue? {
        switch kind {
        case .date(let rule):
            switch rule {
            case .nextMonday: return .day(today.next(.mon))
            case .today: return .day(today)
            case .none: return nil
            }
        case .number(let spec): return .number(spec.defaultValue)
        case .choice(_, let id): return .choice(id)
        case .multiChoice(_, let ids): return .multi(ids)
        case .time(let spec): return .time(spec.defaultValue)
        case .timeRange(let spec): return .range(start: spec.defaultStart, end: spec.defaultEnd)
        }
    }

    /// The value brought back inside the bounds of the question (snapped to the step, unknown options dropped).
    /// Nil when the value is of another type or cannot be repaired.
    public func normalized(_ value: AnswerValue) -> AnswerValue? {
        switch (kind, value) {
        case (.date, .day):
            return value
        case (.number(let spec), .number(let raw)):
            guard raw.isFinite else { return nil }
            let clamped = Swift.min(Swift.max(raw, spec.min), spec.max)
            let steps = ((clamped - spec.min) / spec.step).rounded()
            return .number(Swift.min(Swift.max(spec.min + steps * spec.step, spec.min), spec.max))
        case (.choice(let options, _), .choice(let id)):
            return options.contains { $0.id == id } ? value : nil
        case (.multiChoice(let options, _), .multi(let ids)):
            let wanted = Set(ids)
            return .multi(options.map(\.id).filter { wanted.contains($0) })
        case (.time(let spec), .time(let minutes)):
            return .time(Self.snappedTime(minutes, min: spec.min, max: spec.max, step: spec.stepMinutes))
        case (.timeRange(let spec), .range(let start, let end)):
            let s = Swift.min(Swift.max(start, spec.min), spec.max)
            let e = Swift.min(Swift.max(end, spec.min), spec.max)
            return s < e ? .range(start: s, end: e) : nil
        default:
            return nil
        }
    }

    /// True when the value is already exactly within the bounds (used to check what an AI proposes).
    public func accepts(_ value: AnswerValue) -> Bool { normalized(value) == value }

    private static func snappedTime(_ minutes: Int, min lower: Int, max upper: Int, step: Int) -> Int {
        let clamped = Swift.min(Swift.max(minutes, lower), upper)
        let snapped = lower + Int((Double(clamped - lower) / Double(step)).rounded()) * step
        return Swift.min(Swift.max(snapped, lower), upper)
    }
}

// MARK: - Local defaults

/// Default values chosen by simple rules, always inside the bounds of the question.
/// Used by the local selector, and by the generator for a question that was not answered,
/// so that the preview matches what the person was shown.
public enum LocalDefaults {
    static let sportSessionsByLevel: [Int: Double] = [1: 2, 2: 3, 3: 4, 4: 4, 5: 5]
    static let sportMinutesByLevel: [Int: Double] = [1: 30, 2: 40, 3: 45, 4: 60, 5: 60]
    static let daysBySessionCount: [Int: [Weekday]] = [
        1: [.sat],
        2: [.tue, .sat],
        3: [.tue, .thu, .sat],
        4: [.mon, .tue, .thu, .sat],
        5: [.mon, .tue, .thu, .fri, .sat],
        6: [.mon, .tue, .wed, .thu, .fri, .sat]
    ]

    /// `answers` are the explicit answers so far (already inside their bounds).
    public static func value(
        for question: Question, familyID: String, answers: [String: AnswerValue], today: CalendarDay
    ) -> AnswerValue? {
        let isTraining = familyID == "sport_endurance"
        let level = answers["q.level"].flatMap(intValue) ?? 2
        var advised: AnswerValue?
        switch question.id {
        case "q.sessions_per_week" where isTraining:
            advised = sportSessionsByLevel[level].map { .number($0) }
        case "q.session_minutes" where isTraining:
            advised = sportMinutesByLevel[level].map { .number($0) }
        case "q.days" where isTraining || familyID == "study_exam":
            let fromLevel = Int(sportSessionsByLevel[level] ?? 3)
            let count = answers["q.sessions_per_week"].flatMap(intValue) ?? (isTraining ? fromLevel : 3)
            let days = daysBySessionCount[Swift.min(Swift.max(count, 1), 6)] ?? [.tue, .thu, .sat]
            advised = .multi(days.map(\.optionID))
        case "q.days" where familyID == "routine_morning":
            advised = .multi(Weekday.allCases.map(\.optionID))
        default:
            break
        }
        if let advised, let valid = question.normalized(advised) { return valid }
        return question.bankDefault(today: today)
    }

    static func intValue(_ value: AnswerValue) -> Int? {
        if case .number(let number) = value, number.isFinite { return Int(number.rounded()) }
        return nil
    }
}

// MARK: - Resolved answers

/// The answers as the generator reads them: explicit answer if any (repaired to its bounds),
/// else the local default. A missing, skipped or invalid answer never makes generation fail.
public struct ResolvedAnswers: Sendable {
    public let bank: Bank
    public let familyID: String
    public let today: CalendarDay
    private let explicitValues: [String: AnswerValue]

    public init(bank: Bank, familyID: String, answers: PlanAnswers, today: CalendarDay) {
        self.bank = bank
        self.familyID = familyID
        self.today = today
        var map: [String: AnswerValue] = [:]
        for (id, value) in answers.values {
            if let question = bank.question(id), let valid = question.normalized(value) { map[id] = valid }
        }
        self.explicitValues = map
    }

    /// What the person (or the profile) said, nothing else.
    public func explicit(_ id: String) -> AnswerValue? { explicitValues[id] }

    /// Explicit answer, else the local default.
    public func effective(_ id: String) -> AnswerValue? {
        if let value = explicitValues[id] { return value }
        guard let question = bank.question(id) else { return nil }
        return LocalDefaults.value(for: question, familyID: familyID, answers: explicitValues, today: today)
    }

    public func int(_ id: String) -> Int? { effective(id).flatMap(LocalDefaults.intValue) }

    public func day(_ id: String) -> CalendarDay? {
        if case .day(let value)? = effective(id) { return value }
        return nil
    }

    public func choice(_ id: String) -> String? {
        if case .choice(let value)? = effective(id) { return value }
        return nil
    }

    public func multi(_ id: String) -> [String] {
        if case .multi(let values)? = effective(id) { return values }
        return []
    }

    /// Minutes since midnight of a time question, explicit or default.
    public func time(_ id: String) -> Int? {
        if case .time(let value)? = effective(id) { return value }
        return nil
    }

    /// Same as `time`, but only when it was really given (profile or answer).
    public func explicitTime(_ id: String) -> Int? {
        if case .time(let value)? = explicitValues[id] { return value }
        return nil
    }

    /// Option label of a choice question, from the bank.
    public func optionLabel(question id: String, option: String) -> BankText? {
        bank.question(id)?.options.first { $0.id == option }?.label
    }
}
