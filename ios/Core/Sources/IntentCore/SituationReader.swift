import Foundation
import CompletionCore

/// Recognises what the person says about their day in free words: tired, short on time, or something that changed
/// (a delay, a last-minute change, an emergency...). Those sentences lead to the quick actions, which propose to
/// adapt the day (nothing is written before the person approves).
///
/// Deterministic, like the rest of `IntentResolver`. It stays silent when the sentence also gives an explicit order
/// ("add ...", "call Paul"), is about someone to warn ("tell Paul I'm late"), is hypothetical ("if I'm late") or names
/// another day: the quick actions only adapt today.
struct SituationReader {
    enum Reading: Equatable {
        case found(IntentKind)
        /// The words are there, but the sentence says something else: the short phrases must not match either.
        case ruledOut
        case none
    }

    static let kinds: Set<IntentKind> = [.feelTired, .shortOnTime, .unexpected]

    let bank: BankSituations

    /// `consumed`: words already used by the courtesy, the day and the duration.
    func read(
        _ text: IntentText, consumed: [Bool], durationRange: ClosedRange<Int>?, day: DayReference?
    ) -> Reading {
        if let day, day != .today { return .ruledOut }

        let tokens = text.tokens
        let clauses = clauseStarts(text)
        let words = tokens.indices.filter { !consumed[$0] && tokens[$0].word != "n" && tokens[$0].word != "ne" }
        let bare = withoutFillers(words, tokens)

        // The time left is the most precise thing to know, then what happened, then the lack of time, then tiredness.
        var match: (kind: IntentKind, position: Int)?
        if let position = timeLeft(words, bare, tokens, durationRange) {
            match = (kind: .shortOnTime, position: position)
        }
        let lists: [(kind: IntentKind, phrases: [PhraseKeys])] = [
            (kind: .unexpected, phrases: bank.unexpected),
            (kind: .shortOnTime, phrases: bank.shortOnTime),
            (kind: .feelTired, phrases: bank.tired)
        ]
        for list in lists where match == nil {
            if let position = firstMatch(list.phrases, words, tokens) ?? firstMatch(list.phrases, bare, tokens) {
                match = (kind: list.kind, position: position)
            }
        }

        if givesAnOrder(words, tokens, clauses) { return .ruledOut }
        guard let match else {
            let isDenied = firstMatch(bank.denials, words, tokens) != nil || firstMatch(bank.denials, bare, tokens) != nil
            return isDenied ? .ruledOut : .none
        }
        if isReportedOrHypothetical(match.position, words, tokens, clauses) { return .ruledOut }
        return .found(match.kind)
    }

    // MARK: Phrases

    /// True when the phrase is at `offset` of `words` (positions of tokens).
    private func matches(_ phrase: PhraseKeys, at offset: Int, _ words: [Int], _ tokens: [IntentToken]) -> Bool {
        guard offset >= 0, offset + phrase.count <= words.count else { return false }
        for index in phrase.indices where !IntentText.keysMatch(tokens[words[offset + index]].key, phrase[index]) {
            return false
        }
        return true
    }

    /// Position (in the tokens) of the first phrase found.
    private func firstMatch(_ phrases: [PhraseKeys], _ words: [Int], _ tokens: [IntentToken]) -> Int? {
        for phrase in phrases {
            for offset in words.indices where matches(phrase, at: offset, words, tokens) { return words[offset] }
        }
        return nil
    }

    private func withoutFillers(_ words: [Int], _ tokens: [IntentToken]) -> [Int] {
        var result: [Int] = []
        var offset = 0
        while offset < words.count {
            if let filler = bank.fillers.first(where: { matches($0, at: offset, words, tokens) }) {
                offset += filler.count
            } else {
                result.append(words[offset])
                offset += 1
            }
        }
        return result
    }

    // MARK: Time left

    private static let articles: Set<String> = ["un", "une", "a", "an"]

    /// "Il me reste 2 h", "I have 2 hours left". Not "il me reste 30 min de lecture", which is a thing to do.
    private func timeLeft(
        _ words: [Int], _ bare: [Int], _ tokens: [IntentToken], _ range: ClosedRange<Int>?
    ) -> Int? {
        guard let range else { return nil }
        let after = words.filter { $0 > range.upperBound }
        if bank.timeLeftAfter.contains(where: { matches($0, at: 0, after, tokens) }) { return range.lowerBound }
        if let next = after.first, ["de", "d", "of"].contains(tokens[next].word) { return nil }
        for list in [words, bare] {
            // "Il me reste une demi-heure": the article is not part of the duration.
            var before = list.filter { $0 < range.lowerBound }
            if let last = before.last, Self.articles.contains(tokens[last].word) { before.removeLast() }
            for phrase in bank.timeLeftBefore where matches(phrase, at: before.count - phrase.count, before, tokens) {
                return before[before.count - phrase.count]
            }
        }
        return nil
    }

    // MARK: What makes the sentence something else

    /// Positions of the first word of each clause: after a punctuation mark or a joining word.
    private func clauseStarts(_ text: IntentText) -> [Int] {
        let tokens = text.tokens
        let marks: Set<Character> = [",", ".", ";", ":", "!", "?", "…"]
        return tokens.indices.filter { index in
            guard index > 0 else { return true }
            let previous = tokens[index - 1]
            if bank.joiners.contains(previous.key) { return true }
            guard previous.chunk < tokens[index].chunk else { return false }
            return text.chunks[previous.chunk..<tokens[index].chunk].contains { chunk in
                chunk.last.map { marks.contains($0) } ?? false
            }
        }
    }

    private func givesAnOrder(_ words: [Int], _ tokens: [IntentToken], _ clauses: [Int]) -> Bool {
        if words.contains(where: { bank.orders.contains(tokens[$0].key) }) { return true }
        for start in clauses {
            guard let offset = words.firstIndex(where: { $0 >= start }) else { continue }
            let key = tokens[words[offset]].key
            if bank.clauseOrders.contains(key) { return true }
            if bank.moveVerbs.contains(key) {
                // "Move my tasks" is adapting the day; "move the dentist" is an order.
                let next = words[(offset + 1)...].prefix(3)
                if !next.contains(where: { bank.moveObjects.contains(tokens[$0].key) }) { return true }
            } else if key.utf8.count >= 5, key.hasSuffix("er") || key.hasSuffix("ir"), !bank.adaptVerbs.contains(key) {
                // A French infinitive: "appeler Paul", "finir le rapport".
                return true
            }
        }
        return false
    }

    /// "Si je suis en retard...", "je dois dire à Paul que je suis en retard".
    private func isReportedOrHypothetical(
        _ position: Int, _ words: [Int], _ tokens: [IntentToken], _ clauses: [Int]
    ) -> Bool {
        let start = clauses.last { $0 <= position } ?? 0
        let before = words.filter { $0 >= start && $0 < position }
        if before.suffix(3).contains(where: { bank.hypotheticals.contains(tokens[$0].key) }) { return true }
        guard !before.isEmpty else { return false }
        return bank.dutyLeads.contains { phrase in
            matches(phrase, at: 0, words.filter { $0 >= start }, tokens)
        }
    }
}
