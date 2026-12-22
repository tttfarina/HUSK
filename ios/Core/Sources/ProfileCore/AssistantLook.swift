import Foundation

// How the person shapes the assistant: a small character of the app. Every choice comes from a closed list
// provided by the app (nothing free, nothing copied). Raw values are stored in the profile: never rename them.

/// Body of the avatar (4 choices).
public enum AvatarShape: String, CaseIterable, Codable, Sendable, Identifiable {
    case circle, squircle, drop, cloud
    public var id: String { rawValue }
    public static let `default` = AvatarShape.circle
}

/// Colour of the avatar (8 soft tints). The drawing of each tint lives in the app's design system.
public enum AvatarColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case coral, apricot, butter, mint, sky, lilac, rose, sage
    public var id: String { rawValue }
    public static let `default` = AvatarColor.apricot
}

/// Face, that is the expression (4 choices).
public enum AvatarFace: String, CaseIterable, Codable, Sendable, Identifiable {
    case smile, calm, joy, wink
    public var id: String { rawValue }
    public static let `default` = AvatarFace.smile
}

/// Accessory: none, or one of five small drawings.
public enum AvatarAccessory: String, CaseIterable, Codable, Sendable, Identifiable {
    case none, leaf, glasses, bow, star, flower
    public var id: String { rawValue }
    public static let `default` = AvatarAccessory.none
}

/// Tone of the assistant's fixed sentences (closed choice).
public enum AssistantTone: String, CaseIterable, Codable, Sendable, Identifiable {
    case warm, neutral, concise
    public var id: String { rawValue }
    public static let `default` = AssistantTone.warm
}

/// Everything the person chose for the assistant. Unknown or missing values fall back to the defaults.
public struct AssistantLook: Equatable, Codable, Sendable {
    public var shape: AvatarShape
    public var color: AvatarColor
    public var face: AvatarFace
    public var accessory: AvatarAccessory
    public var tone: AssistantTone

    public init(
        shape: AvatarShape = .default, color: AvatarColor = .default, face: AvatarFace = .default,
        accessory: AvatarAccessory = .default, tone: AssistantTone = .default
    ) {
        self.shape = shape
        self.color = color
        self.face = face
        self.accessory = accessory
        self.tone = tone
    }

    public static let `default` = AssistantLook()
}

extension Profile {
    /// The assistant's look, read from the optional raw fields (nil or unknown = default).
    public var assistantLook: AssistantLook {
        get {
            AssistantLook(
                shape: assistantShapeRaw.flatMap(AvatarShape.init(rawValue:)) ?? .default,
                color: assistantColorRaw.flatMap(AvatarColor.init(rawValue:)) ?? .default,
                face: assistantFaceRaw.flatMap(AvatarFace.init(rawValue:)) ?? .default,
                accessory: assistantAccessoryRaw.flatMap(AvatarAccessory.init(rawValue:)) ?? .default,
                tone: assistantToneRaw.flatMap(AssistantTone.init(rawValue:)) ?? .default)
        }
        set {
            assistantShapeRaw = newValue.shape.rawValue
            assistantColorRaw = newValue.color.rawValue
            assistantFaceRaw = newValue.face.rawValue
            assistantAccessoryRaw = newValue.accessory.rawValue
            assistantToneRaw = newValue.tone.rawValue
        }
    }
}
