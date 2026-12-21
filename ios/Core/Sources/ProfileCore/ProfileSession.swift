import Foundation
import Observation

/// The profile in use by the app, and what to show: the questionnaire until it is completed,
/// then the normal app. Also owns the "delete everything" action so the app never keeps
/// a reference to a deleted profile.
@MainActor
@Observable
public final class ProfileSession {
    public let store: ProfileStore
    public private(set) var profile: Profile
    public private(set) var questionnaire: ProfileQuestionnaire

    @ObservationIgnored private let now: () -> Date

    public init(store: ProfileStore, now: @escaping () -> Date = Date.init) throws {
        let profile = try store.loadOrCreate()
        self.store = store
        self.now = now
        self.profile = profile
        self.questionnaire = ProfileQuestionnaire(profile: profile, store: store, now: now)
    }

    /// True until the questionnaire is completed (a half-filled one is resumed, not restarted).
    public var needsOnboarding: Bool { !profile.isOnboarded }

    /// Removes the profile from the device, then starts again from an empty one.
    public func deleteEverything() throws {
        try store.deleteAll()
        let fresh = try store.loadOrCreate()
        profile = fresh
        questionnaire = ProfileQuestionnaire(profile: fresh, store: store, now: now)
    }
}
