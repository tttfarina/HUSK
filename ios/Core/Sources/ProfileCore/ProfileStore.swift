import Foundation
import SwiftData

/// Reads and writes the profile on the device (no network).
/// There is at most one profile. Nothing here logs or prints profile content.
@MainActor
public final class ProfileStore {
    private let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
    }

    /// Last saved values of the tracked profile. `ModelContext.rollback()` does not reliably reset
    /// objects that are already materialized, so `discardChanges()` restores from this copy.
    private var savedState: (profile: Profile, values: ProfileValues)?

    /// The saved profile, if any.
    public func current() throws -> Profile? {
        let profile = try context.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)])).first
        if let profile, savedState?.profile !== profile {
            savedState = (profile, ProfileValues(profile))
        }
        return profile
    }

    /// The saved profile, or a new empty one (saved right away so a first interruption loses nothing).
    public func loadOrCreate() throws -> Profile {
        if let existing = try current() { return existing }
        let profile = Profile(createdAt: now())
        context.insert(profile)
        try context.save()
        savedState = (profile, ProfileValues(profile))
        return profile
    }

    /// Validates then saves. On invalid data nothing is saved and the profile object keeps its
    /// in-memory values: call `discardChanges()` to go back to the last saved state.
    /// A missing display name is only reported once the questionnaire is completed.
    public func save(_ profile: Profile) throws {
        let date = now()
        let issues = ProfileValidator.issues(in: profile, requireName: profile.isOnboarded, now: date)
        guard issues.isEmpty else { throw ProfileError.invalid(issues) }
        profile.modifiedAt = date
        try context.save()
        savedState = (profile, ProfileValues(profile))
    }

    /// Drops unsaved edits: the profile goes back to its last saved values.
    public func discardChanges() {
        context.rollback()
        if let savedState, !savedState.profile.isDeleted {
            savedState.values.apply(to: savedState.profile)
        }
    }

    /// Deletes the whole profile (answers and questionnaire progress) from the device.
    public func deleteAll() throws {
        for profile in try context.fetch(FetchDescriptor<Profile>()) {
            context.delete(profile)
        }
        try context.save()
        savedState = nil
    }

    /// Everything stored, as JSON the person can keep (right of access). Includes the birth date:
    /// it is their own data, and the file stays under their control.
    public func exportData() throws -> Data {
        guard let profile = try current() else { throw ProfileError.exportFailed }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            return try encoder.encode(ProfileExport(profile))
        } catch {
            throw ProfileError.exportFailed
        }
    }
}

/// Copy of every editable field of a profile (identity and creation date never change).
private struct ProfileValues {
    let displayName: String
    let birthDate: Date?
    let situationRaw: [String]
    let childrenCountRaw: String?
    let childAgeBandsRaw: [String]
    let livingRaw: String?
    let wakeTime: String?
    let sleepTime: String?
    let energyPeakRaw: String?
    let fixedHours: [FixedHours]
    let commuteMinutes: Int?
    let difficultiesRaw: [String]
    let remindersRaw: String?
    let toneRaw: String?
    let skippedRaw: [String]
    let currentQuestionRaw: String?
    let completedAt: Date?
    let welcomeGoalText: String?
    let welcomeGoalSuggestionId: String?
    let welcomeGoalDate: Date?
    let welcomeStepRaw: String?
    let introSeenAt: Date?
    let assistantName: String?
    let assistantLook: AssistantLook
    let modifiedAt: Date

    init(_ p: Profile) {
        displayName = p.displayName
        birthDate = p.birthDate
        situationRaw = p.situationRaw
        childrenCountRaw = p.childrenCountRaw
        childAgeBandsRaw = p.childAgeBandsRaw
        livingRaw = p.livingRaw
        wakeTime = p.wakeTime
        sleepTime = p.sleepTime
        energyPeakRaw = p.energyPeakRaw
        fixedHours = p.fixedHours
        commuteMinutes = p.commuteMinutes
        difficultiesRaw = p.difficultiesRaw
        remindersRaw = p.remindersRaw
        toneRaw = p.toneRaw
        skippedRaw = p.skippedRaw
        currentQuestionRaw = p.currentQuestionRaw
        completedAt = p.completedAt
        welcomeGoalText = p.welcomeGoalText
        welcomeGoalSuggestionId = p.welcomeGoalSuggestionId
        welcomeGoalDate = p.welcomeGoalDate
        welcomeStepRaw = p.welcomeStepRaw
        introSeenAt = p.introSeenAt
        assistantName = p.assistantName
        assistantLook = p.assistantLook
        modifiedAt = p.modifiedAt
    }

    func apply(to p: Profile) {
        p.displayName = displayName
        p.birthDate = birthDate
        p.situationRaw = situationRaw
        p.childrenCountRaw = childrenCountRaw
        p.childAgeBandsRaw = childAgeBandsRaw
        p.livingRaw = livingRaw
        p.wakeTime = wakeTime
        p.sleepTime = sleepTime
        p.energyPeakRaw = energyPeakRaw
        p.fixedHours = fixedHours
        p.commuteMinutes = commuteMinutes
        p.difficultiesRaw = difficultiesRaw
        p.remindersRaw = remindersRaw
        p.toneRaw = toneRaw
        p.skippedRaw = skippedRaw
        p.currentQuestionRaw = currentQuestionRaw
        p.completedAt = completedAt
        p.welcomeGoalText = welcomeGoalText
        p.welcomeGoalSuggestionId = welcomeGoalSuggestionId
        p.welcomeGoalDate = welcomeGoalDate
        p.welcomeStepRaw = welcomeStepRaw
        p.introSeenAt = introSeenAt
        p.assistantName = assistantName
        p.assistantLook = assistantLook
        p.modifiedAt = modifiedAt
    }
}

/// Full copy of the stored profile, for export.
public struct ProfileExport: Codable, Equatable, Sendable {
    public var displayName: String
    public var birthDate: Date?
    public var situation: [String]
    public var childrenCount: String?
    public var childAgeBands: [String]
    public var living: String?
    public var wakeTime: String?
    public var sleepTime: String?
    public var energyPeak: String?
    public var fixedHours: [FixedHours]
    public var commuteMinutes: Int?
    public var difficulties: [String]
    public var reminders: String?
    public var tone: String?
    public var skippedQuestions: [String]
    public var completedAt: Date?
    /// Welcome goal (optional, absent from exports made before it existed).
    public var welcomeGoalText: String?
    public var welcomeGoalSuggestionId: String?
    public var welcomeGoalDate: Date?
    /// Name given to the assistant (optional, absent from exports made before it existed).
    public var assistantName: String?
    /// Look of the assistant (optional, absent from exports made before it existed).
    public var assistantLook: AssistantLook?
    public var createdAt: Date
    public var modifiedAt: Date

    public init(_ profile: Profile) {
        displayName = profile.displayName
        birthDate = profile.birthDate
        situation = profile.situation.map(\.rawValue)
        childrenCount = profile.childrenCount?.rawValue
        childAgeBands = profile.childAgeBands.map(\.rawValue)
        living = profile.living?.rawValue
        wakeTime = profile.wakeTime
        sleepTime = profile.sleepTime
        energyPeak = profile.energyPeak?.rawValue
        fixedHours = profile.fixedHours
        commuteMinutes = profile.commuteMinutes
        difficulties = profile.difficulties.map(\.rawValue)
        reminders = profile.reminders?.rawValue
        tone = profile.tone?.rawValue
        skippedQuestions = profile.skippedRaw
        completedAt = profile.completedAt
        welcomeGoalText = profile.welcomeGoalText
        welcomeGoalSuggestionId = profile.welcomeGoalSuggestionId
        welcomeGoalDate = profile.welcomeGoalDate
        assistantName = profile.assistantName
        assistantLook = profile.assistantLook
        createdAt = profile.createdAt
        modifiedAt = profile.modifiedAt
    }
}
