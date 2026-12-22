import Foundation
import OnboardingCore
import ProfileCore

/// When a message is shown on the Progression screen.
public enum EncouragementContext: String, CaseIterable, Sendable {
    /// Nothing done yet: a gentle invitation, never a reproach.
    case firstSteps
    /// An action was done today or yesterday.
    case active
    /// A few days without action: the element rests. Reassuring, nothing is lost.
    case resting
    /// A stage was just reached.
    case stageUp
}

/// The fixed bank of encouraging sentences, in French and English, for each tone of the assistant.
/// Nothing is generated: the sentence is picked by a number (deterministic) in a list written in advance.
/// These sentences are the words of the app's character; none of them claims to come from an AI or a calculation,
/// none mentions a delay, a streak that breaks or something "missed".
public enum EncouragementBank {
    /// Number of variants per context and tone.
    public static let variantsPerTone = 2

    /// The context to show for a state. `justAdvanced` is true right after a stage was reached.
    public static func context(
        for state: ProgressState, justAdvanced: Bool = false, now: Date, calendar: Calendar = .current
    ) -> EncouragementContext {
        if justAdvanced { return .stageUp }
        if state.activeDays == 0 { return .firstSteps }
        return state.pose(now: now, calendar: calendar) == .resting ? .resting : .active
    }

    /// One sentence. `seed` chooses the variant (any integer; the same seed always gives the same sentence).
    public static func message(
        _ context: EncouragementContext, tone: AssistantTone, language: OnboardingLanguage, seed: Int
    ) -> String {
        let list = variants(context, tone: tone)
        let index = ((seed % list.count) + list.count) % list.count
        return list[index][language]
    }

    /// Every variant of a context and tone.
    public static func variants(_ context: EncouragementContext, tone: AssistantTone) -> [Localized<String>] {
        switch (context, tone) {
        case (.firstSteps, .warm):
            return [
                Localized(fr: "La graine est prête. Chaque petit pas la fait pousser.",
                          en: "Your seed is ready. Every small step helps it grow."),
                Localized(fr: "Quand tu veux, une première action suffit pour la réveiller.",
                          en: "Whenever you like, one small action is enough to wake it up.")
            ]
        case (.firstSteps, .neutral):
            return [
                Localized(fr: "Une première action fait germer la graine.",
                          en: "A first action makes the seed sprout."),
                Localized(fr: "La croissance suit les jours où tu agis.",
                          en: "Growth follows the days you take action.")
            ]
        case (.firstSteps, .concise):
            return [
                Localized(fr: "Une action, et ça germe.", en: "One action, and it sprouts."),
                Localized(fr: "Sans pression.", en: "No rush.")
            ]
        case (.active, .warm):
            return [
                Localized(fr: "Bravo, ça grandit grâce à toi aujourd'hui.",
                          en: "Well done, it grows thanks to you today."),
                Localized(fr: "Tu avances à ton rythme, et ça se voit.",
                          en: "You move at your own pace, and it shows.")
            ]
        case (.active, .neutral):
            return [
                Localized(fr: "Un jour actif de plus. La croissance continue.",
                          en: "One more active day. Growth continues."),
                Localized(fr: "Ton élément avance avec tes actions.",
                          en: "Your element grows with your actions.")
            ]
        case (.active, .concise):
            return [
                Localized(fr: "Un jour de plus.", en: "One more day."),
                Localized(fr: "Ça pousse.", en: "Growing.")
            ]
        case (.resting, .warm):
            return [
                Localized(fr: "Ça se repose tranquillement. Tout sera là quand tu voudras.",
                          en: "It is resting quietly. Everything will be here whenever you like."),
                Localized(fr: "Rien ne se perd. Ça t'attend avec le sourire.",
                          en: "Nothing is lost. It is waiting for you with a smile.")
            ]
        case (.resting, .neutral):
            return [
                Localized(fr: "Pause en cours. Tout est conservé.",
                          en: "On a break. Everything is kept."),
                Localized(fr: "Aucune pression : reprends quand tu veux.",
                          en: "No pressure: pick it up whenever you like.")
            ]
        case (.resting, .concise):
            return [
                Localized(fr: "Pause douce.", en: "A gentle pause."),
                Localized(fr: "Tout est gardé.", en: "Everything is kept.")
            ]
        case (.stageUp, .warm):
            return [
                Localized(fr: "Regarde, ça a grandi ! Bravo pour ta régularité.",
                          en: "Look, it grew! Well done for showing up."),
                Localized(fr: "Une nouvelle étape, et tu y es pour beaucoup.",
                          en: "A new stage, and you made it happen.")
            ]
        case (.stageUp, .neutral):
            return [
                Localized(fr: "Nouveau stade atteint.", en: "New stage reached."),
                Localized(fr: "La croissance a franchi une étape.", en: "Growth reached a new stage.")
            ]
        case (.stageUp, .concise):
            return [
                Localized(fr: "Nouveau stade !", en: "New stage!"),
                Localized(fr: "Ça a grandi.", en: "It grew.")
            ]
        }
    }
}
