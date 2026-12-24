import Foundation
import SwiftData

/// A fixed block of work or study hours on one weekday (1 = Monday, ISO 8601).
public struct FixedHours: Codable, Hashable, Sendable {
    public var weekday: Int
    public var start: String
    public var end: String

    public init(weekday: Int, start: String, end: String) {
        self.weekday = weekday
        self.start = start
        self.end = end
    }
}

/// What the app knows about the person. Stays on the device.
/// Everything except the display name is optional. Children are never identified:
/// only a count and age bands are kept.
@Model
public final class Profile {
    @Attribute(.unique) public var id: UUID
    public var displayName: String
    /// Full birth date, kept on the device only. Never sent as is (see `ProfileAPIData`).
    public var birthDate: Date?

    // Enumerated answers are stored as raw strings (same values as the API contract).
    public var situationRaw: [String]
    public var childrenCountRaw: String?
    public var childAgeBandsRaw: [String]
    public var livingRaw: String?
    public var wakeTime: String?
    public var sleepTime: String?
    public var energyPeakRaw: String?
    public var fixedHours: [FixedHours]
    public var commuteMinutes: Int?
    public var difficultiesRaw: [String]
    public var remindersRaw: String?
    public var toneRaw: String?

    // Questionnaire progress, kept so it can be resumed.
    public var skippedRaw: [String]
    public var currentQuestionRaw: String?
    public var completedAt: Date?

    // Short welcome (OnboardingCore). All optional so existing stores migrate without any change
    // (lightweight migration): nil = not set.
    /// What the person wants to do with the app, in their own words. Stays on the device.
    public var welcomeGoalText: String?
    /// Id of the catalogue suggestion they picked, if any.
    public var welcomeGoalSuggestionId: String?
    /// When the goal was confirmed.
    public var welcomeGoalDate: Date?
    /// Welcome screen to resume on after an interruption (raw value owned by OnboardingCore).
    public var welcomeStepRaw: String?
    /// When the four introduction pages were seen (or skipped). Optional: nil = not seen yet (lightweight migration).
    public var introSeenAt: Date?

    /// Name given to the assistant (see `AssistantName`). Optional so existing stores migrate without any change
    /// (lightweight migration): nil = not chosen, the default name is shown.
    public var assistantName: String?

    // Look of the assistant (see `AssistantLook`). Optional for the same reason: nil = default choice.
    public var assistantShapeRaw: String?
    public var assistantColorRaw: String?
    public var assistantFaceRaw: String?
    public var assistantAccessoryRaw: String?
    public var assistantToneRaw: String?
    // The spirit (see `SpiritLook`). Optional for the same reason.
    public var spiritNatureRaw: String?
    public var spiritTintRaw: String?
    public var spiritEyesRaw: String?
    /// When the spirit was met for the first time. Nil = not yet.
    public var spiritMetAt: Date?

    public var createdAt: Date
    public var modifiedAt: Date

    public init(id: UUID = UUID(), displayName: String = "", createdAt: Date = Date()) {
        self.id = id
        self.displayName = displayName
        self.birthDate = nil
        self.situationRaw = []
        self.childrenCountRaw = nil
        self.childAgeBandsRaw = []
        self.livingRaw = nil
        self.wakeTime = nil
        self.sleepTime = nil
        self.energyPeakRaw = nil
        self.fixedHours = []
        self.commuteMinutes = nil
        self.difficultiesRaw = []
        self.remindersRaw = nil
        self.toneRaw = nil
        self.skippedRaw = []
        self.currentQuestionRaw = nil
        self.completedAt = nil
        self.welcomeGoalText = nil
        self.welcomeGoalSuggestionId = nil
        self.welcomeGoalDate = nil
        self.welcomeStepRaw = nil
        self.introSeenAt = nil
        self.assistantName = nil
        self.assistantShapeRaw = nil
        self.assistantColorRaw = nil
        self.assistantFaceRaw = nil
        self.assistantAccessoryRaw = nil
        self.assistantToneRaw = nil
        self.spiritNatureRaw = nil
        self.spiritTintRaw = nil
        self.spiritEyesRaw = nil
        self.spiritMetAt = nil
        self.createdAt = createdAt
        self.modifiedAt = createdAt
    }
}

// MARK: Typed access

extension Profile {
    public var situation: [Situation] {
        get { Self.decode(situationRaw) }
        set { situationRaw = Self.encode(newValue) }
    }

    public var childrenCount: ChildrenCount? {
        get { childrenCountRaw.flatMap(ChildrenCount.init(rawValue:)) }
        set { childrenCountRaw = newValue?.rawValue }
    }

    public var childAgeBands: [ChildAgeBand] {
        get { Self.decode(childAgeBandsRaw) }
        set { childAgeBandsRaw = Self.encode(newValue) }
    }

    public var living: Living? {
        get { livingRaw.flatMap(Living.init(rawValue:)) }
        set { livingRaw = newValue?.rawValue }
    }

    public var energyPeak: EnergyPeak? {
        get { energyPeakRaw.flatMap(EnergyPeak.init(rawValue:)) }
        set { energyPeakRaw = newValue?.rawValue }
    }

    public var difficulties: [Difficulty] {
        get { Self.decode(difficultiesRaw) }
        set { difficultiesRaw = Self.encode(newValue) }
    }

    public var reminders: ReminderLevel? {
        get { remindersRaw.flatMap(ReminderLevel.init(rawValue:)) }
        set { remindersRaw = newValue?.rawValue }
    }

    public var tone: Tone? {
        get { toneRaw.flatMap(Tone.init(rawValue:)) }
        set { toneRaw = newValue?.rawValue }
    }

    public var wake: TimeOfDay? {
        get { wakeTime.flatMap(TimeOfDay.init(string:)) }
        set { wakeTime = newValue?.string }
    }

    public var sleep: TimeOfDay? {
        get { sleepTime.flatMap(TimeOfDay.init(string:)) }
        set { sleepTime = newValue?.string }
    }

    /// True once the questionnaire has been completed (or left through its last screen).
    public var isOnboarded: Bool { completedAt != nil }

    /// Forgets the welcome goal (text, suggestion and date).
    public func clearWelcomeGoal() {
        welcomeGoalText = nil
        welcomeGoalSuggestionId = nil
        welcomeGoalDate = nil
    }

    /// Children are only worth asking about when there is at least one.
    public var hasChildren: Bool { childrenCount?.hasChildren ?? false }

    /// Unknown raw values are dropped; duplicates are removed, order is kept.
    private static func decode<T: ProfileChoice>(_ raw: [String]) -> [T] {
        var seen = Set<T>()
        return raw.compactMap(T.init(rawValue:)).filter { seen.insert($0).inserted }
    }

    private static func encode<T: ProfileChoice>(_ values: [T]) -> [String] {
        var seen = Set<T>()
        return values.filter { seen.insert($0).inserted }.map(\.rawValue)
    }
}

// MARK: Review reminder

extension Profile {
    /// A gentle reminder to look at the profile again is due when it has not changed for a while.
    public func isReviewDue(now: Date, afterDays days: Int = 90) -> Bool {
        guard isOnboarded else { return false }
        let limit = TimeInterval(days) * 86_400
        return now.timeIntervalSince(modifiedAt) >= limit
    }
}
