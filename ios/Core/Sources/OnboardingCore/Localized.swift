import Foundation

/// The languages the welcome catalogue is written in.
public enum OnboardingLanguage: String, Sendable, CaseIterable {
    case fr
    case en

    /// French for any "fr" code (fr, fr-FR, fr_CA...), English otherwise.
    public init(code: String?) {
        let lowered = code?.lowercased() ?? ""
        self = lowered.hasPrefix("fr") ? .fr : .en
    }
}

/// A value written once per supported language.
public struct Localized<Value: Hashable & Sendable>: Hashable, Sendable {
    public let fr: Value
    public let en: Value

    public init(fr: Value, en: Value) {
        self.fr = fr
        self.en = en
    }

    public subscript(language: OnboardingLanguage) -> Value {
        switch language {
        case .fr: return fr
        case .en: return en
        }
    }
}
