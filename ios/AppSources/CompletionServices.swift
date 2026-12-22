import Foundation
import CompletionCore
import ProfileCore

/// What the profile may tell the completion: closed values only (never the name or the birth date).
/// An empty list means "not answered", so it becomes nil (unknown), not an empty answer.
extension CompletionProfile {
    init(profile: Profile) {
        self.init(
            situation: profile.situationRaw.isEmpty ? nil : profile.situationRaw,
            childrenCount: profile.childrenCountRaw,
            energyPeak: profile.energyPeakRaw,
            difficulties: profile.difficultiesRaw.isEmpty ? nil : profile.difficultiesRaw)
    }
}

/// Builds the helper of the "I'd like to..." field. Nil when the banks could not be read: the screens then keep
/// the previous simple suggestion list, so a broken bank never blocks the app.
@MainActor
enum CompletionServices {
    private static let recentsKey = "completion.recent.ids"

    /// The banks are read and validated once.
    private static let banks: (completions: CompletionBank, refinement: RefinementBank)? = try? CompletionBankLoader.loadBundled()

    static func makeAssistant(profile: Profile?) -> CompletionAssistant? {
        guard let banks else { return nil }
        let saved = UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
        return CompletionAssistant(
            completions: banks.completions,
            refinement: banks.refinement,
            language: AppLanguage.current,
            recentIDs: saved,
            profile: { profile.map(CompletionProfile.init(profile:)) },
            hour: { Calendar.current.component(.hour, from: Date()) },
            // Only ids of the bank are kept, on the device, to lift recent choices slightly.
            onRecentsChanged: { UserDefaults.standard.set($0, forKey: recentsKey) })
    }
}
