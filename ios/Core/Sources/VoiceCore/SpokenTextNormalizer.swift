import Foundation

/// Cleans up what the recogniser returns before it is shown in the field: extra spaces, a few spoken punctuation
/// marks ("point d'interrogation", "comma"), first letter. Deterministic, no network, no audio.
///
/// Spoken punctuation is deliberately conservative: only phrases that are almost never ordinary words are replaced
/// ("question mark"), and the ambiguous "virgule" / "comma" is left alone next to a number ("3 virgule 5").
/// The ordinary words "point" and "period" are never replaced alone; "point final" / "full stop" only as the last words.
public enum SpokenTextNormalizer {
    /// Collapses spaces, replaces spoken punctuation, trims. Does not change the case.
    public static func normalize(_ raw: String, language: VoiceLanguage) -> String {
        let tokens = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        var output: [String] = []
        var index = 0
        while index < tokens.count {
            if let (symbol, length) = punctuation(in: tokens, at: index, language: language, hasPrevious: !output.isEmpty) {
                output[output.count - 1] += symbol
                index += length
            } else {
                output.append(tokens[index])
                index += 1
            }
        }
        return output.joined(separator: " ")
    }

    /// Puts the transcript after the text already in the field. The first letter is capitalised when the
    /// transcript starts a sentence (empty field, or after . ! ?).
    public static func compose(base: String, transcript: String) -> String {
        guard !transcript.isEmpty else { return base }
        let trimmedBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBase.isEmpty { return capitalizingFirst(transcript) }
        let startsSentence = trimmedBase.last.map { ".!?".contains($0) } ?? false
        let joined = startsSentence ? capitalizingFirst(transcript) : transcript
        let separator = (base.last?.isWhitespace ?? false) ? "" : " "
        return base + separator + joined
    }

    static func capitalizingFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    // MARK: Spoken punctuation

    private struct Rule {
        let words: [String]
        let symbol: String
        /// Only replaced when it is the last word of the text.
        var onlyAtEnd = false
        /// Not replaced next to a digit ("3 virgule 5").
        var avoidsNumbers = false
    }

    private static let frenchRules: [Rule] = [
        Rule(words: ["point", "d'interrogation"], symbol: "?"),
        Rule(words: ["point", "d'exclamation"], symbol: "!"),
        Rule(words: ["virgule"], symbol: ",", avoidsNumbers: true),
        Rule(words: ["point", "final"], symbol: ".", onlyAtEnd: true)
    ]

    private static let englishRules: [Rule] = [
        Rule(words: ["question", "mark"], symbol: "?"),
        Rule(words: ["exclamation", "mark"], symbol: "!"),
        Rule(words: ["exclamation", "point"], symbol: "!"),
        Rule(words: ["comma"], symbol: ",", avoidsNumbers: true),
        Rule(words: ["full", "stop"], symbol: ".", onlyAtEnd: true)
    ]

    private static func punctuation(
        in tokens: [String], at index: Int, language: VoiceLanguage, hasPrevious: Bool
    ) -> (symbol: String, length: Int)? {
        // Nothing to attach the mark to: the word is kept.
        guard hasPrevious else { return nil }
        let rules = language == .fr ? frenchRules : englishRules
        for rule in rules {
            let end = index + rule.words.count
            guard end <= tokens.count else { continue }
            let candidate = tokens[index..<end].map(fold)
            guard candidate == rule.words else { continue }
            if rule.onlyAtEnd && end != tokens.count { continue }
            if rule.avoidsNumbers {
                let previousIsNumber = tokens[index - 1].first?.isNumber ?? false
                let nextIsNumber = end < tokens.count && (tokens[end].first?.isNumber ?? false)
                if previousIsNumber || nextIsNumber { continue }
            }
            return (rule.symbol, rule.words.count)
        }
        return nil
    }

    /// Lowercase, curly apostrophe made straight, so "D’interrogation" matches.
    private static func fold(_ token: String) -> String {
        token.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
    }
}
