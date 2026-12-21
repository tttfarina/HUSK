import Foundation

/// The questions of the welcome questionnaire, in display order.
public enum ProfileQuestion: String, CaseIterable, Codable, Sendable {
    case displayName
    case birthDate
    case situation
    case childrenCount
    case childAgeBands
    case living
    case sleepSchedule
    case energyPeak
    case fixedHours
    case commute
    case difficulties
    case reminders
    case tone

    /// Only the display name cannot be skipped.
    public var isRequired: Bool { self == .displayName }

    /// Questions to ask for this profile: age bands only make sense with at least one child.
    public static func visible(for profile: Profile) -> [ProfileQuestion] {
        allCases.filter { $0 != .childAgeBands || profile.hasChildren }
    }
}

extension Profile {
    /// True when the question has an answer.
    public func hasAnswer(for question: ProfileQuestion) -> Bool {
        switch question {
        case .displayName: return ProfileValidator.nameIssue(displayName) == nil
        case .birthDate: return birthDate != nil
        case .situation: return !situation.isEmpty
        case .childrenCount: return childrenCount != nil
        case .childAgeBands: return !childAgeBands.isEmpty
        case .living: return living != nil
        case .sleepSchedule: return wake != nil || sleep != nil
        case .energyPeak: return energyPeak != nil
        case .fixedHours: return !fixedHours.isEmpty
        case .commute: return commuteMinutes != nil
        case .difficulties: return !difficulties.isEmpty
        case .reminders: return reminders != nil
        case .tone: return tone != nil
        }
    }

    /// Forgets the answer ("I'd rather not say"). The display name is never cleared.
    public func clearAnswer(for question: ProfileQuestion) {
        switch question {
        case .displayName: break
        case .birthDate: birthDate = nil
        case .situation: situation = []
        case .childrenCount:
            childrenCount = nil
            childAgeBands = []
        case .childAgeBands: childAgeBands = []
        case .living: living = nil
        case .sleepSchedule:
            wake = nil
            sleep = nil
        case .energyPeak: energyPeak = nil
        case .fixedHours: fixedHours = []
        case .commute: commuteMinutes = nil
        case .difficulties: difficulties = []
        case .reminders: reminders = nil
        case .tone: tone = nil
        }
    }
}
