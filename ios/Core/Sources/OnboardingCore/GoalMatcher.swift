import Foundation

/// A suggestion with its score for what was typed. Higher is better.
public struct GoalMatch: Equatable, Sendable {
    public let suggestion: GoalSuggestion
    public let score: Int
    /// True when every meaningful word typed matched something in the suggestion.
    public let coversAllWords: Bool
}

/// Filters the closed catalogue as the person types. Deterministic: same text, same list.
/// No network, no learning, no randomness.
public struct GoalMatcher: Sendable {
    public static let maxResults = 5
    /// Minimum score for a free text to select a first action by itself.
    public static let confidenceThreshold = 16

    // Scores per typed word.
    static let labelExact = 10
    static let labelPrefix = 7
    static let keywordExact = 6
    static let keywordPrefix = 4
    static let fullCoverageBonus = 20
    /// A word that is not the last one must have this many letters to match as a prefix.
    static let minPrefixLength = 3

    private struct Entry: Sendable {
        let suggestion: GoalSuggestion
        let order: Int
        let labelWords: [String]
        let keywordWords: [String]
    }

    private let entries: [Entry]
    public let language: OnboardingLanguage

    public init(catalog: [GoalSuggestion] = GoalCatalog.all, language: OnboardingLanguage) {
        self.language = language
        self.entries = catalog.enumerated().map { index, suggestion in
            Entry(
                suggestion: suggestion,
                order: index,
                labelWords: SearchText.tokens(suggestion.label[language]),
                keywordWords: suggestion.keywords[language].flatMap { SearchText.tokens($0) })
        }
    }

    /// At most 5 suggestions. Empty text: the popular ones. Text with no letter or digit
    /// (for example only an emoji): none.
    public func suggestions(for text: String) -> [GoalSuggestion] {
        matches(for: text).map(\.suggestion)
    }

    public func matches(for text: String) -> [GoalMatch] {
        let query = SearchText.query(text)
        if query.isBlank {
            return entries.filter { $0.suggestion.isPopular }
                .prefix(Self.maxResults)
                .map { GoalMatch(suggestion: $0.suggestion, score: 0, coversAllWords: true) }
        }
        let words = Self.meaningfulWords(query.tokens)
        guard !words.isEmpty else { return [] }

        var scored: [(match: GoalMatch, order: Int)] = []
        for entry in entries {
            if let match = score(entry, for: words) {
                scored.append((match, entry.order))
            }
        }
        scored.sort { a, b in
            if a.match.score != b.match.score { return a.match.score > b.match.score }
            if a.match.suggestion.isPopular != b.match.suggestion.isPopular { return a.match.suggestion.isPopular }
            return a.order < b.order
        }
        return scored.prefix(Self.maxResults).map { $0.match }
    }

    /// The best suggestion when the match is clear enough to rely on, else nil.
    public func confidentMatch(for text: String) -> GoalMatch? {
        let query = SearchText.query(text)
        guard !query.isBlank else { return nil }
        guard let best = matches(for: text).first, best.score >= Self.confidenceThreshold else { return nil }
        return best
    }

    // MARK: Scoring

    /// Words without the small ones, duplicates removed. If only small words were typed, they are kept.
    private static func meaningfulWords(_ tokens: [String]) -> [String] {
        var seen = Set<String>()
        let unique = tokens.filter { seen.insert($0).inserted }
        let meaningful = unique.filter { !SearchText.stopWords.contains($0) }
        return meaningful.isEmpty ? unique : meaningful
    }

    private func score(_ entry: Entry, for words: [String]) -> GoalMatch? {
        var total = 0
        var matched = 0
        for (index, word) in words.enumerated() {
            // The last word is still being typed: a prefix is enough.
            let isLast = index == words.count - 1
            let allowPrefix = isLast || word.count >= Self.minPrefixLength
            let wordScore = Self.score(word, in: entry, allowPrefix: allowPrefix)
            if wordScore > 0 {
                total += wordScore
                matched += 1
            }
        }
        guard matched > 0 else { return nil }
        let coversAll = matched == words.count
        if coversAll { total += Self.fullCoverageBonus }
        return GoalMatch(suggestion: entry.suggestion, score: total, coversAllWords: coversAll)
    }

    private static func score(_ word: String, in entry: Entry, allowPrefix: Bool) -> Int {
        if entry.labelWords.contains(word) { return labelExact }
        if allowPrefix, entry.labelWords.contains(where: { $0.hasPrefix(word) }) { return labelPrefix }
        if entry.keywordWords.contains(word) { return keywordExact }
        if allowPrefix, entry.keywordWords.contains(where: { $0.hasPrefix(word) }) { return keywordPrefix }
        return 0
    }
}
