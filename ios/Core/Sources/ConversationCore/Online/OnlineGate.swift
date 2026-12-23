import Foundation
import Observation

/// Tells whether the phone has a network. A guess, not a promise: a call that fails is handled anyway.
@MainActor
public protocol OnlineReachability: AnyObject {
    var isOnline: Bool { get }
}

/// A reachability that never changes (tests, previews).
@MainActor
public final class FixedReachability: OnlineReachability {
    public var isOnline: Bool
    public init(isOnline: Bool = true) { self.isOnline = isOnline }
}

/// Where the "Assistant en ligne" switch is remembered.
public protocol OnlineSwitchStorage {
    func loadEnabled() -> Bool?
    func saveEnabled(_ value: Bool)
}

public struct UserDefaultsSwitchStorage: OnlineSwitchStorage {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "assistant.online.enabled") {
        self.defaults = defaults
        self.key = key
    }

    public func loadEnabled() -> Bool? { defaults.object(forKey: key) as? Bool }
    public func saveEnabled(_ value: Bool) { defaults.set(value, forKey: key) }
}

/// Decides, turn after turn, whether the online assistant may be asked: every condition must hold. Also remembers
/// what the last calls taught (allowance used up, service busy) so that the next sentences are answered locally at
/// once instead of waiting for another failure.
@MainActor
@Observable
public final class OnlineGate {
    public enum Status: Equatable, Sendable {
        /// No server address in the build: the online assistant does not exist for this build.
        case notConfigured
        /// The person has not accepted (or must accept again).
        case needsConsent
        /// The person switched it off.
        case disabled
        case offline
        /// The allowance of the day is used up.
        case quotaReached
        /// The server paused the online assistant until tomorrow (too many requests outside its domain). The local
        /// assistant keeps answering; `assistantPausedMessage` is the fixed sentence of the server, when it gave one.
        case assistantPaused
        /// The service did not answer well a moment ago: not asked for a short while.
        case paused
        case active
    }

    /// Pauses after a failure, in seconds.
    public static let networkPause: TimeInterval = 15
    public static let unavailablePause: TimeInterval = 45
    public static let rateLimitPause: TimeInterval = 60
    public static let versionPause: TimeInterval = 3600
    public static let maxPause: TimeInterval = 600
    /// The longest pause the server may ask for when it pauses the assistant (a day and a half).
    public static let maxAssistantPause: TimeInterval = 129_600

    public let isConfigured: Bool
    public let consent: OnlineConsent
    /// Online calls left today, when the server said it.
    public private(set) var quotaRemaining: Int?
    public private(set) var pausedUntil: Date?
    public private(set) var quotaReachedUntil: Date?
    /// Until when the server keeps the online assistant paused (`assistant_paused`), and its fixed sentence.
    public private(set) var assistantPausedUntil: Date?
    public private(set) var assistantPausedMessage: String?

    @ObservationIgnored private let reachability: any OnlineReachability
    @ObservationIgnored private let switchStorage: any OnlineSwitchStorage
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    private var enabledValue: Bool

    public init(
        isConfigured: Bool, consent: OnlineConsent, reachability: any OnlineReachability,
        switchStorage: any OnlineSwitchStorage = UserDefaultsSwitchStorage(), now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.isConfigured = isConfigured
        self.consent = consent
        self.reachability = reachability
        self.switchStorage = switchStorage
        self.now = now
        self.calendar = calendar
        self.enabledValue = switchStorage.loadEnabled() ?? true
    }

    /// The "Assistant en ligne" switch. On by default; it only matters once the consent is given.
    public var isEnabled: Bool {
        get { enabledValue }
        set {
            enabledValue = newValue
            switchStorage.saveEnabled(newValue)
            if newValue { pausedUntil = nil }
        }
    }

    public var status: Status {
        guard isConfigured else { return .notConfigured }
        guard consent.isGranted else { return .needsConsent }
        guard enabledValue else { return .disabled }
        guard reachability.isOnline else { return .offline }
        let current = now()
        if let until = quotaReachedUntil, until > current { return .quotaReached }
        if let until = assistantPausedUntil, until > current { return .assistantPaused }
        if let until = pausedUntil, until > current { return .paused }
        return .active
    }

    public var canUseOnline: Bool { status == .active }

    // MARK: What the calls taught

    public func noteSuccess(quotaRemaining remaining: Int?) {
        pausedUntil = nil
        quotaReachedUntil = nil
        assistantPausedUntil = nil
        assistantPausedMessage = nil
        quotaRemaining = remaining
        // The server says none is left: no need to ask again before tomorrow.
        if remaining == 0 { quotaReachedUntil = startOfNextDay() }
    }

    public func noteFailure(_ failure: OnlineFailure) {
        switch failure {
        case .quota:
            quotaRemaining = 0
            quotaReachedUntil = startOfNextDay()
        case .paused(let message, let after):
            // Until the end of the day (the server pauses until midnight UTC), or as long as it says, at most a day and a half.
            let seconds = after.map { min(max(TimeInterval($0), 1), Self.maxAssistantPause) }
            assistantPausedUntil = seconds.map { now().addingTimeInterval($0) } ?? startOfNextDay()
            assistantPausedMessage = message
        case .rateLimited(let after):
            pause(after.map { TimeInterval($0) } ?? Self.rateLimitPause)
        case .unavailable(let after):
            pause(after.map { TimeInterval($0) } ?? Self.unavailablePause)
        case .network:
            pause(Self.networkPause)
        case .invalidResponse, .unauthorized, .rejected:
            pause(Self.unavailablePause)
        case .unsupportedVersion:
            pause(Self.versionPause)
        case .consentRequired, .privateContent:
            // Not a failure of the service: the caller deals with it.
            break
        }
    }

    private func pause(_ seconds: TimeInterval) {
        let capped = seconds == Self.versionPause ? seconds : min(seconds, Self.maxPause)
        pausedUntil = now().addingTimeInterval(max(capped, 1))
    }

    private func startOfNextDay() -> Date {
        let start = calendar.startOfDay(for: now())
        return calendar.date(byAdding: .day, value: 1, to: start) ?? now().addingTimeInterval(86_400)
    }

    /// Forgets what the calls taught (the person pressed "try again").
    public func resetPauses() {
        pausedUntil = nil
        quotaReachedUntil = nil
        assistantPausedUntil = nil
        assistantPausedMessage = nil
    }
}
