import Foundation
import OnboardingCore
import PlanCore
import ProfileCore

/// The language the app is displayed in, not the device's first language.
enum AppLanguage {
    static var current: OnboardingLanguage {
        OnboardingLanguage(code: Bundle.main.preferredLocalizations.first)
    }
}

/// What the plan journey needs, built once in `AppStorage`. Nil in `OrganizerServices` when the banks
/// could not be read: the app then keeps the old simple first action and hides "My plans".
@MainActor
struct PlanServices {
    let planStore: PlanStore
    let bank: Bank
    /// Local rules today. Later: `GuardedPlanSelector(primary: <AI selector>)`, same journey.
    let selector: any PlanSelector

    /// `familyID`: the plan family already found while the goal was typed (completion), if any.
    func makeJourney(goal: String, suggestionID: String?, profile: Profile?, familyID: String? = nil) -> PlanJourneyModel {
        PlanJourneyModel(
            bank: bank, selector: selector, store: planStore, goalText: goal, goalSuggestionID: suggestionID,
            preferredFamilyID: familyID,
            profileFacts: profile.map(ProfileFacts.answers(from:)) ?? [:], language: AppLanguage.current)
    }
}

/// Keeps an interrupted journey on the device (UserDefaults) so it can be resumed. Cleared when it ends.
enum JourneyPersistence {
    static func load(key: String, goal: String) -> JourneySnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let snapshot = try? JSONDecoder().decode(JourneySnapshot.self, from: data),
              snapshot.goalText == goal else { return nil }
        return snapshot
    }

    static func save(_ snapshot: JourneySnapshot, key: String) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func clear(key: String) {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
