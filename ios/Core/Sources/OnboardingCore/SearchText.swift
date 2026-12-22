import Foundation

/// What was typed, reduced to comparable words.
struct SearchQuery: Equatable {
    /// Lowercase words without accents, without the opening phrase ("I'd like to...").
    let tokens: [String]
    /// True when nothing was typed (or only the opening phrase): show the popular list.
    let isBlank: Bool
}

/// Text normalisation for matching: case, accents, punctuation and emoji do not matter.
enum SearchText {
    /// Only the beginning of a very long text is looked at.
    static let maxInspectedCharacters = 1_000
    static let maxTokens = 40

    /// Opening phrases the person may type out of habit; ignored when matching. Longest first.
    private static let leadIns: [[String]] = [
        ["i", "would", "like", "to"], ["i", "d", "like", "to"], ["i", "want", "to"],
        ["i", "would", "like"], ["i", "d", "like"], ["i", "want"],
        ["j", "aimerais"], ["j", "aimerai"], ["je", "voudrais"], ["je", "veux"]
    ]

    /// Small words that carry no meaning for matching (query side only).
    static let stopWords: Set<String> = [
        "le", "la", "les", "l", "un", "une", "des", "du", "de", "d", "et", "ou", "a", "au", "aux",
        "en", "dans", "sur", "pour", "mes", "mon", "ma", "m", "me", "mieux", "plus", "faire", "j", "je",
        "tu", "il", "y", "ne", "pas", "the", "an", "to", "of", "and", "or", "my", "in", "on", "for",
        "with", "i", "it", "more", "better", "do", "make", "s"
    ]

    /// Lowercase, without accents.
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Words made of letters and digits. Punctuation, apostrophes, hyphens and emoji separate words.
    static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for character in fold(text) {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    static func query(_ text: String) -> SearchQuery {
        let inspected = String(text.prefix(maxInspectedCharacters))
        let all = tokens(inspected)
        let stripped = stripLeadIn(all)
        let isEmptyText = inspected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isBlank = isEmptyText || (!all.isEmpty && stripped.isEmpty)
        return SearchQuery(tokens: Array(stripped.prefix(maxTokens)), isBlank: isBlank)
    }

    /// True when both texts are the same words (used to know the field still holds a suggestion).
    static func sameWords(_ a: String, _ b: String) -> Bool {
        tokens(a) == tokens(b)
    }

    private static func stripLeadIn(_ tokens: [String]) -> [String] {
        for leadIn in leadIns where tokens.starts(with: leadIn) {
            return Array(tokens.dropFirst(leadIn.count))
        }
        return tokens
    }
}
