import Foundation

/// A closed list of answers. Raw values match the enumerations of the API contract
/// (`docs/api/openapi.yaml`, schema `ProfileData`) so a later sync needs no mapping.
public protocol ProfileChoice: CaseIterable, Hashable, Sendable, RawRepresentable where RawValue == String {
    /// Group name used to build the localization key of each option.
    static var group: String { get }
}

extension ProfileChoice {
    /// Key of the String Catalog entry that labels this option.
    public var labelKey: String { "profile.option.\(Self.group).\(rawValue)" }
}

public enum Situation: String, ProfileChoice, Codable {
    case studies, work
    case jobSeeking = "job_seeking"
    case home, retired, other
    public static let group = "situation"
}

public enum ChildrenCount: String, ProfileChoice, Codable {
    case zero = "0"
    case one = "1"
    case two = "2"
    case threePlus = "3_plus"
    public static let group = "children"

    public var hasChildren: Bool { self != .zero }
}

public enum ChildAgeBand: String, ProfileChoice, Codable {
    case age0to3 = "0_3"
    case age4to6 = "4_6"
    case age7to11 = "7_11"
    case age12to17 = "12_17"
    public static let group = "childAge"
}

public enum Living: String, ProfileChoice, Codable {
    case alone
    case withOthers = "with_others"
    public static let group = "living"
}

public enum EnergyPeak: String, ProfileChoice, Codable {
    case morning, afternoon, evening, variable
    public static let group = "energy"
}

public enum Difficulty: String, ProfileChoice, Codable {
    case startingTasks = "starting_tasks"
    case timePerception = "time_perception"
    case feelingOverwhelmed = "feeling_overwhelmed"
    case keepingRoutine = "keeping_routine"
    case rememberingEverything = "remembering_everything"
    case managingEnergy = "managing_energy"
    public static let group = "difficulty"
}

public enum ReminderLevel: String, ProfileChoice, Codable {
    case few, normal, many
    public static let group = "reminders"
}

public enum Tone: String, ProfileChoice, Codable {
    case gentle, neutral, motivating
    public static let group = "tone"
}

/// Coarse age range sent to the server instead of the birth date.
/// The API starts at 15: younger users get no band (nothing is sent).
public enum AgeBand: String, Codable, Sendable {
    case age15to17 = "15_17"
    case age18to24 = "18_24"
    case age25to34 = "25_34"
    case age35to44 = "35_44"
    case age45to54 = "45_54"
    case age55to64 = "55_64"
    case age65plus = "65_plus"

    public static func from(age: Int) -> AgeBand? {
        switch age {
        case ..<15: return nil
        case 15...17: return .age15to17
        case 18...24: return .age18to24
        case 25...34: return .age25to34
        case 35...44: return .age35to44
        case 45...54: return .age45to54
        case 55...64: return .age55to64
        default: return .age65plus
        }
    }
}

/// A time of day, written "HH:mm" like in the API contract.
public struct TimeOfDay: Hashable, Sendable {
    public let hour: Int
    public let minute: Int

    public init?(hour: Int, minute: Int) {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        self.hour = hour
        self.minute = minute
    }

    /// Accepts exactly "HH:mm" (two digits each).
    public init?(string: String) {
        let parts = string.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].count == 2, parts[1].count == 2,
              parts[0].allSatisfy(Self.isDigit), parts[1].allSatisfy(Self.isDigit),
              let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        self.init(hour: hour, minute: minute)
    }

    private static func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }

    public var string: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public var minutesSinceMidnight: Int { hour * 60 + minute }
}
