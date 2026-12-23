import Foundation
import OnboardingCore

/// A text of the guided bank, in French and English.
struct GuidedText: Decodable, Equatable, Sendable {
    let fr: String
    let en: String

    func text(_ language: OnboardingLanguage) -> String { language == .fr ? fr : en }
}

/// One suggested answer. What is typed freely is compared with its label and its words.
struct GuidedOption: Decodable, Equatable, Sendable {
    let id: String
    let label: GuidedText
    let words: [String]
    /// Words of the first sentence that already give this answer: the question is then not asked.
    let known: [String]?
    /// A number typed by the person falls in this option when it is in `min...max`.
    let min: Int?
    let max: Int?
    /// The number this option stands for ("1 h" = 60).
    let value: Int?
}

struct GuidedQuestion: Decodable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable { case date, choice, count, minutes, text }

    let id: String
    let kind: Kind
    let text: GuidedText
    let options: [GuidedOption]
    /// Words that, after a number in the first sentence, answer a `count` ("15 people").
    let units: [String]?
    /// False: only read in the first sentence, never asked.
    let ask: Bool?
}

/// A task of a topic. `condition`: answers that keep it ("unknown" = skipped, "given" = any answer).
struct GuidedTask: Decodable, Equatable, Sendable {
    enum Moment: Equatable, Sendable {
        /// Days from the event, negative before it.
        case days(Int)
        /// Tomorrow, whatever the date of the event.
        case start
        /// Half way to the event.
        case middle
    }

    let title: GuidedText
    /// 0: the time the person said they have.
    let minutes: Int
    let moment: Moment
    let condition: [String: [String]]

    private enum CodingKeys: String, CodingKey {
        case title, minutes
        case moment = "at"
        case condition = "if"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(GuidedText.self, forKey: .title)
        minutes = try c.decode(Int.self, forKey: .minutes)
        condition = try c.decodeIfPresent([String: [String]].self, forKey: .condition) ?? [:]
        if let days = try? c.decode(Int.self, forKey: .moment) {
            moment = .days(days)
        } else {
            switch try c.decode(String.self, forKey: .moment) {
            case "start": moment = .start
            case "middle": moment = .middle
            default:
                throw DecodingError.dataCorruptedError(forKey: .moment, in: c, debugDescription: "unknown moment")
            }
        }
    }
}

/// Repeated sessions, for a goal that takes time (sport, revision, learning).
struct GuidedSessions: Decodable, Equatable, Sendable {
    let title: GuidedText
    /// When what the title needs is not known.
    let fallback: GuidedText
}

struct GuidedTopic: Decodable, Equatable, Sendable {
    let id: String
    let words: [String]
    /// Expressions that look like the topic but are something else ("my evening", "birthday present").
    let not: [String]
    /// Expressions that start the topic on their own, without a planning verb ("I'm moving").
    let triggers: [String]
    let opening: GuidedText
    let closing: GuidedText
    let questions: [GuidedQuestion]
    let tasks: [GuidedTask]
    let sessions: GuidedSessions?
}

/// The guided conversations (`Banks/guided.json`): what to ask for a party, a trip, an exam..., and the tasks that
/// follow from the answers. Fixed content in French and English: no network, no AI.
public struct GuidedBank: Decodable, Sendable {
    public static let genericID = "generic"

    let verbs: [String]
    let blockers: [String]
    let cancel: [String]
    let unknown: [String]
    let skip: GuidedText
    let retry: GuidedText
    let cancelled: GuidedText
    let topics: [GuidedTopic]

    public static func loadBundled() throws -> GuidedBank {
        guard let url = Bundle.module.url(forResource: "Banks", withExtension: nil)?
            .appendingPathComponent("guided.json"), let data = try? Data(contentsOf: url) else {
            throw IntentBankError.resourceMissing
        }
        do { return try JSONDecoder().decode(GuidedBank.self, from: data) } catch { throw IntentBankError.invalidJSON }
    }

    func topic(id: String) -> GuidedTopic? { topics.first { $0.id == id } }

    /// The topic a text talks about: the first one named in it.
    func topic(in text: String) -> GuidedTopic? {
        let words = GuidedWords(text)
        var best: (topic: GuidedTopic, position: Int)?
        for topic in topics where !words.containsAny(topic.not) {
            guard let position = words.firstPosition(of: topic.words + topic.triggers) else { continue }
            if position < (best?.position ?? Int.max) { best = (topic: topic, position: position) }
        }
        return best?.topic
    }

    /// The topic when the sentence clearly asks to organise it ("organise a party", "I'm moving"). A sentence that
    /// only names it ("call Paul about the party", "add: birthday cake") is left to the other rules.
    func requestedTopic(in text: String) -> GuidedTopic? {
        let words = GuidedWords(text)
        if let first = words.keys.first, GuidedWords(first).containsAny(blockers) { return nil }
        // Sport or learning have no date: "plan some sport" is read as a goal by the other rules.
        guard let topic = topic(in: text), topic.questions.contains(where: { $0.kind == .date }) else { return nil }
        if words.containsAny(topic.triggers) { return topic }
        guard let verb = words.firstPosition(of: verbs), verb < 6,
              let named = words.firstPosition(of: topic.words) else { return nil }
        // "Organise a big party", not "prepare the suitcases of the whole family for the trip".
        return (1...4).contains(named - verb) ? topic : nil
    }
}

/// The folded words of a text, to look for expressions in it (accents, case, plurals and small typos do not matter).
struct GuidedWords {
    let words: [String]
    let keys: [String]

    init(_ text: String) {
        let tokens = IntentText(text).tokens
        words = tokens.map(\.word)
        keys = tokens.map(\.key)
    }

    func position(of phrase: String) -> Int? {
        let wanted = IntentText.keys(of: phrase, light: [], dropLight: false)
        guard !wanted.isEmpty, wanted.count <= keys.count else { return nil }
        for start in 0...(keys.count - wanted.count) {
            var isHere = true
            for offset in wanted.indices where !IntentText.keysMatch(keys[start + offset], wanted[offset]) {
                isHere = false
                break
            }
            if isHere { return start }
        }
        return nil
    }

    func firstPosition(of phrases: [String]) -> Int? { phrases.compactMap { position(of: $0) }.min() }
    func containsAny(_ phrases: [String]) -> Bool { firstPosition(of: phrases) != nil }

    private static let numbers: [String: Int] = [
        "un": 1, "une": 1, "one": 1, "deux": 2, "two": 2, "trois": 3, "three": 3, "quatre": 4, "four": 4,
        "cinq": 5, "five": 5, "six": 6, "sept": 7, "seven": 7, "huit": 8, "eight": 8, "neuf": 9, "nine": 9,
        "dix": 10, "ten": 10, "dizaine": 10, "douze": 12, "twelve": 12, "douzaine": 12, "dozen": 12, "quinze": 15,
        "quinzaine": 15, "fifteen": 15, "vingt": 20, "vingtaine": 20, "twenty": 20, "trente": 30, "trentaine": 30,
        "thirty": 30, "quarante": 40, "quarantaine": 40, "forty": 40, "cinquante": 50, "cinquantaine": 50,
        "fifty": 50, "centaine": 100, "hundred": 100
    ]

    func number(at index: Int) -> Int? {
        guard words.indices.contains(index) else { return nil }
        if let value = Int(words[index]), (0...9_999).contains(value) { return value }
        return Self.numbers[words[index]]
    }

    /// The largest number of the text ("10 or 15" gives 15).
    var largestNumber: Int? { words.indices.compactMap { number(at: $0) }.max() }

    /// A length of time in minutes: "45 min", "1h30", "2 heures", "une demi-heure", or a bare number of minutes.
    var minutes: Int? {
        if containsAny(["demi heure", "half an hour", "half hour"]) { return 30 }
        if containsAny(["quart d heure", "quarter of an hour"]) { return 15 }
        let hours: Set<String> = ["h", "heure", "heures", "hour", "hours", "hr", "hrs"]
        let units: Set<String> = ["min", "mins", "mn", "minute", "minutes"]
        for index in words.indices {
            if let value = number(at: index) {
                guard index + 1 < words.count else { return value >= 5 ? value : nil }
                let next = words[index + 1]
                if units.contains(next) { return value }
                if hours.contains(next) {
                    let extra = number(at: index + 2) ?? 0
                    return value * 60 + (extra < 60 ? extra : 0)
                }
            }
            // "45min", "1h", "1h30".
            let word = words[index]
            let digits = word.prefix { $0.isNumber }
            guard !digits.isEmpty, let value = Int(digits), value < 1_000 else { continue }
            let rest = word.dropFirst(digits.count)
            if units.contains(String(rest)) { return value }
            if rest.first == "h" {
                let tail = String(rest.dropFirst())
                if tail.isEmpty { return value * 60 }
                if let extra = Int(tail), extra < 60 { return value * 60 + extra }
            }
        }
        return nil
    }
}
