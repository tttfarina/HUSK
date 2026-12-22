import Foundation

/// The two languages of the app, for dictation and spoken replies. Kept here (not imported from another module)
/// so VoiceCore has no dependency.
public enum VoiceLanguage: String, Sendable, CaseIterable {
    case fr
    case en

    /// French for any "fr" code (fr, fr-FR, fr_CA...), English otherwise.
    public init(code: String?) {
        let lowered = code?.lowercased() ?? ""
        self = lowered.hasPrefix("fr") ? .fr : .en
    }

    /// The locale handed to the recogniser and to the synthesiser (BCP 47).
    public var localeIdentifier: String {
        switch self {
        case .fr: return "fr-FR"
        case .en: return "en-US"
        }
    }
}
