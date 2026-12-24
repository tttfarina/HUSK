import Foundation

// The few calls to Supabase Auth, without a library: anonymous session, account with an e-mail and a password, codes
// received by e-mail. Passwords and codes only travel in the body of an HTTPS request; nothing here keeps or logs them.

/// Why Supabase Auth said no, in terms the app understands.
public enum AuthFailure: Error, Equatable, Sendable {
    case network
    case unavailable(retryAfter: Int?)
    case tooManyAttempts(retryAfter: Int?)
    case invalidResponse
    /// The session is over (refused refresh token, deleted person).
    case sessionRefused
    /// Wrong address or wrong password: the server does not say which.
    case wrongCredentials
    case emailTaken
    case invalidEmail
    case emailNotConfirmed
    /// The server could not send to this address.
    case emailNotSent
    case weakPassword
    case samePassword
    /// Wrong or too old.
    case wrongCode

    /// The same thing for the assistant, which only needs to know whether to try again.
    var onlineFailure: OnlineFailure {
        switch self {
        case .network: return .network
        case .unavailable(let retryAfter): return .unavailable(retryAfter: retryAfter)
        case .tooManyAttempts(let retryAfter): return .rateLimited(retryAfter: retryAfter)
        case .invalidResponse: return .invalidResponse
        default: return .unauthorized
        }
    }
}

struct AuthClient: Sendable {
    /// What a code received by e-mail is for.
    enum CodeKind: String, Sendable {
        /// Adds an address to an anonymous session.
        case emailChange = "email_change"
        case recovery
    }

    let configuration: OnlineConfiguration
    let transport: any OnlineTransport
    let now: @Sendable () -> Date

    // MARK: Sessions

    /// An empty JSON object, no identifier of any kind.
    func signUpAnonymously() async throws -> StoredSession {
        try session(from: try await send("POST", "signup", body: [:]), keeping: nil)
    }

    func refresh(_ previous: StoredSession) async throws -> StoredSession {
        do {
            let data = try await send(
                "POST", "token", query: ["grant_type": "refresh_token"], body: ["refresh_token": previous.refreshToken])
            return try session(from: data, keeping: previous.email)
        } catch let failure as AuthFailure {
            switch failure {
            case .network, .unavailable, .tooManyAttempts, .invalidResponse: throw failure
            default: throw AuthFailure.sessionRefused
            }
        }
    }

    func signIn(email: String, password: String) async throws -> StoredSession {
        do {
            let data = try await send(
                "POST", "token", query: ["grant_type": "password"], body: ["email": email, "password": password])
            return try session(from: data, keeping: email)
        } catch AuthFailure.sessionRefused {
            throw AuthFailure.wrongCredentials
        }
    }

    /// Ends this session on the server; the other devices stay signed in.
    func signOut(token: String) async throws {
        _ = try await send("POST", "logout", query: ["scope": "local"], body: [:], token: token)
    }

    // MARK: Account

    /// Adds an address to the anonymous session. True when a code was sent and must be typed; false when the server
    /// does not ask for a confirmation.
    func addEmail(_ email: String, token: String) async throws -> Bool {
        let data = try await send("PUT", "user", body: ["email": email], token: token)
        guard let user = try? JSONDecoder().decode(WireUser.self, from: data) else { throw AuthFailure.invalidResponse }
        return user.email?.lowercased() != email.lowercased()
    }

    func setPassword(_ password: String, token: String) async throws {
        do {
            _ = try await send("PUT", "user", body: ["password": password], token: token)
        } catch AuthFailure.samePassword {
            // Already this one: what was asked is true.
        }
    }

    /// Sends a code to choose a new password. The server answers the same thing when nobody has this address.
    func sendRecoveryCode(to email: String) async throws {
        _ = try await send("POST", "recover", body: ["email": email])
    }

    func verify(code: String, email: String, kind: CodeKind) async throws -> StoredSession {
        let data = try await send("POST", "verify", body: ["type": kind.rawValue, "email": email, "token": code])
        return try session(from: data, keeping: email)
    }

    // MARK: Sending

    private func send(
        _ method: String, _ path: String, query: [String: String] = [:], body: [String: String], token: String? = nil
    ) async throws -> Data {
        var components = URLComponents(url: configuration.authURL(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty { components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        guard let url = components?.url, let data = try? JSONEncoder().encode(body) else {
            throw AuthFailure.invalidResponse
        }
        var headers = [
            "apikey": configuration.publishableKey, "Content-Type": "application/json", "Accept": "application/json"
        ]
        if let token { headers["Authorization"] = "Bearer \(token)" }
        let response: OnlineHTTPResponse
        do {
            response = try await transport.send(
                OnlineHTTPRequest(method: method, url: url, headers: headers, body: data))
        } catch {
            throw AuthFailure.network
        }
        guard (200..<300).contains(response.status) else { throw Self.failure(response) }
        return response.body
    }

    private func session(from data: Data, keeping email: String?) throws -> StoredSession {
        guard let wire = try? JSONDecoder().decode(WireSession.self, from: data),
              !wire.accessToken.isEmpty, !wire.refreshToken.isEmpty else { throw AuthFailure.invalidResponse }
        let expires: Date
        if let at = wire.expiresAt {
            expires = Date(timeIntervalSince1970: at)
        } else {
            expires = now().addingTimeInterval(TimeInterval(wire.expiresIn ?? 3600))
        }
        // The server knows the address best: it may have been confirmed or changed elsewhere.
        var address = email
        if wire.user?.isAnonymous == false, let known = wire.user?.email, !known.isEmpty { address = known }
        return StoredSession(
            accessToken: wire.accessToken, refreshToken: wire.refreshToken, expiresAt: expires, email: address)
    }

    static func failure(_ response: OnlineHTTPResponse) -> AuthFailure {
        let retryAfter = response.headers["retry-after"].flatMap { Int($0) }
        switch (try? JSONDecoder().decode(WireAuthError.self, from: response.body))?.errorCode {
        case "invalid_credentials": return .wrongCredentials
        case "email_exists", "user_already_exists": return .emailTaken
        case "email_address_invalid", "validation_failed": return .invalidEmail
        case "email_not_confirmed": return .emailNotConfirmed
        case "email_address_not_authorized": return .emailNotSent
        case "weak_password": return .weakPassword
        case "same_password": return .samePassword
        case "otp_expired": return .wrongCode
        case "over_email_send_rate_limit", "over_request_rate_limit": return .tooManyAttempts(retryAfter: retryAfter)
        case "email_provider_disabled", "signup_disabled", "anonymous_provider_disabled", "captcha_failed":
            return .unavailable(retryAfter: nil)
        default: break
        }
        switch response.status {
        case 429: return .tooManyAttempts(retryAfter: retryAfter)
        case 400, 401, 403, 404, 422: return .sessionRefused
        default: return .unavailable(retryAfter: retryAfter)
        }
    }
}

private struct WireUser: Decodable {
    let email: String?
    let isAnonymous: Bool?

    enum CodingKeys: String, CodingKey {
        case email
        case isAnonymous = "is_anonymous"
    }
}

private struct WireAuthError: Decodable {
    let errorCode: String?

    enum CodingKeys: String, CodingKey { case errorCode = "error_code" }
}

private struct WireSession: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int?
    let expiresAt: Double?
    let user: WireUser?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case expiresAt = "expires_at"
        case user
    }
}
