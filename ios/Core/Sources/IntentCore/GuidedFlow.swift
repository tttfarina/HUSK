import Foundation
import OnboardingCore
import TaskCore

/// A project the assistant prepares by talking: a few basic questions, one at a time, in the conversation, then tasks
/// that follow from the answers. What the first sentence already says is not asked again ("a party at my place").
///
/// A pure value: the clock and the calendar are given, nothing is written. It lives in `ConversationContext`.
public struct GuidedFlow: Sendable {
    /// Sessions proposed at once, over the first two weeks: enough to start, never a wall of cards.
    static let maxSessions = 6
    static let sessionWindowDays = 14
    static let maxGoalLength = 80

    enum Answer: Equatable, Sendable {
        case date(Date)
        case option(String, value: Int?)
        case number(Int)
        case text(String)
        case unknown
    }

    public enum Step: Equatable, Sendable {
        /// The next question (or the tasks) can be shown.
        case advanced
        /// The sentence does not answer the question.
        case unclear
        case cancelled
    }

    let bank: GuidedBank
    let topic: GuidedTopic
    let language: OnboardingLanguage
    private(set) var answers: [String: Answer] = [:]
    /// The current question was already asked twice.
    public private(set) var hasRetried = false

    // MARK: Start

    /// Nil when the sentence does not ask to organise something the bank knows.
    public static func requested(
        by text: String, bank: GuidedBank, language: OnboardingLanguage, now: Date, calendar: Calendar
    ) -> GuidedFlow? {
        guard let topic = bank.requestedTopic(in: text) else { return nil }
        return GuidedFlow(bank: bank, topic: topic, text: text, goal: nil, language: language, now: now, calendar: calendar)
    }

    /// A goal understood as a plan by the other rules. `goal` nil: the first question asks for it.
    public static func forGoal(
        _ goal: String?, text: String, bank: GuidedBank, language: OnboardingLanguage, now: Date, calendar: Calendar
    ) -> GuidedFlow? {
        guard let topic = bank.topic(in: goal ?? text) ?? bank.topic(id: GuidedBank.genericID) else { return nil }
        return GuidedFlow(bank: bank, topic: topic, text: text, goal: goal, language: language, now: now, calendar: calendar)
    }

    private init(
        bank: GuidedBank, topic: GuidedTopic, text: String, goal: String?, language: OnboardingLanguage, now: Date,
        calendar: Calendar
    ) {
        self.bank = bank
        self.topic = topic
        self.language = language
        if let goal = Self.clean(goal) { answers["goal"] = .text(goal) }
        for question in topic.questions {
            if let known = Self.known(question, in: text, now: now, calendar: calendar) { answers[question.id] = known }
        }
    }

    private static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let title = IntentText.trimmedTitle(TaskValidation.collapsingWhitespace(text))
        guard let first = title.first else { return nil }
        return String((String(first).uppercased() + title.dropFirst()).prefix(maxGoalLength))
    }

    /// What the first sentence already says about a question.
    private static func known(_ question: GuidedQuestion, in text: String, now: Date, calendar: Calendar) -> Answer? {
        let words = GuidedWords(text)
        switch question.kind {
        case .date:
            return GuidedDate.parse(text, now: now, calendar: calendar, isAnswer: false).map { .date($0) }
        case .count:
            guard let units = question.units else { return nil }
            for index in words.words.indices {
                guard let number = words.number(at: index) else { continue }
                // "15 people", "une vingtaine d'amis".
                let following = words.words[(index + 1)...].prefix(2).joined(separator: " ")
                if GuidedWords(following).containsAny(units) { return numbered(number, question) }
            }
            return nil
        case .choice:
            return question.options.first { words.containsAny($0.known ?? []) }.map { .option($0.id, value: $0.value) }
        case .minutes, .text:
            return nil
        }
    }

    private static func numbered(_ number: Int, _ question: GuidedQuestion) -> Answer {
        let option = question.options.first { option in
            if let value = option.value { return value == number }
            return number >= (option.min ?? 0) && number <= (option.max ?? Int.max)
        }
        return option.map { .option($0.id, value: number) } ?? .number(number)
    }

    // MARK: Questions

    var question: GuidedQuestion? {
        topic.questions.first { $0.ask != false && answers[$0.id] == nil }
    }

    /// Everything needed is known: the tasks can be shown.
    public var isReady: Bool { question == nil }

    public var opening: String { topic.opening.text(language) }
    public var closing: String { topic.closing.text(language) }
    public var retryText: String { bank.retry.text(language) }
    public var cancelledText: String { bank.cancelled.text(language) }
    public var questionText: String? { question?.text.text(language) }

    /// The answers to tap: each is a sentence the person could have typed. The last one skips the question.
    public var suggestions: [String] {
        // Without a goal there is nothing to prepare: that question cannot be skipped.
        guard let question, question.id != "goal" else { return [] }
        return question.options.map { $0.label.text(language) } + [bank.skip.text(language)]
    }

    public mutating func answer(_ text: String, now: Date, calendar: Calendar) -> Step {
        guard let question else { return .advanced }
        let words = GuidedWords(text)
        if words.keys.count <= 4, words.containsAny(bank.cancel) { return .cancelled }
        if let first = words.words.first, bank.blockers.contains(first), question.id != "first" { return .unclear }
        guard let value = read(text, words, question, now: now, calendar: calendar) else { return .unclear }
        if question.id == "goal", value == .unknown { return .cancelled }
        hasRetried = false
        // "What do you want to organise?" - "A party": the questions become the ones of a party.
        if question.id == "goal", case .text(let goal) = value, let known = bank.topic(in: goal) {
            self = GuidedFlow(
                bank: bank, topic: known, text: goal, goal: goal, language: language, now: now, calendar: calendar)
            return .advanced
        }
        answers[question.id] = value
        return .advanced
    }

    public mutating func markRetried() { hasRetried = true }

    /// Goes on without the answer: the tasks do with what is known.
    public mutating func skip() {
        guard let question else { return }
        hasRetried = false
        answers[question.id] = .unknown
    }

    private func read(
        _ text: String, _ words: GuidedWords, _ question: GuidedQuestion, now: Date, calendar: Calendar
    ) -> Answer? {
        // A tapped answer, or the same words typed.
        if let option = question.options.first(where: { matches($0, words) }), question.kind != .date {
            return .option(option.id, value: option.value)
        }
        let isUnknown = words.keys.count <= 6 && (words.containsAny(bank.unknown) || words.containsAny([bank.skip.text(language)]))
        switch question.kind {
        case .date:
            if let date = GuidedDate.parse(text, now: now, calendar: calendar, isAnswer: true) { return .date(date) }
        case .choice:
            if let option = question.options.first(where: { words.containsAny($0.words) }) {
                return .option(option.id, value: option.value)
            }
        case .count:
            if let option = question.options.first(where: { words.containsAny($0.words) }) {
                return .option(option.id, value: option.value)
            }
            if let number = words.largestNumber, number > 0 { return Self.numbered(number, question) }
        case .minutes:
            if let minutes = words.minutes, TaskLimits.validMinutes.contains(minutes) { return .number(minutes) }
        case .text:
            if !isUnknown, let value = Self.clean(text) { return .text(value) }
        }
        return isUnknown ? .unknown : nil
    }

    private func matches(_ option: GuidedOption, _ words: GuidedWords) -> Bool {
        [option.label.fr, option.label.en].contains { GuidedWords($0).keys == words.keys }
    }

    // MARK: Tasks

    /// The cards, in the order of the days. Tasks whose ideal day is already past are put on today.
    func cards(now: Date, calendar: Calendar, makeID: () -> UUID) -> [ActionCard] {
        let today = calendar.startOfDay(for: now)
        let tomorrow = day(1, after: today, calendar)
        var event: Date?
        if case .date(let date)? = answers["when"] { event = date }

        var drafts: [(title: String, minutes: Int, day: Date?)] = []
        for task in topic.tasks where applies(task) {
            guard let title = filled(task.title) else { continue }
            var date: Date?
            switch task.moment {
            case .start:
                date = event.map { Swift.min($0, tomorrow) } ?? tomorrow
            case .days(let offset):
                date = event.map { Swift.max(today, day(offset, after: $0, calendar)) }
            case .middle:
                guard let event else {
                    date = day(3, after: today, calendar)
                    break
                }
                let days = calendar.dateComponents([.day], from: today, to: event).day ?? 0
                // Too close: starting and finishing is enough.
                guard days >= 4 else { continue }
                date = day(days / 2, after: today, calendar)
            }
            drafts.append((title: title, minutes: task.minutes == 0 ? sessionMinutes : task.minutes, day: date))
        }
        drafts += sessions(from: tomorrow, until: event, calendar)

        // The day first; the order of the bank for the tasks of a same day (or without a day).
        let sorted = drafts.enumerated().sorted { a, b in
            let (first, second) = (a.element.day ?? .distantPast, b.element.day ?? .distantPast)
            return first == second ? a.offset < b.offset : first < second
        }
        return sorted.map { entry in
            ActionCard(
                id: makeID(), kind: .createTask, title: entry.element.title, minutes: entry.element.minutes,
                exactDay: entry.element.day)
        }
    }

    private func day(_ count: Int, after date: Date, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: count, to: date) ?? date
    }

    private func sessions(
        from first: Date, until event: Date?, _ calendar: Calendar
    ) -> [(title: String, minutes: Int, day: Date?)] {
        guard let sessions = topic.sessions else { return [] }
        let title = filled(sessions.title) ?? sessions.fallback.text(language)
        let perWeek = Swift.min(7, Swift.max(1, number("frequency") ?? 2))
        var result: [(title: String, minutes: Int, day: Date?)] = []
        for index in 0..<Self.maxSessions {
            let offset = index * 7 / perWeek
            let date = day(offset, after: first, calendar)
            guard offset < Self.sessionWindowDays else { break }
            if let event, date >= event { break }
            result.append((title: title, minutes: sessionMinutes, day: date))
        }
        return result
    }

    private var sessionMinutes: Int {
        let minutes = number("minutes") ?? 30
        return TaskLimits.validMinutes.contains(minutes) ? minutes : 30
    }

    private func number(_ id: String) -> Int? {
        switch answers[id] {
        case .number(let value): return value
        case .option(_, let value): return value
        default: return nil
        }
    }

    private func applies(_ task: GuidedTask) -> Bool {
        task.condition.allSatisfy { id, accepted in
            switch answers[id] {
            case .option(let option, _): return accepted.contains(option) || accepted.contains("given")
            case .none, .unknown: return accepted.contains("unknown")
            case .date, .number, .text: return accepted.contains("given")
            }
        }
    }

    /// A title with what the person said in it. Nil when something it needs is not known.
    private func filled(_ template: GuidedText) -> String? {
        var title = template.text(language)
        for id in ["goal", "subject", "rooms", "first"] where title.contains("{\(id)}") {
            guard case .text(let value)? = answers[id] else { return nil }
            title = title.replacingOccurrences(of: "{\(id)}", with: value)
        }
        return title
    }
}
