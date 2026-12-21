import Foundation

/// Validation rules for note text.
public enum NoteText {
    /// Maximum length of a note, in characters (what the user sees: an emoji counts as 1).
    /// Single source of truth: the UI and the store both rely on it.
    public static let maxLength = 5_000

    /// A note is valid if it contains at least one visible character.
    /// Empty, spaces-only and newlines-only texts are rejected.
    public static func isValid(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when the text is longer than `maxLength`. Never truncates.
    public static func isTooLong(_ text: String) -> Bool {
        text.count > maxLength
    }

    /// True when the text can be saved: not blank and within the limit.
    public static func isSavable(_ text: String) -> Bool {
        isValid(text) && !isTooLong(text)
    }
}

/// Errors raised by the note store for rejected input.
public enum NoteError: Error, Equatable, Sendable {
    case tooLong
}
