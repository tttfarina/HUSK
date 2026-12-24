import Foundation
import Security

// The session of Supabase Auth of this installation. Anonymous by default (no e-mail, no password, no name); it becomes
// the session of an account when the person creates one or signs in. The access token and the refresh token live in the
// Keychain (never in UserDefaults), and are renewed automatically.

/// What is kept between launches.
public struct StoredSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    /// The address of the account. Nil for an anonymous session.
    public var email: String?

    public init(accessToken: String, refreshToken: String, expiresAt: Date, email: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.email = email
    }
}

/// Where the session is kept. The real one is the Keychain; tests use the memory.
public protocol SessionStore: Sendable {
    func load() -> StoredSession?
    func save(_ session: StoredSession) throws
    func delete()
}

public enum SessionStoreError: Error, Equatable, Sendable {
    case keychain(Int32)
}

/// The Keychain: the item is only readable after the first unlock and never leaves this device (no iCloud sync, not
/// in backups restored on another device).
public struct KeychainSessionStore: SessionStore {
    private let service: String
    private let account: String

    public init(service: String = "app.husk.online-assistant", account: String = "supabase-anonymous-session") {
        self.service = service
        self.account = account
    }

    private var identity: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func load() -> StoredSession? {
        var query = identity
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    public func save(_ session: StoredSession) throws {
        let data = try JSONEncoder().encode(session)
        var status = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = identity
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SessionStoreError.keychain(status) }
    }

    public func delete() {
        SecItemDelete(identity as CFDictionary)
    }
}

/// For tests (and previews): nothing is written anywhere.
public final class InMemorySessionStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: StoredSession?

    public init(session: StoredSession? = nil) { self.session = session }

    public func load() -> StoredSession? {
        lock.lock(); defer { lock.unlock() }
        return session
    }

    public func save(_ session: StoredSession) throws {
        lock.lock(); defer { lock.unlock() }
        self.session = session
    }

    public func delete() {
        lock.lock(); defer { lock.unlock() }
        session = nil
    }
}

/// The account of this installation, as the app shows it.
public struct AccountStatus: Equatable, Sendable {
    public let email: String
    /// The server no longer accepts this session (password changed elsewhere, long absence): sign in again.
    public let needsSignIn: Bool

    public init(email: String, needsSignIn: Bool) {
        self.email = email
        self.needsSignIn = needsSignIn
    }
}

/// Gives a valid access token, creating the anonymous session the first time and renewing it before it expires.
/// One renewal at a time: concurrent callers wait for the same one.
///
/// An anonymous session that is refused is replaced by a new one: nobody notices. The session of an account never is:
/// the person would lose their account without a word. It waits for them to sign in again.
public actor OnlineSession {
    /// A token is renewed when it has less than this many seconds left.
    static let renewalMargin: TimeInterval = 60

    private let auth: AuthClient
    private let store: any SessionStore
    private let now: @Sendable () -> Date
    private var current: StoredSession?
    private var inFlight: Task<StoredSession, Error>?
    /// Changes when the session is replaced or forgotten: a renewal that began before must not bring the old one back.
    private var generation = 0

    public init(
        configuration: OnlineConfiguration, transport: any OnlineTransport, store: any SessionStore,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.auth = AuthClient(configuration: configuration, transport: transport, now: now)
        self.store = store
        self.now = now
        self.current = store.load()
    }

    /// A token valid for at least a minute.
    public func accessToken() async throws -> String {
        if let session = current, session.expiresAt.timeIntervalSince(now()) > Self.renewalMargin {
            return session.accessToken
        }
        return try await renewed().accessToken
    }

    /// The server refused the token (401): renew it, even if it looked valid.
    public func accessTokenAfterRejection(of rejected: String) async throws -> String {
        // Another caller may have renewed it already.
        if let session = current, session.accessToken != rejected,
           session.expiresAt.timeIntervalSince(now()) > Self.renewalMargin {
            return session.accessToken
        }
        return try await renewed().accessToken
    }

    /// The session of an account replaces the one of this installation.
    public func adopt(_ session: StoredSession) {
        replace(with: session)
        try? store.save(session)
    }

    /// Forgets the session of this installation (the next call creates a new anonymous one).
    public func forget() {
        replace(with: nil)
        store.delete()
    }

    public var hasSession: Bool { current != nil }

    /// Nil without an account.
    public var account: AccountStatus? {
        guard let session = current, let email = session.email else { return nil }
        return AccountStatus(email: email, needsSignIn: session.refreshToken.isEmpty)
    }

    /// Asks for a new token now, to read what changed on the server (an address that has just been confirmed).
    @discardableResult
    public func renew() async throws -> String { try await renewed().accessToken }

    // MARK: Renewal

    private func replace(with session: StoredSession?) {
        generation += 1
        inFlight?.cancel()
        inFlight = nil
        current = session
    }

    private func renewed() async throws -> StoredSession {
        let started = generation
        if let inFlight {
            do {
                let session = try await inFlight.value
                guard generation == started else { throw OnlineFailure.unavailable(retryAfter: nil) }
                return session
            } catch let failure as AuthFailure {
                throw failure.onlineFailure
            }
        }
        let previous = current
        if let previous, previous.email != nil, previous.refreshToken.isEmpty { throw OnlineFailure.unauthorized }
        let task = Task<StoredSession, Error> { [auth] in
            if let previous, !previous.refreshToken.isEmpty {
                do {
                    return try await auth.refresh(previous)
                } catch let failure as AuthFailure where failure == .sessionRefused && previous.email == nil {
                    // An anonymous session that is no longer valid: start again with a new one.
                }
            }
            return try await auth.signUpAnonymously()
        }
        inFlight = task
        do {
            let session = try await task.value
            guard generation == started else { throw OnlineFailure.unavailable(retryAfter: nil) }
            current = session
            inFlight = nil
            try? store.save(session)
            return session
        } catch {
            guard generation == started else { throw OnlineFailure.unavailable(retryAfter: nil) }
            inFlight = nil
            if let failure = error as? AuthFailure {
                if failure == .sessionRefused, var ended = previous, ended.email != nil {
                    ended.refreshToken = ""
                    ended.expiresAt = .distantPast
                    current = ended
                    try? store.save(ended)
                }
                throw failure.onlineFailure
            }
            throw error
        }
    }
}
