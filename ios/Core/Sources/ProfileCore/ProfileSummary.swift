import Foundation

/// Anonymized version of the profile, the only form meant to leave the device for the AI.
/// It has no name, no birth date (not even the year), no identifier and no free text.
/// Nothing is sent in this version; this only prepares the data and its guarantees.
public struct ProfileSummary: Equatable, Sendable {
    public var ageBand: AgeBand?
    public var situation: [Situation]
    public var childrenCount: ChildrenCount?
    public var childAgeBands: [ChildAgeBand]
    public var living: Living?
    public var wakeTime: String?
    public var sleepTime: String?
    public var energyPeak: EnergyPeak?
    public var commuteMinutes: Int?
    public var difficulties: [Difficulty]
    public var reminders: ReminderLevel?
    public var tone: Tone?

    public init(_ profile: Profile, now: Date, calendar: Calendar = .current) {
        ageBand = ProfileSummary.ageBand(of: profile, now: now, calendar: calendar)
        situation = profile.situation
        childrenCount = profile.childrenCount
        childAgeBands = profile.hasChildren ? profile.childAgeBands : []
        living = profile.living
        wakeTime = profile.wake?.string
        sleepTime = profile.sleep?.string
        energyPeak = profile.energyPeak
        commuteMinutes = profile.commuteMinutes
        difficulties = profile.difficulties
        reminders = profile.reminders
        tone = profile.tone
    }

    /// Short text for the AI prompt, in English, built only from codes of closed lists
    /// and numbers. Empty when nothing is known.
    public var text: String {
        var parts: [String] = []
        func list<T: ProfileChoice>(_ values: [T]) -> String { values.map(\.rawValue).joined(separator: ", ") }

        if let ageBand { parts.append("age range: \(ageBand.rawValue)") }
        if !situation.isEmpty { parts.append("situation: \(list(situation))") }
        if let childrenCount {
            var children = "children: \(childrenCount.rawValue)"
            if !childAgeBands.isEmpty { children += " (age ranges: \(list(childAgeBands)))" }
            parts.append(children)
        }
        if let living { parts.append("living: \(living.rawValue)") }
        if let wakeTime { parts.append("usual wake time: \(wakeTime)") }
        if let sleepTime { parts.append("usual bedtime: \(sleepTime)") }
        if let energyPeak { parts.append("most energy: \(energyPeak.rawValue)") }
        if let commuteMinutes { parts.append("daily commute: \(commuteMinutes) min") }
        if !difficulties.isEmpty { parts.append("finds hard: \(list(difficulties))") }
        if let reminders { parts.append("reminders: \(reminders.rawValue)") }
        if let tone { parts.append("tone: \(tone.rawValue)") }
        return parts.joined(separator: "; ")
    }

    public var isEmpty: Bool { text.isEmpty }

    static func ageBand(of profile: Profile, now: Date, calendar: Calendar) -> AgeBand? {
        guard let birth = profile.birthDate,
              ProfileValidator.isValid(birthDate: birth, now: now, calendar: calendar),
              let age = calendar.dateComponents([.year], from: birth, to: now).year else { return nil }
        return AgeBand.from(age: age)
    }
}

/// The reduced profile of the API contract (`ProfileData`), for a future sync with consent.
/// Birth date becomes day and month only, plus an age band. Property names follow the contract.
/// Not used yet: nothing leaves the device in this version.
public struct ProfileAPIData: Codable, Equatable, Sendable {
    public struct Birthday: Codable, Equatable, Sendable {
        public var month: Int
        public var day: Int
    }

    public var displayName: String
    public var birthday: Birthday?
    public var ageBand: AgeBand?
    public var situation: [Situation]?
    public var childrenCount: ChildrenCount?
    public var childAgeBands: [ChildAgeBand]?
    public var living: Living?
    public var wakeTime: String?
    public var sleepTime: String?
    public var energyPeak: EnergyPeak?
    public var fixedHours: [FixedHours]?
    public var commuteMinutes: Int?
    public var difficulties: [Difficulty]?
    public var reminders: ReminderLevel?
    public var tone: Tone?

    enum CodingKeys: String, CodingKey {
        case displayName = "display_name"
        case birthday
        case ageBand = "age_band"
        case situation
        case childrenCount = "children_count"
        case childAgeBands = "children_age_bands"
        case living
        case wakeTime = "wake_time"
        case sleepTime = "sleep_time"
        case energyPeak = "energy_peak"
        case fixedHours = "fixed_hours"
        case commuteMinutes = "commute_minutes"
        case difficulties
        case reminders
        case tone
    }

    /// Returns nil when the profile has no valid display name (the contract requires one).
    /// Empty lists are left out rather than sent empty.
    public init?(_ profile: Profile, now: Date, calendar: Calendar = .current) {
        guard ProfileValidator.nameIssue(profile.displayName) == nil else { return nil }
        displayName = ProfileValidator.normalizedName(profile.displayName)
        if let birth = profile.birthDate,
           ProfileValidator.isValid(birthDate: birth, now: now, calendar: calendar) {
            birthday = Birthday(
                month: calendar.component(.month, from: birth),
                day: calendar.component(.day, from: birth)
            )
        }
        ageBand = ProfileSummary.ageBand(of: profile, now: now, calendar: calendar)
        situation = profile.situation.isEmpty ? nil : profile.situation
        childrenCount = profile.childrenCount
        childAgeBands = profile.hasChildren && !profile.childAgeBands.isEmpty ? profile.childAgeBands : nil
        living = profile.living
        wakeTime = profile.wake?.string
        sleepTime = profile.sleep?.string
        energyPeak = profile.energyPeak
        fixedHours = profile.fixedHours.isEmpty ? nil : profile.fixedHours
        commuteMinutes = profile.commuteMinutes
        difficulties = profile.difficulties.isEmpty ? nil : profile.difficulties
        reminders = profile.reminders
        tone = profile.tone
    }
}
