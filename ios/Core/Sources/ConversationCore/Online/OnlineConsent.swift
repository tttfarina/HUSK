import Foundation
import Observation

/// What the person decided about sending their sentences to the online assistant, kept on the phone.
public struct ConsentRecord: Codable, Equatable, Sendable {
    public var granted: Bool
    /// The version of the policy text that was shown when the person decided.
    public var policyVersion: String
    public var decidedAt: Date
    /// The server has been told this decision (`PUT /v1/consents`). When false, it is sent again before the next call.
    public var serverInSync: Bool

    public init(granted: Bool, policyVersion: String, decidedAt: Date, serverInSync: Bool) {
        self.granted = granted
        self.policyVersion = policyVersion
        self.decidedAt = decidedAt
        self.serverInSync = serverInSync
    }
}

public protocol ConsentStorage {
    func load() -> ConsentRecord?
    func save(_ record: ConsentRecord)
    func clear()
}

/// UserDefaults holds the decision (it is not a secret: a yes or a no and a date).
public struct UserDefaultsConsentStorage: ConsentStorage {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "assistant.online.consent") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> ConsentRecord? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ConsentRecord.self, from: $0) }
    }

    public func save(_ record: ConsentRecord) {
        if let data = try? JSONEncoder().encode(record) { defaults.set(data, forKey: key) }
    }

    public func clear() { defaults.removeObject(forKey: key) }
}

public enum ConsentState: Equatable, Sendable {
    /// Never asked.
    case notAsked
    case granted
    /// Refused or withdrawn. Never asked again on its own: the person can change their mind in the settings.
    case declined
    /// Granted for an older policy text: asked again, because what is sent or kept may have changed.
    case outdated
}

/// The consent to send text to the online assistant. Local first: the decision takes effect on the phone at once (a
/// "no" stops everything immediately, even offline); the server is told right after, and again later if that failed.
@MainActor
@Observable
public final class OnlineConsent {
    public let policyVersion: String
    public private(set) var record: ConsentRecord?
    /// What the server answered the last time it was asked (the settings show it).
    public private(set) var serverConsent: ServerConsent?
    public private(set) var isSyncing = false
    /// The last attempt to tell the server failed (it will be retried).
    public private(set) var syncFailed = false

    @ObservationIgnored private let storage: any ConsentStorage
    @ObservationIgnored private let api: (any OnlineAPI)?
    @ObservationIgnored private let now: () -> Date

    public init(
        storage: any ConsentStorage, policyVersion: String = OnlineConfiguration.defaultPolicyVersion,
        api: (any OnlineAPI)? = nil, now: @escaping () -> Date = Date.init
    ) {
        self.storage = storage
        self.policyVersion = policyVersion
        self.api = api
        self.now = now
        self.record = storage.load()
    }

    public var state: ConsentState {
        guard let record else { return .notAsked }
        guard record.granted else { return .declined }
        return record.policyVersion == policyVersion ? .granted : .outdated
    }

    public var isGranted: Bool { state == .granted }

    // MARK: Decisions

    /// "Accept": effective at once, then told to the server. Returns whether the server now knows.
    @discardableResult
    public func accept() async -> Bool {
        decide(granted: true)
        return await syncToServer()
    }

    /// "Refuse" or "Withdraw": effective at once, then told to the server. Everything keeps working locally.
    @discardableResult
    public func decline() async -> Bool {
        decide(granted: false)
        return await syncToServer()
    }

    private func decide(granted: Bool) {
        // A first refusal has nothing to tell the server (it has no consent by default).
        let wasGranted = record?.granted == true
        let inSync = !granted && !wasGranted
        let value = ConsentRecord(
            granted: granted, policyVersion: policyVersion, decidedAt: now(), serverInSync: inSync)
        record = value
        storage.save(value)
    }

    // MARK: Server

    /// Tells the server the current decision if it does not know it yet. True when the server is up to date.
    @discardableResult
    public func syncToServer() async -> Bool {
        guard let current = record else { return false }
        if current.serverInSync { return true }
        guard let api else { return false }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await api.putConsent(granted: current.granted, policyVersion: current.policyVersion)
            // The decision may have changed while waiting: only mark the one that was sent.
            if var latest = record, latest.granted == current.granted, latest.policyVersion == current.policyVersion {
                latest.serverInSync = true
                record = latest
                storage.save(latest)
            }
            syncFailed = false
            return true
        } catch {
            syncFailed = true
            return false
        }
    }

    /// Reads what the server has on record (`GET /v1/consents`). If it disagrees with the phone (a new anonymous
    /// session after a reset, for instance), the phone's decision is sent again: the phone is the reference.
    public func refreshFromServer() async {
        guard let api else { return }
        do {
            let server = try await api.fetchConsent()
            serverConsent = server
            if var local = record, local.serverInSync, local.granted != server.granted {
                local.serverInSync = false
                record = local
                storage.save(local)
            }
            if record?.serverInSync == false { await syncToServer() }
        } catch {
            // Offline or busy: nothing changes, the settings keep what they know.
        }
    }

    /// Another account, or none any more: the server does not know the decision of this phone for that person. It is sent
    /// again before the next call.
    public func personChanged() {
        serverConsent = nil
        guard var local = record, local.serverInSync else { return }
        local.serverInSync = false
        record = local
        storage.save(local)
    }

    /// Forgets the local decision (used when the person erases everything).
    public func forgetLocalDecision() {
        record = nil
        serverConsent = nil
        storage.clear()
    }
}
