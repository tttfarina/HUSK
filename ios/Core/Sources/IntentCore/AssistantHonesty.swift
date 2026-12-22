import Foundation
import OnboardingCore

/// The honest answer to "are you an AI?" / "how do you work?". Fixed sentences (fr and en), so nothing here is
/// improvised: the assistant is a character of the app, its ideas come from prepared suggestions, and a language-model
/// service may be used only if the person allows it (see docs/specs/assistant-evenements.md, transparency rule).
public enum AssistantHonesty {
    public static let answer = Localized(
        fr: "Je suis l'assistant intégré à l'app. Mes idées viennent de suggestions préparées, et parfois d'un service d'intelligence artificielle si tu l'autorises.",
        en: "I'm the assistant built into the app. My ideas come from prepared suggestions, and sometimes from an artificial intelligence service if you allow it.")

    public static func text(language: OnboardingLanguage) -> String { answer[language] }
}
