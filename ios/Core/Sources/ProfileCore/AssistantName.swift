import Foundation

/// The name the person gives to the assistant (a character of the app, not a person).
/// Stored in `Profile.assistantName` (optional: nil means "not chosen", the default name is used).
/// Pure rules, no UI: the welcome and "My profile" both rely on them.
public enum AssistantName {
    /// Longest accepted name, in characters.
    public static let maxLength = 30
    /// Shown while the person has not chosen a name. Identical in French and English.
    public static let defaultName = "Assistant"
    /// Closed list of suggested names (neutral first names, the same in French and English).
    public static let suggestions: [String] = ["Léo", "Mila", "Noa", "Sam", "Eden", "Mika"]

    /// Why a name is refused. No associated content (privacy).
    public enum Problem: Equatable, Sendable {
        case empty
        case tooLong
        /// Any digit: this also keeps phone numbers out.
        case containsDigit
        /// A web address, an e-mail address or a domain name.
        case containsLink
    }

    /// Trimmed, runs of whitespace (and line breaks) collapsed into one space.
    public static func normalized(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    /// The problem of a typed name, or nil when it is acceptable. Never truncates.
    public static func problem(_ text: String) -> Problem? {
        let name = normalized(text)
        if name.isEmpty { return .empty }
        if name.count > maxLength { return .tooLong }
        if name.contains(where: { $0.isNumber }) { return .containsDigit }
        if looksLikeLink(name) { return .containsLink }
        return nil
    }

    /// The name to store: normalized, or nil when blank or refused (the default name is then used).
    public static func clean(_ text: String?) -> String? {
        guard let text, problem(text) == nil else { return nil }
        return normalized(text)
    }

    /// The name to display: the chosen one, else the default.
    public static func display(_ stored: String?) -> String {
        guard let stored, problem(stored) == nil else { return defaultName }
        return normalized(stored)
    }

    /// One letter for the avatar: the first character of the displayed name, in capitals.
    public static func initial(_ stored: String?) -> String {
        String(display(stored).first ?? "A").uppercased()
    }

    private static func looksLikeLink(_ name: String) -> Bool {
        let lowered = name.lowercased()
        for marker in ["http", "www", "://", "@"] where lowered.contains(marker) { return true }
        // A dot between two letters ("name.com").
        let chars = Array(lowered)
        guard chars.count >= 3 else { return false }
        for index in 1..<(chars.count - 1) where chars[index] == "." {
            if chars[index - 1].isLetter, chars[index + 1].isLetter { return true }
        }
        return false
    }
}
