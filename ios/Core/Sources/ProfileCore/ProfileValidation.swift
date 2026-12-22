import Foundation

/// A problem found in the profile. Carries no content on purpose, so it can never leak into logs.
public enum ProfileIssue: Equatable, Hashable, Sendable {
    case nameMissing
    case nameTooLong
    case birthDateInvalid
    case timeInvalid
    case commuteOutOfRange
    case fixedHoursInvalid
    case tooManyFixedHours
    case assistantNameInvalid
}

/// Errors of the profile module. No associated content (privacy).
public enum ProfileError: Error, Equatable, Sendable {
    /// The display name is the only required answer.
    case nameRequired
    case invalid([ProfileIssue])
    case exportFailed
}

public enum ProfileValidator {
    public static let nameMaxLength = 50
    public static let commuteRange = 0...240
    public static let maxFixedHours = 14
    public static let earliestBirthYear = 1900

    /// Display name issue, or nil when the name is acceptable. Never truncates.
    public static func nameIssue(_ name: String) -> ProfileIssue? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .nameMissing }
        if trimmed.count > nameMaxLength { return .nameTooLong }
        return nil
    }

    public static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A birth date must be in the past and not before 1900.
    public static func isValid(birthDate: Date, now: Date, calendar: Calendar = .current) -> Bool {
        guard birthDate <= now else { return false }
        return calendar.component(.year, from: birthDate) >= earliestBirthYear
    }

    public static func isValid(fixedHours block: FixedHours) -> Bool {
        guard (1...7).contains(block.weekday),
              let start = TimeOfDay(string: block.start),
              let end = TimeOfDay(string: block.end) else { return false }
        return start.minutesSinceMidnight < end.minutesSinceMidnight
    }

    /// All issues of the profile. `requireName` is false while the questionnaire is in progress
    /// (an empty name is then expected), but a name that is too long is always reported.
    public static func issues(
        in profile: Profile,
        requireName: Bool,
        now: Date,
        calendar: Calendar = .current
    ) -> [ProfileIssue] {
        var found: [ProfileIssue] = []
        func add(_ issue: ProfileIssue) { if !found.contains(issue) { found.append(issue) } }

        if let issue = nameIssue(profile.displayName), requireName || issue != .nameMissing {
            add(issue)
        }
        if let birth = profile.birthDate, !isValid(birthDate: birth, now: now, calendar: calendar) {
            add(.birthDateInvalid)
        }
        for value in [profile.wakeTime, profile.sleepTime] {
            if let value, TimeOfDay(string: value) == nil { add(.timeInvalid) }
        }
        if let minutes = profile.commuteMinutes, !commuteRange.contains(minutes) {
            add(.commuteOutOfRange)
        }
        // A blank assistant name is fine (the default name is used); a filled one must follow the rules.
        if let assistant = profile.assistantName,
           !assistant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           AssistantName.problem(assistant) != nil {
            add(.assistantNameInvalid)
        }
        if profile.fixedHours.count > maxFixedHours { add(.tooManyFixedHours) }
        if profile.fixedHours.contains(where: { !isValid(fixedHours: $0) }) { add(.fixedHoursInvalid) }
        return found
    }
}
