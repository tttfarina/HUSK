import Foundation

public struct ParsedShoppingLine: Equatable, Sendable {
    public let name: String
    public let quantity: String?

    public init(name: String, quantity: String? = nil) {
        self.name = name
        self.quantity = quantity
    }
}

public struct ShoppingParseResult: Equatable, Sendable {
    public let lines: [ParsedShoppingLine]
    /// Lines refused because the name is over `ShoppingLimits.nameMaxLength`.
    public let tooLongCount: Int
}

/// Turns pasted text into articles: one line = one article.
public enum ShoppingParser {
    private static let bullets: Set<Character> = ["-", "*", "•", "–", "—", "·"]

    public static func parse(_ text: String) -> ShoppingParseResult {
        var lines: [ParsedShoppingLine] = []
        var tooLong = 0
        for raw in text.split(omittingEmptySubsequences: true, whereSeparator: { $0.isNewline }) {
            guard let line = parseLine(String(raw)) else { continue }
            if line.name.count > ShoppingLimits.nameMaxLength {
                tooLong += 1
            } else {
                lines.append(line)
            }
        }
        return ShoppingParseResult(lines: lines, tooLongCount: tooLong)
    }

    /// One line. Nil when nothing usable is left (blank, or only a bullet).
    /// Handles a leading list bullet and a quantity written "2x lait" / "2 × lait".
    public static func parseLine(_ raw: String) -> ParsedShoppingLine? {
        var chars = Substring(collapse(raw))
        if let first = chars.first, bullets.contains(first) {
            chars = chars.dropFirst()
            chars = Substring(chars.trimmingCharacters(in: .whitespaces))
        }
        guard !chars.isEmpty else { return nil }

        // "<1 to 3 digits> [x or ×] <space> name"
        let digits = chars.prefix(while: { $0.isASCII && $0.isNumber })
        if (1...3).contains(digits.count) {
            var rest = chars.dropFirst(digits.count)
            rest = rest.drop(while: { $0 == " " })
            if let mark = rest.first, mark == "x" || mark == "X" || mark == "×" {
                let afterMark = rest.dropFirst()
                if let space = afterMark.first, space == " " {
                    let name = afterMark.trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty {
                        return ParsedShoppingLine(name: name, quantity: String(digits))
                    }
                }
            }
        }
        return ParsedShoppingLine(name: String(chars))
    }

    /// Key used to spot duplicates: no case, no accents, no extra spaces.
    public static func duplicateKey(_ name: String) -> String {
        collapse(name).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func collapse(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
