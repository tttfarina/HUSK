import Foundation

/// Cuts one sentence that holds several things to do into one piece per thing:
/// "buy milk, call Paul tomorrow and book the dentist" gives three pieces.
///
/// Pure text work, deterministic, no network, no clock. The text is only ever cut into pieces: nothing in it is read
/// as a command. Separators: commas, semicolons, line breaks, list bullets and dashes, numbered lists, " + ", " & ",
/// the end of a sentence, "puis" / "ensuite" / "then" and "et" / "and".
///
/// Cases that are NOT cut, so that a quantity or a name stays whole:
/// - a comma between two digits ("1,5 h"), a "+" glued to a word ("C++");
/// - "et" / "and" when one of the two sides is a single word ("Paul et Marie", "fromage et jambon").
public enum MultiIntentSplitter {
    /// More pieces than this are not kept: the first ones are, and the result says so.
    public static let maxSegments = 8
    /// A longer text is not cut at all (`tooLong`): the person is asked to send it in smaller pieces.
    public static let maxInputLength = 600

    public struct Result: Equatable, Sendable {
        public let segments: [String]
        /// More than `maxSegments` pieces were found: only the first ones are in `segments`.
        public let truncated: Bool
        /// The text is longer than `maxInputLength`: `segments` is empty.
        public let tooLong: Bool

        public var isMultiple: Bool { segments.count > 1 }
    }

    public static func split(_ text: String) -> Result {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard normalized.count <= maxInputLength else {
            return Result(segments: [], truncated: false, tooLong: true)
        }
        var pieces: [String] = []
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            let withoutBullet = stripBullet(String(line))
            for part in hardSplit(withoutBullet) {
                pieces.append(contentsOf: connectorSplit(part))
            }
        }
        let segments = pieces
            .map { IntentText.trimmedTitle($0) }
            .filter { piece in piece.contains(where: { $0.isLetter || $0.isNumber }) }
        if segments.count > maxSegments {
            return Result(segments: Array(segments.prefix(maxSegments)), truncated: true, tooLong: false)
        }
        return Result(segments: segments, truncated: false, tooLong: false)
    }

    // MARK: Bullets

    /// "- call Paul", "• call Paul", "1. call Paul", "2) call Paul": the mark comes off.
    private static func stripBullet(_ line: String) -> String {
        line.replacingOccurrences(
            of: #"^\s*(?:[-–—•·*]|[0-9]{1,2}[.)])\s+"#, with: "", options: .regularExpression)
    }

    // MARK: Punctuation

    private static func hardSplit(_ line: String) -> [String] {
        let characters = Array(line)
        var parts: [String] = []
        var current = ""

        func cut() {
            parts.append(current)
            current = ""
        }

        for (index, character) in characters.enumerated() {
            let previous: Character? = index > 0 ? characters[index - 1] : nil
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            switch character {
            case ";":
                cut()
            case ",":
                if let previous, let next, previous.isNumber, next.isNumber {
                    current.append(character)
                } else {
                    cut()
                }
            case "+", "&":
                let spacedBefore = previous.map(\.isWhitespace) ?? true
                let spacedAfter = next.map(\.isWhitespace) ?? true
                if spacedBefore && spacedAfter { cut() } else { current.append(character) }
            case ".":
                // The end of a sentence: a full stop followed by a space, unless it ends a one-letter word ("M. Martin").
                let lastWord = current.split(whereSeparator: { $0.isWhitespace }).last
                if let next, next.isWhitespace, (lastWord?.count ?? 0) > 1 {
                    cut()
                } else {
                    current.append(character)
                }
            default:
                current.append(character)
            }
        }
        parts.append(current)
        return parts
    }

    // MARK: Connectors

    /// Words that always start a new thing ("then") or only do when both sides have enough words ("and").
    private static func connector(at index: Int, in words: [String]) -> (length: Int, strong: Bool)? {
        let word = normalize(words[index])
        let following = index + 1 < words.count ? normalize(words[index + 1]) : nil
        if word == "et", following == "puis" || following == "ensuite" { return (2, true) }
        if word == "and", following == "then" { return (2, true) }
        if word == "puis" || word == "ensuite" || word == "then" { return (1, true) }
        if word == "et" || word == "and" { return (1, false) }
        return nil
    }

    private static func normalize(_ word: String) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    private static func connectorSplit(_ part: String) -> [String] {
        let words = part.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard words.count >= 2 else { return [part] }
        var result: [String] = []
        var start = 0
        var index = 0
        while index < words.count {
            if let found = connector(at: index, in: words) {
                let left = index - start
                let right = words.count - (index + found.length)
                let enough = found.strong ? (left >= 1 && right >= 1) : (left >= 2 && right >= 2)
                if enough {
                    result.append(words[start..<index].joined(separator: " "))
                    start = index + found.length
                    index = start
                    continue
                }
            }
            index += 1
        }
        result.append(words[start...].joined(separator: " "))
        return result
    }
}
