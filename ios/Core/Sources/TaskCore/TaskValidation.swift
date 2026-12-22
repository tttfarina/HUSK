import Foundation

/// Limits shared by the UI and the store (single source of truth).
public enum TaskLimits {
    public static let titleMaxLength = 200
    public static let stepTitleMaxLength = 200
    public static let maxSteps = 50
    public static let minMinutes = 1
    public static let maxMinutes = 600
    public static let defaultMinutes = 15
    public static let validMinutes = minMinutes...maxMinutes
}

/// Errors for rejected input. They carry no user text (privacy).
public enum TaskError: Error, Equatable, Sendable {
    case emptyTitle
    case titleTooLong
    case invalidDuration
    case invalidStart
    case stepTooLong
    case tooManySteps
}

public enum TaskValidation {
    public static func normalizedTitle(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Collapses runs of whitespace and newlines into single spaces (used for note -> task).
    public static func collapsingWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    }

    public static func isValidDuration(_ minutes: Int) -> Bool {
        TaskLimits.validMinutes.contains(minutes)
    }

    /// Returns the trimmed title or throws. Never truncates.
    public static func validatedTitle(_ text: String) throws -> String {
        let title = normalizedTitle(text)
        guard !title.isEmpty else { throw TaskError.emptyTitle }
        guard title.count <= TaskLimits.titleMaxLength else { throw TaskError.titleTooLong }
        return title
    }

    public static func validatedMinutes(_ minutes: Int) throws -> Int {
        guard isValidDuration(minutes) else { throw TaskError.invalidDuration }
        return minutes
    }

    /// Trims titles, drops blank steps silently, then checks the limits. Order and ids are kept.
    public static func validatedSteps(_ drafts: [StepDraft]) throws -> [StepDraft] {
        var result: [StepDraft] = []
        for draft in drafts {
            let title = normalizedTitle(draft.title)
            if title.isEmpty { continue }
            guard title.count <= TaskLimits.stepTitleMaxLength else { throw TaskError.stepTooLong }
            result.append(StepDraft(id: draft.id, title: title, isDone: draft.isDone))
        }
        guard result.count <= TaskLimits.maxSteps else { throw TaskError.tooManySteps }
        return result
    }

    /// True when the form can be saved (drives the Save button).
    public static func isSavable(title: String, minutes: Int, steps: [StepDraft]) -> Bool {
        (try? validatedTitle(title)) != nil
            && isValidDuration(minutes)
            && (try? validatedSteps(steps)) != nil
    }
}
