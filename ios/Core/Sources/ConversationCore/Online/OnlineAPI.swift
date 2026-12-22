import Foundation

/// What the server says about the consent of this installation (`GET /v1/consents`, `ai_text_processing` only).
public struct ServerConsent: Equatable, Sendable {
    public let granted: Bool
    public let updatedAt: String?
    public let policyVersion: String?

    public init(granted: Bool, updatedAt: String? = nil, policyVersion: String? = nil) {
        self.granted = granted
        self.updatedAt = updatedAt
        self.policyVersion = policyVersion
    }
}

/// The three calls the app makes. Every error thrown is an `OnlineFailure`.
public protocol OnlineAPI: Sendable {
    func turn(_ request: TurnRequest) async throws -> OnlineTurnResponse
    func putConsent(granted: Bool, policyVersion: String) async throws
    func fetchConsent() async throws -> ServerConsent
}

private struct WireConsentState: Decodable {
    let granted: Bool
    let updatedAt: String?
    let policyVersion: String?

    enum CodingKeys: String, CodingKey {
        case granted
        case updatedAt = "updated_at"
        case policyVersion = "policy_version"
    }
}

private struct WireConsents: Decodable {
    let aiTextProcessing: WireConsentState

    enum CodingKeys: String, CodingKey { case aiTextProcessing = "ai_text_processing" }
}

private struct WireConsentUpdate: Encodable {
    let policyVersion: String
    let aiTextProcessing: Bool

    enum CodingKeys: String, CodingKey {
        case policyVersion = "policy_version"
        case aiTextProcessing = "ai_text_processing"
    }
}

/// The real API: HTTPS calls with the anonymous session's token, renewed once if the server refuses it.
public struct HTTPOnlineAPI: OnlineAPI {
    private let configuration: OnlineConfiguration
    private let transport: any OnlineTransport
    private let session: AnonymousSession

    public init(configuration: OnlineConfiguration, transport: any OnlineTransport, session: AnonymousSession) {
        self.configuration = configuration
        self.transport = transport
        self.session = session
    }

    public func turn(_ request: TurnRequest) async throws -> OnlineTurnResponse {
        let body: Data
        do { body = try JSONEncoder().encode(request) } catch { throw OnlineFailure.rejected }
        let response = try await authorized(
            method: "POST", url: configuration.apiURL("assistant/turn"), body: body, accept: "application/json")
        guard response.status == 200 else {
            throw OnlineErrorBody.failure(status: response.status, data: response.body, headers: response.headers)
        }
        do {
            return try OnlineTurnResponse.decode(response.body)
        } catch OnlineContractError.unsupportedVersion {
            throw OnlineFailure.unsupportedVersion
        } catch {
            throw OnlineFailure.invalidResponse
        }
    }

    public func putConsent(granted: Bool, policyVersion: String) async throws {
        let body: Data
        do {
            body = try JSONEncoder().encode(WireConsentUpdate(policyVersion: policyVersion, aiTextProcessing: granted))
        } catch {
            throw OnlineFailure.rejected
        }
        let response = try await authorized(
            method: "PUT", url: configuration.apiURL("consents"), body: body, accept: "application/json")
        guard response.status == 200 else {
            throw OnlineErrorBody.failure(status: response.status, data: response.body, headers: response.headers)
        }
    }

    public func fetchConsent() async throws -> ServerConsent {
        let response = try await authorized(
            method: "GET", url: configuration.apiURL("consents"), body: nil, accept: "application/json")
        guard response.status == 200 else {
            throw OnlineErrorBody.failure(status: response.status, data: response.body, headers: response.headers)
        }
        guard let wire = try? JSONDecoder().decode(WireConsents.self, from: response.body) else {
            throw OnlineFailure.invalidResponse
        }
        let state = wire.aiTextProcessing
        return ServerConsent(granted: state.granted, updatedAt: state.updatedAt, policyVersion: state.policyVersion)
    }

    // MARK: Sending

    private func authorized(method: String, url: URL, body: Data?, accept: String) async throws -> OnlineHTTPResponse {
        let token = try await obtainToken { try await session.accessToken() }
        let first = try await send(method: method, url: url, body: body, accept: accept, token: token)
        guard first.status == 401 else { return first }
        // The token was refused: renew it once and try again.
        let renewed = try await obtainToken { try await session.accessTokenAfterRejection(of: token) }
        return try await send(method: method, url: url, body: body, accept: accept, token: renewed)
    }

    private func obtainToken(_ get: () async throws -> String) async throws -> String {
        do {
            return try await get()
        } catch let failure as OnlineFailure {
            // A session that cannot be created is "unauthorized" for the caller, a missing network stays "network".
            throw failure
        } catch {
            throw OnlineFailure.network
        }
    }

    private func send(
        method: String, url: URL, body: Data?, accept: String, token: String
    ) async throws -> OnlineHTTPResponse {
        var headers = [
            "apikey": configuration.publishableKey, "Authorization": "Bearer \(token)", "Accept": accept
        ]
        if body != nil { headers["Content-Type"] = "application/json" }
        do {
            return try await transport.send(OnlineHTTPRequest(method: method, url: url, headers: headers, body: body))
        } catch {
            throw OnlineFailure.network
        }
    }
}
