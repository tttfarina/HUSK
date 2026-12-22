import Foundation
import Observation
import ProfileCore

/// The four introduction pages, in order. Texts and drawings live in the app (String Catalog, DesignSystem).
public enum IntroPage: Int, CaseIterable, Sendable {
    case assistant
    case calmDay
    case ownPace
    case yourData

    /// Stable id, also the suffix of the catalogue keys (`intro.<id>.title`, `intro.<id>.body`).
    public var id: String {
        switch self {
        case .assistant: return "assistant"
        case .calmDay: return "calmDay"
        case .ownPace: return "ownPace"
        case .yourData: return "yourData"
        }
    }
}

/// Navigation through the introduction pages, and the "seen" mark kept on the profile (`introSeenAt`).
/// No UI code, no network. Used for the first launch and again for "See the introduction again".
@MainActor
@Observable
public final class IntroductionFlow {
    public let profile: Profile
    public private(set) var page: IntroPage
    /// True when read again from the settings: finishing then leaves the saved date as it is.
    public let isReplay: Bool

    @ObservationIgnored private let store: ProfileStore
    @ObservationIgnored private let now: () -> Date

    public init(profile: Profile, store: ProfileStore, isReplay: Bool = false, now: @escaping () -> Date = Date.init) {
        self.profile = profile
        self.store = store
        self.isReplay = isReplay
        self.now = now
        self.page = .assistant
    }

    /// Shown once, before the short welcome, to someone who has not seen it and has not started the welcome yet.
    /// A profile that is already completed, or whose welcome was started (someone updating the app), never gets it.
    public static func isNeeded(for profile: Profile) -> Bool {
        profile.introSeenAt == nil
            && !profile.isOnboarded
            && profile.welcomeStepRaw == nil
            && profile.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var pages: [IntroPage] { IntroPage.allCases }
    public var index: Int { page.rawValue }
    public var isFirst: Bool { page == .assistant }
    public var isLast: Bool { page == pages.last }

    /// Moves to the next page; on the last page, finishes (the caller then leaves the introduction).
    /// Returns true when the introduction is over.
    @discardableResult
    public func next() throws -> Bool {
        guard let following = IntroPage(rawValue: page.rawValue + 1) else {
            try markSeen()
            return true
        }
        page = following
        return false
    }

    public func previous() {
        if let before = IntroPage(rawValue: page.rawValue - 1) { page = before }
    }

    /// Jumps to a page (a swipe in the pager).
    public func show(_ target: IntroPage) { page = target }

    /// "Skip": counts as seen, so it does not come back by itself.
    public func skip() throws { try markSeen() }

    private func markSeen() throws {
        guard !isReplay, profile.introSeenAt == nil else { return }
        profile.introSeenAt = now()
        try store.save(profile)
    }
}
