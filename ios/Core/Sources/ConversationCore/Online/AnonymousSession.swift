import Foundation
import Security

// An anonymous session of Supabase Auth, one per installation: no e-mail, no password, no name. The access token and
// the refresh token live in the Keychain (never in UserDefaults), and are renewed automatically.

/// What is kept between launches.
public struct StoredSession: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date

    public init(accessToken: String, refreshToken: String, expiresAt: Date) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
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

private struct WireSession: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int?
    let expiresAt: Double?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case expiresAt = "expires_at"
    }
}

/// Gives a valid access token, creating the anonymous session the first time and renewing it before it expires.
/// One renewal at a time: concurrent callers wait for the same one.
public actor AnonymousSession {
    /// A token is renewed when it has less than this many seconds left.
    static let renewalMargin: TimeInterval = 60

    private let configuration: OnlineConfiguration
    private let transport: any OnlineTransport
    private let store: any SessionStore
    private let now: @Sendable () -> Date
    private var current: StoredSession?
    private var inFlight: Task<StoredSession, Error>?

    public init(
        configuration: OnlineConfiguration, transport: any OnlineTransport, store: any SessionStore,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.transport = transport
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

    /// Forgets the session of this installation (the next call creates a new anonymous one).
    public func forget() {
        inFlight?.cancel()
        inFlight = nil
        current = nil
        store.delete()
    }

    public var hasSession: Bool { current != nil }

    // MARK: Renewal

    private func renewed() async throws -> StoredSession {
        if let inFlight { return try await inFlight.value }
        let previous = current
        let task = Task<StoredSession, Error> { [configuration, transport, now] in
            if let previous, !previous.refreshToken.isEmpty {
                do {
                    return try await Self.refresh(previous, configuration, transport, now)
                } catch OnlineFailure.unauthorized {
                    // The refresh token is no longer valid: start again with a new anonymous session.
                } catch OnlineFailure.rejected {
                }
            }
            return try await Self.signUp(configuration, transport, now)
        }
        inFlight = task
        do {
            let session = try await task.value
            current = session
            inFlight = nil
            try? store.save(session)
            return session
        } catch {
            inFlight = nil
            throw error
        }
    }

    private static func signUp(
        _ configuration: OnlineConfiguration, _ transport: any OnlineTransport, _ now: @Sendable () -> Date
    ) async throws -> StoredSession {
        // An anonymous sign-in: an empty JSON object, no identifier of any kind.
        let request = OnlineHTTPRequest(
            method: "POST", url: configuration.authURL("signup"), headers: headers(configuration),
            body: Data("{}".utf8))
        return try await perform(request, transport, now)
    }

    private static func refresh(
        _ session: StoredSession, _ configuration: OnlineConfiguration, _ transport: any OnlineTransport,
        _ now: @Sendable () -> Date
    ) async throws -> StoredSession {
        var components = URLComponents(url: configuration.authURL("token"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]
        guard let url = components?.url else { throw OnlineFailure.rejected }
        let body = try JSONSerialization.data(withJSONObject: ["refresh_token": session.refreshToken])
        let request = OnlineHTTPRequest(method: "POST", url: url, headers: headers(configuration), body: body)
        return try await perform(request, transport, now)
    }

    private static func headers(_ configuration: OnlineConfiguration) -> [String: String] {
        ["apikey": configuration.publishableKey, "Content-Type": "application/json", "Accept": "application/json"]
    }

    private static func perform(
        _ request: OnlineHTTPRequest, _ transport: any OnlineTransport, _ now: @Sendable () -> Date
    ) async throws -> StoredSession {
        let response: OnlineHTTPResponse
        do {
            response = try await transport.send(request)
        } catch {
            throw OnlineFailure.network
        }
        guard response.status == 200 else {
            switch response.status {
            case 400, 401, 403, 404, 422: throw OnlineFailure.unauthorized
            case 429: throw OnlineFailure.rateLimited(retryAfter: response.headers["retry-after"].flatMap { Int($0) })
            default: throw OnlineFailure.unavailable(retryAfter: nil)
            }
        }
        guard let wire = try? JSONDecoder().decode(WireSession.self, from: response.body),
              !wire.accessToken.isEmpty, !wire.refreshToken.isEmpty else { throw OnlineFailure.invalidResponse }
        let expires: Date
        if let at = wire.expiresAt {
            expires = Date(timeIntervalSince1970: at)
        } else {
            expires = now().addingTimeInterval(TimeInterval(wire.expiresIn ?? 3600))
        }
        return StoredSession(accessToken: wire.accessToken, refreshToken: wire.refreshToken, expiresAt: expires)
    }
}
