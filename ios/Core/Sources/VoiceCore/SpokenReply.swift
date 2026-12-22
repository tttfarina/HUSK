import Foundation

/// Rules for reading the assistant's answers aloud (optional, off by default).
public enum SpokenReply {
    /// Longest text read aloud, in characters. A longer answer is read up to its last full sentence below this.
    public static let maxLength = 600

    /// Reading aloud needs the setting on, the sound not muted, and VoiceOver off (it already reads the answer:
    /// two voices at once would be unbearable).
    public static func shouldSpeak(enabled: Bool, muted: Bool, voiceOverRunning: Bool) -> Bool {
        enabled && !muted && !voiceOverRunning
    }

    /// The text handed to the synthesiser: markdown marks, list bullets, links and symbols that would be read
    /// out loud are removed; spaces collapsed; cut at a sentence end when too long.
    public static func speakableText(_ text: String) -> String {
        var result = text
        for mark in ["**", "__", "`", "#"] {
            result = result.replacingOccurrences(of: mark, with: "")
        }
        let lines = result.components(separatedBy: .newlines).map { line -> String in
            var line = line.trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "* ", "\u{2022} "] where line.hasPrefix(bullet) {
                line = String(line.dropFirst(bullet.count))
            }
            return line
        }
        // One line = one sentence: a pause is added only when the line does not already end with a mark.
        result = lines.filter { !$0.isEmpty }.reduce("") { whole, line in
            if whole.isEmpty { return line }
            let ended = whole.last.map { ".!?:;".contains($0) } ?? true
            return whole + (ended ? " " : ". ") + line
        }
        result = result.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return cut(result)
    }

    private static func cut(_ text: String) -> String {
        guard text.count > maxLength else { return text }
        let head = String(text.prefix(maxLength))
        if let end = head.lastIndex(where: { ".!?".contains($0) }) {
            return String(head[...end])
        }
        return head
    }
}
