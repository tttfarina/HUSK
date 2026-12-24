import Foundation

// The small spirit of the app (the assistant): what it is made of, its colour, its eyes. Closed lists drawn by the
// app. Raw values are stored in the profile: never rename them.

public enum SpiritNature: String, CaseIterable, Codable, Sendable, Identifiable {
    case flame, drop, sprout, cloud, moon, pebbles
    public var id: String { rawValue }

    /// The colour proposed when the person picks this nature.
    public var naturalTint: SpiritTint {
        switch self {
        case .flame: return .ember
        case .drop: return .mist
        case .sprout: return .moss
        case .cloud: return .plum
        case .moon: return .honey
        case .pebbles: return .ash
        }
    }
}

public enum SpiritTint: String, CaseIterable, Codable, Sendable, Identifiable {
    case ember, honey, moss, mist, plum, ash
    public var id: String { rawValue }
}

public enum SpiritEyes: String, CaseIterable, Codable, Sendable, Identifiable {
    case round, attentive, peaceful
    public var id: String { rawValue }
}

public struct SpiritLook: Equatable, Hashable, Codable, Sendable {
    public var nature: SpiritNature
    public var tint: SpiritTint
    public var eyes: SpiritEyes

    public init(nature: SpiritNature = .flame, tint: SpiritTint = .ember, eyes: SpiritEyes = .round) {
        self.nature = nature
        self.tint = tint
        self.eyes = eyes
    }

    /// Names offered at the first meeting.
    public static let nameSuggestions = ["Hibi", "Kumo", "Ako", "Nori"]
}

extension Profile {
    /// Read from the optional raw fields (nil or unknown = default).
    public var spirit: SpiritLook {
        get {
            SpiritLook(
                nature: spiritNatureRaw.flatMap(SpiritNature.init(rawValue:)) ?? .flame,
                tint: spiritTintRaw.flatMap(SpiritTint.init(rawValue:)) ?? .ember,
                eyes: spiritEyesRaw.flatMap(SpiritEyes.init(rawValue:)) ?? .round)
        }
        set {
            spiritNatureRaw = newValue.nature.rawValue
            spiritTintRaw = newValue.tint.rawValue
            spiritEyesRaw = newValue.eyes.rawValue
        }
    }
}

/// The very light season decoration. It changes by itself with the date; one switch turns it off.
public enum Season: String, CaseIterable, Sendable {
    case none, christmas, spring, summer, autumn, halloween

    public static func current(on date: Date, calendar: Calendar = .current) -> Season {
        let parts = calendar.dateComponents([.month, .day], from: date)
        switch (parts.month ?? 1) * 100 + (parts.day ?? 1) {
        case 1201..., ...106: return .christmas
        case ..<301: return .none
        case ..<601: return .spring
        case ..<922: return .summer
        case 1020...1101: return .halloween
        default: return .autumn
        }
    }
}
