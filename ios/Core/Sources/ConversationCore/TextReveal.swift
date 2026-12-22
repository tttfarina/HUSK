import Foundation

/// The timing of an answer that appears word by word after a short "typing" moment. Pure numbers and text, no clock:
/// the app plays the plan. Nothing is a fake wait: the whole answer, typing included, never takes more than
/// `maxTotalSeconds`, and "Reduce motion" (or the app setting) shows everything at once.
public enum TextReveal {
    /// Most time an answer may take to appear, typing indicator included.
    public static let maxTotalSeconds: Double = 0.6
    /// How long the "typing" indicator shows before the words.
    public static let typingSeconds: Double = 0.25
    /// Never slower than this per word, even for a very short answer.
    public static let maxSecondsPerWord: Double = 0.05

    public struct Plan: Equatable, Sendable {
        public let wordCount: Int
        /// Time of the typing indicator before the first word.
        public let typingDelay: Double
        /// Time between two words.
        public let perWordDelay: Double

        /// Time the words take to appear.
        public var revealDuration: Double { perWordDelay * Double(wordCount) }
        /// Typing plus words.
        public var total: Double { typingDelay + revealDuration }
        /// True when everything is shown at once.
        public var isImmediate: Bool { typingDelay == 0 && perWordDelay == 0 }
    }

    /// The plan for a text. `animated: false` (Reduce motion, or the person turned the effect off) gives an immediate plan.
    public static func plan(for text: String, animated: Bool) -> Plan {
        let count = wordCount(text)
        guard animated, count > 0 else { return Plan(wordCount: count, typingDelay: 0, perWordDelay: 0) }
        let budget = max(0, maxTotalSeconds - typingSeconds)
        let perWord = min(maxSecondsPerWord, budget / Double(count))
        return Plan(wordCount: count, typingDelay: typingSeconds, perWordDelay: perWord)
    }

    public static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    /// The beginning of a text up to the `words`-th word, spaces and line breaks kept as typed.
    /// More words than the text has gives the whole text; zero or fewer gives an empty text.
    public static func prefix(of text: String, words: Int) -> String {
        guard words > 0 else { return "" }
        var seen = 0
        var inWord = false
        var end = text.startIndex
        for index in text.indices {
            let character = text[index]
            if character.isWhitespace || character.isNewline {
                inWord = false
            } else {
                if !inWord {
                    seen += 1
                    inWord = true
                    if seen > words { return String(text[..<end]) }
                }
                end = text.index(after: index)
            }
        }
        return text
    }
}
