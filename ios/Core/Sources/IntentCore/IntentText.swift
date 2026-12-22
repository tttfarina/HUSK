import Foundation
import CompletionCore

/// One word of a request, folded (no accent, no case, ASCII) and simplified (plural).
struct IntentToken: Equatable, Sendable {
    /// Folded word, as typed (accents and case removed).
    let word: String
    /// Folded word with the plural simplified: what phrases are compared with.
    let key: String
    /// Index of the whitespace-separated piece of the original text this word comes from.
    let chunk: Int
}

/// A request cut into whitespace-separated pieces (kept as typed, to build titles) and words (to understand them).
/// Reuses the folding of CompletionCore, so "Éléphant", "elephants" and "ÉLÉPHANTS" are the same word.
struct IntentText: Sendable {
    /// Pieces of the original text. A line break becomes a standalone ";" piece (a list separator).
    let chunks: [String]
    let tokens: [IntentToken]

    init(_ raw: String) {
        let separated = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: " ; ")
            .replacingOccurrences(of: "\r", with: " ; ")
        let pieces = separated.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var tokens: [IntentToken] = []
        for (index, piece) in pieces.enumerated() {
            for word in CompletionText.fold(piece).split(separator: " ") {
                let w = String(word)
                tokens.append(IntentToken(word: w, key: CompletionText.stem(w), chunk: index))
            }
        }
        self.chunks = pieces
        self.tokens = tokens
    }

    /// Words of a bank phrase, as keys. Words in `light` are dropped when `dropLight` is true.
    static func keys(of phrase: String, light: Set<String>, dropLight: Bool) -> [String] {
        CompletionText.fold(phrase).split(separator: " ").compactMap { word -> String? in
            let w = String(word)
            if dropLight, light.contains(w) { return nil }
            return CompletionText.stem(w)
        }
    }

    /// Two keys are the same word, or a small typo apart (5 letters or more, same first letter).
    static func keysMatch(_ typed: String, _ expected: String) -> Bool {
        if typed == expected { return true }
        let (a, b) = (typed.utf8.count, expected.utf8.count)
        guard a >= 5, b >= 5, typed.first == expected.first else { return false }
        let allowed = Swift.min(a, b) >= 8 ? 2 : 1
        return CompletionText.editDistance(typed, expected, max: allowed) <= allowed
    }

    /// The folded words of one raw piece ("l'eau" gives "l", "eau").
    static func foldedWords(_ piece: String) -> [String] {
        CompletionText.fold(piece).split(separator: " ").map(String.init)
    }

    /// Punctuation trimmed from the ends of a title.
    static let edgePunctuation = CharacterSet(charactersIn: " \t\n.,;:!?-–—\"'«»“”‘’")

    static func trimmedTitle(_ text: String) -> String {
        text.trimmingCharacters(in: edgePunctuation)
    }
}
