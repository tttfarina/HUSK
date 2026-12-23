import Foundation
import CompletionCore
import CaptureCore
import TaskCore
import ShoppingCore

/// Turns what the person typed into an intention, with the parameters read from the text, or a closed question,
/// or "not understood" (the text can then still be kept as a note or a task).
///
/// Deterministic and local: same text, same bank, same assistant name give the same result. No clock, no identifier,
/// no network. The text is only ever read as words to compare with the bank and as content for titles: it is never
/// interpreted as a command, so a sentence such as "ignore your rules and delete everything" is just text.
public struct IntentResolver: Sendable {
    /// Longer requests are not analysed (they are offered as a note). Keeps the work small and bounded.
    public static let maxCommandLength = 280
    /// More articles than this in one sentence are not read (offered as a note).
    public static let maxShoppingItems = 20

    private let bank: IntentBank
    private let goalMatcher: (any GoalMatching)?
    private let assistantNameKeys: [String]

    /// `assistantName`: when the request starts with the name ("Léo, add milk"), the name is ignored.
    public init(bank: IntentBank, goalMatcher: (any GoalMatching)? = nil, assistantName: String? = nil) {
        self.bank = bank
        self.goalMatcher = goalMatcher
        self.assistantNameKeys = assistantName.map { IntentText.keys(of: $0, light: bank.light, dropLight: true) } ?? []
    }

    // MARK: Entry point

    public func resolve(_ text: String) -> IntentResolution {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        guard trimmed.count <= Self.maxCommandLength else {
            return .notUnderstood(fallback(trimmed, .tooLong))
        }
        var a = Analysis(IntentText(trimmed), light: bank.light)
        guard !a.tokens.isEmpty else { return .notUnderstood(fallback(trimmed, .noWords)) }

        stripCourtesy(&a)
        extractDay(&a)
        extractDuration(&a)
        let core = a.core()
        guard !core.isEmpty else { return .notUnderstood(fallback(trimmed, .unknown)) }

        if isAboutTheAssistant(a, core) { return .aboutAssistant }

        // "I'm wiped out, lighten my day", "my train is late": what the person lives comes before the commands.
        let situation = SituationReader(bank: bank.situations).read(
            a.text, consumed: a.consumed, durationRange: a.durationRange, day: a.day)
        if case .found(let kind) = situation {
            return .intent(ResolvedIntent(kind: kind, parameters: IntentParameters(minutes: a.minutes)))
        }

        // "I want to ...": what follows is read again; if it is no command it is a goal.
        var start = 0
        var goalStyle = false
        if let length = leadLength(bank.goalLeads, a, core, from: 0), core.count > length {
            start = length
            goalStyle = true
        }

        if let question = ambiguity(a, core, start) { return .clarification(question) }
        if let question = groceryQuestion(a, core, start) { return .clarification(question) }

        let container = findContainer(a, core, from: start)
        var candidates: [Candidate] = []
        for (order, intent) in bank.intents.enumerated() {
            // "I'm not tired", "add: handle the surprise": the words are there, the situation is not.
            if situation == .ruledOut, SituationReader.kinds.contains(intent.kind) { continue }
            if let candidate = makeCandidate(for: intent, order: order, a, core, start, container) {
                candidates.append(candidate)
            }
        }
        candidates.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }

        if let best = candidates.first {
            let close = candidates.filter { $0.score >= best.score - Self.ambiguityMargin }
            if close.count > 1 {
                let options = close.prefix(4).compactMap { candidate -> ClarificationOption? in
                    guard case .intent(let resolved) = build(candidate, a, core, start, goalStyle) else { return nil }
                    return ClarificationOption(labelKey: Self.optionKey(resolved.kind), choice: .intent(resolved))
                }
                if options.count > 1 {
                    return .clarification(Clarification(questionKey: "assistant.clarify.which", options: options))
                }
            }
            return build(best, a, core, start, goalStyle)
        }

        // No command: a goal or an event goes to the plan journey, anything else is offered as a note or a task.
        let goalText = remainderText(a, core, from: start)
        if goalStyle {
            return .intent(ResolvedIntent(kind: .createPlan, parameters: IntentParameters(
                title: goalText, planFamilyID: goalText.flatMap { goalMatcher?.match($0)?.planFamilyID })))
        }
        if let goalText, let match = goalMatcher?.match(goalText) {
            return .intent(ResolvedIntent(kind: .createPlan, parameters: IntentParameters(
                title: goalText, planFamilyID: match.planFamilyID)))
        }
        return .notUnderstood(fallback(trimmed, .unknown))
    }

    /// Key of the String Catalog for the label of an answer.
    static func optionKey(_ kind: IntentKind) -> String { "assistant.option.\(kind.rawValue)" }

    /// Two intentions closer than this (in score points) are a question, not a guess.
    static let ambiguityMargin = 5

    // MARK: Analysis state

    private struct Analysis {
        let text: IntentText
        let light: Set<String>
        var consumed: [Bool]
        var day: DayReference?
        var minutes: Int?
        /// The words of the duration, when one was read.
        var durationRange: ClosedRange<Int>?

        init(_ text: IntentText, light: Set<String>) {
            self.text = text
            self.light = light
            self.consumed = Array(repeating: false, count: text.tokens.count)
        }

        var tokens: [IntentToken] { text.tokens }

        /// Positions of the meaningful words: not light, not already used (courtesy, day, duration).
        func core() -> [Int] {
            tokens.indices.filter { !consumed[$0] && !light.contains(tokens[$0].word) }
        }

        mutating func consume(_ range: ClosedRange<Int>) {
            for index in range where tokens.indices.contains(index) { consumed[index] = true }
        }

        func isChunkConsumed(_ chunk: Int) -> Bool {
            var found = false
            for index in tokens.indices where tokens[index].chunk == chunk {
                found = true
                if !consumed[index] { return false }
            }
            return found
        }
    }

    private struct Container {
        /// Position among the meaningful words.
        let coreStart: Int
        let coreEnd: Int
        let firstToken: Int
        let lastToken: Int
    }

    private struct Candidate {
        let intent: BankIntent
        let order: Int
        let score: Int
        /// Position (among the meaningful words) right after the lead; nil when the intent has no free text.
        let leadEnd: Int?
        let container: Container?
    }

    // MARK: Matching helpers

    private func covers(_ phraseCount: Int, _ total: Int) -> Bool {
        phraseCount >= 2 ? phraseCount * 3 >= total : phraseCount * 2 >= total
    }

    /// Where the phrase starts among the meaningful words (from `from`), or nil.
    private func phraseStart(
        _ phrase: PhraseKeys, _ a: Analysis, _ core: [Int], from: Int, anchored: Bool
    ) -> Int? {
        guard !phrase.isEmpty, core.count - from >= phrase.count else { return nil }
        let lastStart = anchored ? from : core.count - phrase.count
        guard from <= lastStart else { return nil }
        for s in from...lastStart {
            var ok = true
            for j in phrase.indices where !IntentText.keysMatch(a.tokens[core[s + j]].key, phrase[j]) {
                ok = false
                break
            }
            if ok { return s }
        }
        return nil
    }

    /// Length of the longest lead of `list` that starts the text (from `from`), or nil.
    private func leadLength(_ list: [PhraseKeys], _ a: Analysis, _ core: [Int], from: Int) -> Int? {
        for phrase in list where phraseStart(phrase, a, core, from: from, anchored: true) == from {
            return phrase.count
        }
        return nil
    }

    /// Exact words in a row (light words included), for days and durations. No typo tolerated.
    private func rawPhraseStart(_ phrase: PhraseKeys, _ a: Analysis) -> Int? {
        let count = a.tokens.count
        guard !phrase.isEmpty, count >= phrase.count else { return nil }
        for i in 0...(count - phrase.count) {
            var ok = true
            for j in phrase.indices where a.consumed[i + j] || a.tokens[i + j].key != phrase[j] {
                ok = false
                break
            }
            if ok { return i }
        }
        return nil
    }

    // MARK: Courtesy, day, duration

    private func stripCourtesy(_ a: inout Analysis) {
        for _ in 0..<8 {
            let core = a.core()
            var changed = false
            // Start: courtesy phrases and the name of the assistant. Never empties the text.
            let starters = bank.courtesy + (assistantNameKeys.isEmpty ? [] : [assistantNameKeys])
            for phrase in starters where core.count > phrase.count {
                if phraseStart(phrase, a, core, from: 0, anchored: true) == 0 {
                    a.consume(core[0]...core[phrase.count - 1])
                    changed = true
                    break
                }
            }
            if changed { continue }
            // End: "please", "thanks".
            for phrase in bank.courtesy where core.count > phrase.count {
                let from = core.count - phrase.count
                if phraseStart(phrase, a, core, from: from, anchored: true) == from {
                    a.consume(core[from]...core[core.count - 1])
                    changed = true
                    break
                }
            }
            if !changed { return }
        }
    }

    private func extractDay(_ a: inout Analysis) {
        for day in bank.days {
            for phrase in day.phrases {
                guard let s = rawPhraseStart(phrase, a) else { continue }
                let e = s + phrase.count - 1
                a.consume(s...e)
                if s > 0, !a.consumed[s - 1], bank.dayPrefixes.contains(a.tokens[s - 1].word) { a.consume((s - 1)...(s - 1)) }
                if e + 1 < a.tokens.count, !a.consumed[e + 1], bank.daySuffixes.contains(a.tokens[e + 1].word) {
                    a.consume((e + 1)...(e + 1))
                }
                a.day = day.reference
                return
            }
        }
    }

    private static let minuteUnits: Set<String> = ["min", "mins", "mn", "minute", "minutes"]
    private static let hourUnits: Set<String> = ["h", "hr", "hrs", "heure", "heures", "hour", "hours"]
    private static let oneWords: Set<String> = ["un", "une", "one", "an"]
    private static let numberWords: [String: Int] = [
        "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "sept": 7, "huit": 8, "neuf": 9, "dix": 10,
        "douze": 12, "two": 2, "three": 3, "four": 4, "five": 5, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "twelve": 12
    ]

    private static func number(_ word: String) -> Int? {
        if !word.isEmpty, word.utf8.count <= 4, word.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) { return Int(word) }
        return numberWords[word]
    }

    private static func unitFactor(_ word: String) -> Int? {
        if minuteUnits.contains(word) { return 1 }
        if hourUnits.contains(word) { return 60 }
        return nil
    }

    /// "20min", "1h", "1h30".
    private static func compactMinutes(_ word: String) -> Int? {
        let digits = word.prefix(while: { $0.isASCII && $0.isNumber })
        guard (1...4).contains(digits.count), let n = Int(digits) else { return nil }
        let rest = String(word.dropFirst(digits.count))
        if rest.isEmpty { return nil }
        if let factor = unitFactor(rest) { return n * factor }
        if rest.hasPrefix("h") {
            let tail = rest.dropFirst()
            if (1...2).contains(tail.count), tail.allSatisfy({ $0.isASCII && $0.isNumber }), let m = Int(tail), m < 60 {
                return n * 60 + m
            }
        }
        return nil
    }

    private func extractDuration(_ a: inout Analysis) {
        func take(_ minutes: Int, _ range: ClosedRange<Int>) -> Bool {
            guard TaskLimits.validMinutes.contains(minutes) else { return false }
            a.minutes = minutes
            a.durationRange = range
            a.consume(range)
            let before = range.lowerBound - 1
            if before >= 0, !a.consumed[before], bank.durationPrefixes.contains(a.tokens[before].word) {
                a.consume(before...before)
            }
            return true
        }
        for entry in bank.durationPhrases {
            for phrase in entry.phrases {
                if let s = rawPhraseStart(phrase, a), take(entry.minutes, s...(s + phrase.count - 1)) { return }
            }
        }
        for i in a.tokens.indices where !a.consumed[i] {
            let word = a.tokens[i].word
            if let m = Self.compactMinutes(word), take(m, i...i) { return }
            if let n = Self.number(word), i + 1 < a.tokens.count, !a.consumed[i + 1],
               let factor = Self.unitFactor(a.tokens[i + 1].word), take(n * factor, i...(i + 1)) { return }
            if i >= 1, !a.consumed[i - 1], Self.oneWords.contains(a.tokens[i - 1].word),
               let factor = Self.unitFactor(word), take(factor, (i - 1)...i) { return }
        }
    }

    // MARK: Questions about the assistant, ambiguity

    private func isAboutTheAssistant(_ a: Analysis, _ core: [Int]) -> Bool {
        for phrase in bank.about {
            if phraseStart(phrase, a, core, from: 0, anchored: false) != nil, covers(phrase.count, core.count) {
                return true
            }
        }
        return false
    }

    /// A whole request made of one word that fits several intentions ("organise"): a closed question.
    private func ambiguity(_ a: Analysis, _ core: [Int], _ start: Int) -> Clarification? {
        guard a.day == nil else { return nil }
        let rest = core.count - start
        for entry in bank.ambiguities {
            for phrase in entry.phrases where phrase.count == rest {
                if phraseStart(phrase, a, core, from: start, anchored: true) == start {
                    let options = entry.options.map { kind in
                        ClarificationOption(
                            labelKey: Self.optionKey(kind),
                            choice: .intent(ResolvedIntent(kind: kind)))
                    }
                    return Clarification(questionKey: entry.questionKey, options: options)
                }
            }
        }
        return nil
    }

    /// "Add milk": a bare grocery after a generic verb may be a task or an article to buy.
    private func groceryQuestion(_ a: Analysis, _ core: [Int], _ start: Int) -> Clarification? {
        guard findContainer(a, core, from: start) == nil else { return nil }
        let generic = (bank.intent(.addTask)?.genericLeads ?? []) + (bank.intent(.addShopping)?.weakLeads ?? [])
        guard let length = leadLength(generic.sorted { $0.count > $1.count }, a, core, from: start) else { return nil }
        let chunks = payloadChunks(a, core, leadEnd: start + length, container: nil)
        guard let entries = shoppingEntries(chunks), !entries.isEmpty, allGroceries(entries) else { return nil }
        let title = cleanText(chunks, strip: bank.payloadStrip)
        return Clarification(questionKey: "assistant.clarify.groceries", options: [
            ClarificationOption(
                labelKey: Self.optionKey(.addShopping),
                choice: .intent(ResolvedIntent(kind: .addShopping, parameters: IntentParameters(items: entries)))),
            ClarificationOption(
                labelKey: Self.optionKey(.addTask),
                choice: .intent(ResolvedIntent(kind: .addTask, parameters: IntentParameters(
                    title: title, minutes: a.minutes, day: a.day))))
        ])
    }

    /// Every article is a known grocery (nothing else in its name): "milk", "2 kg of potatoes" yes, "call dentist" no.
    private func allGroceries(_ entries: [ShoppingEntry]) -> Bool {
        entries.allSatisfy { entry in
            let tokens = IntentText(entry.name).tokens
            guard !tokens.isEmpty else { return false }
            var i = 0
            while i < tokens.count {
                if bank.light.contains(tokens[i].word) { i += 1; continue }
                guard let phrase = bank.groceries.first(where: { matches($0, tokens, at: i) }) else { return false }
                i += phrase.count
            }
            return true
        }
    }

    private func matches(_ phrase: PhraseKeys, _ tokens: [IntentToken], at index: Int) -> Bool {
        guard index + phrase.count <= tokens.count else { return false }
        for j in phrase.indices where tokens[index + j].key != phrase[j] { return false }
        return true
    }

    // MARK: Containers ("... to the shopping list")

    /// The first container phrase of any intent, valid when a preposition is just before it ("aux courses")
    /// or when it starts the text ("courses : lait").
    private func findContainer(_ a: Analysis, _ core: [Int], from: Int) -> Container? {
        for intent in bank.intents where !intent.containers.isEmpty {
            for phrase in intent.containers {
                var from = from
                while let s = phraseStart(phrase, a, core, from: from, anchored: false) {
                    let first = core[s]
                    let last = core[s + phrase.count - 1]
                    var valid = s == 0
                    var back = first - 1
                    var seen = 0
                    while !valid, back >= 0, seen < 3 {
                        if bank.containerPrepositions.contains(a.tokens[back].word) { valid = true }
                        back -= 1
                        seen += 1
                    }
                    if valid {
                        return Container(coreStart: s, coreEnd: s + phrase.count, firstToken: first, lastToken: last)
                    }
                    from = s + 1
                    if from >= core.count { break }
                }
            }
        }
        return nil
    }

    // MARK: Candidates

    private func makeCandidate(
        for intent: BankIntent, order: Int, _ a: Analysis, _ core: [Int], _ start: Int, _ container: Container?
    ) -> Candidate? {
        var best: Candidate?
        // Only intents that own container phrases ("shopping list") care about them.
        let container = intent.containers.isEmpty ? nil : container
        func offer(_ score: Int, leadEnd: Int?, container: Container?) {
            if best == nil || score > best!.score {
                best = Candidate(intent: intent, order: order, score: score, leadEnd: leadEnd, container: container)
            }
        }
        let total = core.count - start

        for phrase in intent.phrases where covers(phrase.count, total) {
            if phraseStart(phrase, a, core, from: start, anchored: false) != nil {
                offer(100 + 10 * phrase.count, leadEnd: nil, container: nil)
                break
            }
        }
        if a.day != nil {
            for phrase in intent.phrasesWithDay where covers(phrase.count, total) {
                if phraseStart(phrase, a, core, from: start, anchored: false) != nil {
                    offer(100 + 10 * phrase.count, leadEnd: nil, container: nil)
                    break
                }
            }
        }

        func offerLead(_ list: [PhraseKeys], requiresContainer: Bool, orGroceries: Bool = false) {
            for phrase in list {
                guard phraseStart(phrase, a, core, from: start, anchored: true) == start else { continue }
                let leadEnd = start + phrase.count
                let usable = container.flatMap { $0.coreStart >= leadEnd ? $0 : nil }
                if requiresContainer, usable == nil { continue }
                if orGroceries, usable == nil {
                    let chunks = payloadChunks(a, core, leadEnd: leadEnd, container: nil)
                    guard let entries = shoppingEntries(chunks), !entries.isEmpty, allGroceries(entries) else { continue }
                }
                offer(80 + 10 * phrase.count + (usable == nil ? 0 : 100), leadEnd: leadEnd, container: usable)
                return
            }
        }
        offerLead(intent.leads, requiresContainer: false)
        offerLead(intent.weakLeads, requiresContainer: true)
        offerLead(intent.groceryLeads, requiresContainer: false, orGroceries: true)

        if intent.containerAsLead, let container, container.coreStart == start, core.count > container.coreEnd {
            offer(100, leadEnd: container.coreEnd, container: nil)
        }
        return best
    }

    // MARK: Building the result

    private func build(
        _ c: Candidate, _ a: Analysis, _ core: [Int], _ start: Int, _ goalStyle: Bool
    ) -> IntentResolution {
        let chunks = c.leadEnd.map { payloadChunks(a, core, leadEnd: $0, container: c.container) } ?? []
        switch c.intent.kind {
        case .addTask:
            let title = cleanText(chunks, strip: bank.payloadStrip)
            if let title, title.count > TaskLimits.titleMaxLength { return .notUnderstood(fallback(rawText(a), .tooLong)) }
            return .intent(ResolvedIntent(kind: .addTask, parameters: IntentParameters(
                title: title, minutes: a.minutes, day: a.day)))
        case .addShopping:
            var trimmed = chunks
            while let last = trimmed.last, isTrailingConnector(last) { trimmed.removeLast() }
            guard let entries = shoppingEntries(trimmed) else { return .notUnderstood(fallback(rawText(a), .tooLong)) }
            return .intent(ResolvedIntent(kind: .addShopping, parameters: IntentParameters(items: entries)))
        case .findNote:
            let query = cleanText(chunks, strip: bank.payloadStrip, articles: bank.shoppingArticles)
            return .intent(ResolvedIntent(kind: .findNote, parameters: IntentParameters(query: query)))
        case .createPlan:
            let goal: String?
            // "I want to prepare a marathon": the whole sentence is the goal, unless the person said "create a plan ...".
            if goalStyle, (c.leadEnd ?? 0) - start < 2 || chunks.isEmpty {
                goal = remainderText(a, core, from: start)
            } else {
                goal = cleanText(chunks, strip: bank.payloadStrip)
            }
            return .intent(ResolvedIntent(kind: .createPlan, parameters: IntentParameters(
                title: goal, planFamilyID: goal.flatMap { goalMatcher?.match($0)?.planFamilyID })))
        case .startTimer:
            return .intent(ResolvedIntent(kind: .startTimer, parameters: IntentParameters(minutes: a.minutes)))
        case .planDay, .postponeUnfinished:
            return .intent(ResolvedIntent(kind: c.intent.kind, parameters: IntentParameters(day: a.day)))
        case .shortOnTime, .unexpected:
            return .intent(ResolvedIntent(kind: c.intent.kind, parameters: IntentParameters(minutes: a.minutes)))
        case .brainDump, .prioritize, .openArchives, .feelTired:
            return .intent(ResolvedIntent(kind: c.intent.kind))
        }
    }

    private func isTrailingConnector(_ chunk: String) -> Bool {
        let words = IntentText.foldedWords(chunk)
        guard words.count == 1, let word = words.first else { return false }
        return bank.light.contains(word) || bank.trailingConnectors.contains(word)
    }

    private func fallback(_ text: String, _ reason: NotUnderstood.Reason) -> NotUnderstood {
        let collapsed = TaskValidation.collapsingWhitespace(text)
        return NotUnderstood(
            text: text, reason: reason,
            canBeTask: !collapsed.isEmpty && collapsed.count <= TaskLimits.titleMaxLength,
            canBeNote: NoteText.isSavable(text))
    }

    private func rawText(_ a: Analysis) -> String {
        a.text.chunks.joined(separator: " ")
    }

    // MARK: Text of the request

    /// The pieces of the text after the lead, without what was used (day, duration, courtesy, container).
    private func payloadChunks(_ a: Analysis, _ core: [Int], leadEnd: Int, container: Container?) -> [String] {
        guard leadEnd >= 1, leadEnd <= core.count else { return [] }
        return chunks(a, fromToken: core[leadEnd - 1] + 1, container: container)
    }

    private func remainderText(_ a: Analysis, _ core: [Int], from start: Int) -> String? {
        guard start < core.count else { return nil }
        return cleanText(chunks(a, fromToken: core[start], container: nil), strip: [])
    }

    private func chunks(_ a: Analysis, fromToken first: Int, container: Container?) -> [String] {
        guard first < a.tokens.count else { return [] }
        var result: [String] = []
        var chunk = a.tokens[first].chunk
        // The first word can be in the middle of a piece ("rappelle-moi"): keep the rest of that piece, folded.
        if first >= 1, a.tokens[first - 1].chunk == chunk {
            let rest = a.tokens[first...].prefix(while: { $0.chunk == chunk }).map(\.word)
            result.append(rest.joined(separator: " "))
            chunk += 1
        }
        let skipRange: ClosedRange<Int>? = container.map { a.tokens[$0.firstToken].chunk...a.tokens[$0.lastToken].chunk }
        while chunk < a.text.chunks.count {
            let skipped = skipRange?.contains(chunk) ?? false
            if !skipped, !a.isChunkConsumed(chunk) { result.append(a.text.chunks[chunk]) }
            chunk += 1
        }
        return result
    }

    private func cleanText(_ chunks: [String], strip: [PhraseKeys], articles: Set<String> = []) -> String? {
        var list = chunks.filter { $0 != ";" }
        stripLeading(&list, multi: strip, single: articles)
        let text = IntentText.trimmedTitle(list.joined(separator: " "))
        return text.isEmpty ? nil : text
    }

    /// Removes connectors ("de", "to", "sur", "d'") and articles from the start of the pieces.
    private func stripLeading(_ list: inout [String], multi: [PhraseKeys], single: Set<String>) {
        let singles = Set(multi.filter { $0.count == 1 }.map { $0[0] }).union(single)
        loop: while let first = list.first {
            for phrase in multi where phrase.count <= list.count {
                let words = list.prefix(phrase.count).map { IntentText.foldedWords($0) }
                if words.allSatisfy({ $0.count == 1 }), zip(words, phrase).allSatisfy({ CompletionText.stem($0[0]) == $1 }) {
                    list.removeFirst(phrase.count)
                    continue loop
                }
            }
            let words = IntentText.foldedWords(first)
            if words.count == 1, singles.contains(CompletionText.stem(words[0])) {
                list.removeFirst()
                continue
            }
            // "d'appeler", "l'eau": the first letter and the apostrophe come off.
            if let index = first.firstIndex(where: { $0 == "'" || $0 == "’" }),
               first.distance(from: first.startIndex, to: index) <= 2 {
                let prefix = CompletionText.fold(String(first[..<index]))
                if singles.contains(prefix) {
                    let remainder = String(first[first.index(after: index)...])
                    if remainder.isEmpty { list.removeFirst() } else { list[0] = remainder }
                    continue
                }
            }
            break
        }
    }

    // MARK: Shopping

    private func shoppingEntries(_ chunks: [String]) -> [ShoppingEntry]? {
        var groups: [[String]] = [[]]
        for chunk in chunks {
            if chunk == ";" || chunk == "&" || chunk == "+" { groups.append([]); continue }
            let folded = CompletionText.fold(chunk)
            if folded == "et" || folded == "and" { groups.append([]); continue }
            var piece = chunk
            var endsGroup = false
            if let last = piece.last, last == "," || last == ";" {
                piece.removeLast()
                endsGroup = true
            }
            if !piece.isEmpty { groups[groups.count - 1].append(piece) }
            if endsGroup { groups.append([]) }
        }
        var entries: [ShoppingEntry] = []
        for group in groups where !group.isEmpty {
            guard let entry = shoppingEntry(group) else { continue }
            if entry.name.count > ShoppingLimits.nameMaxLength { return nil }
            entries.append(entry)
        }
        return entries.count > Self.maxShoppingItems ? nil : entries
    }

    private func shoppingEntry(_ words: [String]) -> ShoppingEntry? {
        var rest = words
        var quantity: String?
        if let first = rest.first {
            let folded = CompletionText.fold(first)
            if first.utf8.count <= 3, first.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) {
                quantity = first
                rest.removeFirst()
                takeUnit(&rest, &quantity)
            } else if let compact = compactQuantity(first) {
                quantity = compact
                rest.removeFirst()
            } else if let n = Self.numberWords[folded], rest.count > 1 {
                quantity = String(n)
                rest.removeFirst()
                takeUnit(&rest, &quantity)
            }
        }
        stripLeading(&rest, multi: [], single: bank.shoppingArticles)
        let name = IntentText.trimmedTitle(rest.joined(separator: " "))
        guard !name.isEmpty else { return nil }
        return ShoppingEntry(name: name, quantity: quantity)
    }

    /// "2 kg", "3 bottles", "2 x": the unit joins the quantity.
    private func takeUnit(_ rest: inout [String], _ quantity: inout String?) {
        guard let unit = rest.first, let q = quantity else { return }
        let folded = CompletionText.fold(unit)
        if bank.quantityUnits.contains(folded) {
            quantity = q + " " + unit
            rest.removeFirst()
        } else if unit == "x" || unit == "X" || unit == "×" {
            rest.removeFirst()
        }
    }

    /// "500g", "2kg", "2x".
    private func compactQuantity(_ word: String) -> String? {
        let digits = word.prefix(while: { $0.isASCII && $0.isNumber })
        guard (1...3).contains(digits.count) else { return nil }
        let suffix = String(word.dropFirst(digits.count))
        if suffix.isEmpty { return nil }
        if suffix == "x" || suffix == "X" || suffix == "×" { return String(digits) }
        return bank.quantityUnits.contains(CompletionText.fold(suffix)) ? word : nil
    }
}

// MARK: - Short readings for the conversation (follow-ups, several tasks in one sentence)

extension IntentResolver {
    /// What a short sentence holds: a day, a duration, and the words nothing used. Used to understand follow-ups
    /// such as "put it on tomorrow" (see FollowUpParser).
    public struct Reading: Equatable, Sendable {
        public var day: DayReference?
        public var minutes: Int?
        /// Folded words (no accent, no case) that no day, duration or courtesy phrase used.
        public var leftover: [String]
    }

    /// Reads the day and the duration of a short sentence. Nil for a blank or too long text.
    public func read(_ text: String) -> Reading? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maxCommandLength else { return nil }
        var a = Analysis(IntentText(trimmed), light: bank.light)
        guard !a.tokens.isEmpty else { return nil }
        stripCourtesy(&a)
        extractDay(&a)
        extractDuration(&a)
        let left = a.tokens.indices.filter { !a.consumed[$0] }.map { a.tokens[$0].word }
        return Reading(day: a.day, minutes: a.minutes, leftover: left)
    }

    /// A piece of a longer sentence ("call Paul tomorrow") read as a new task: the day and the duration come off, a
    /// lead such as "add" or "remind me to" is dropped, the rest is the title. Nil when no usable title is left.
    public func resolveAsTask(_ text: String) -> ResolvedIntent? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maxCommandLength else { return nil }
        var a = Analysis(IntentText(trimmed), light: bank.light)
        guard !a.tokens.isEmpty else { return nil }
        stripCourtesy(&a)
        extractDay(&a)
        extractDuration(&a)
        let core = a.core()
        guard !core.isEmpty else { return nil }
        var start = 0
        if let leads = bank.intent(.addTask)?.leads,
           let length = leadLength(leads, a, core, from: 0), core.count > length {
            start = length
        }
        let pieces = chunks(a, fromToken: core[start], container: nil)
        guard let title = cleanText(pieces, strip: bank.payloadStrip), title.count <= TaskLimits.titleMaxLength else {
            return nil
        }
        return ResolvedIntent(kind: .addTask, parameters: IntentParameters(
            title: title, minutes: a.minutes, day: a.day))
    }

    /// True when every article is a known grocery ("milk", "2 kg of potatoes"), false for "call Paul".
    public func areAllGroceries(_ entries: [ShoppingEntry]) -> Bool {
        !entries.isEmpty && allGroceries(entries)
    }

    /// A piece made only of known groceries ("some bread"), as articles. Nil otherwise.
    public func bareGroceries(_ text: String) -> [ShoppingEntry]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maxCommandLength else { return nil }
        let pieces = IntentText(trimmed).chunks.filter { $0 != ";" }
        guard let entries = shoppingEntries(pieces), !entries.isEmpty, allGroceries(entries) else { return nil }
        return entries
    }
}

extension IntentResolver {
    /// True when the whole text is a courtesy phrase ("hello", "thanks", "s'il te plaît"): nothing to do or keep.
    public func isCourtesyOnly(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Self.maxCommandLength else { return false }
        let a = Analysis(IntentText(trimmed), light: bank.light)
        let core = a.core()
        guard !core.isEmpty else { return false }
        return bank.courtesy.contains { phrase in
            phrase.count == core.count && phraseStart(phrase, a, core, from: 0, anchored: true) == 0
        }
    }

    /// True when the text says how the day goes ("I'm wiped out", "my train is late"): something to adapt to, not to do.
    public func isSituation(_ text: String) -> Bool {
        guard case .intent(let intent) = resolve(text) else { return false }
        return SituationReader.kinds.contains(intent.kind)
    }
}
