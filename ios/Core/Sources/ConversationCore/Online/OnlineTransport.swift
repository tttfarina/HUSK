import Foundation

// The thin network layer. Everything above it (contract, authentication, consent, routing) works on these small
// types, so the tests use a fake transport and never touch the network.

public struct OnlineHTTPRequest: Equatable, Sendable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?

    public init(method: String, url: URL, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

public struct OnlineHTTPResponse: Equatable, Sendable {
    public var status: Int
    /// Header names in lower case.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }
}

/// Sends one request. Throws when there is no answer at all (no connection, timeout, refused certificate).
public protocol OnlineTransport: Sendable {
    func send(_ request: OnlineHTTPRequest) async throws -> OnlineHTTPResponse
}

public enum OnlineTransportError: Error, Equatable, Sendable {
    case insecureURL
    case invalidResponse
    case responseTooLarge
}

/// `URLSession` behind the protocol. Choices: HTTPS only (plain HTTP only for the local machine, for development),
/// no cache, no cookies, no redirection followed (the answer of a redirect could lead somewhere else), a short
/// timeout, and a size limit on what is read. No third-party library.
public struct URLSessionTransport: OnlineTransport {
    public static let maxResponseBytes = 256 * 1024

    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private let session: URLSession

    public init(timeout: TimeInterval = 25) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 15
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        self.session = URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }

    /// Only HTTPS, or HTTP to the machine itself (development).
    static func isAllowed(_ url: URL) -> Bool {
        if url.scheme?.lowercased() == "https" { return true }
        guard url.scheme?.lowercased() == "http", let host = url.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    public func send(_ request: OnlineHTTPRequest) async throws -> OnlineHTTPResponse {
        guard Self.isAllowed(request.url) else { throw OnlineTransportError.insecureURL }
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse else { throw OnlineTransportError.invalidResponse }
        guard data.count <= Self.maxResponseBytes else { throw OnlineTransportError.responseTooLarge }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let name = key as? String, let text = value as? String { headers[name.lowercased()] = text }
        }
        return OnlineHTTPResponse(status: http.statusCode, headers: headers, body: data)
    }
}

// MARK: - What went wrong, in terms the app understands

/// Why the online assistant did not answer. Drives the short sentence shown and whether the next turns still try.
public enum OnlineFailure: Error, Equatable, Sendable {
    /// No answer at all: no connection, timeout.
    case network
    /// The service is down, busy or the answer was refused by the server (5xx, `ai_busy`, `ai_invalid_response`...).
    case unavailable(retryAfter: Int?)
    /// The answer did not follow the contract (refused by the app).
    case invalidResponse
    /// The allowance of the day is used up.
    case quota
    case rateLimited(retryAfter: Int?)
    /// The session was refused, even after renewing it.
    case unauthorized
    /// The server has no consent on record.
    case consentRequired
    /// The server does not know this version of the contract: the app is too old or too new.
    case unsupportedVersion
    /// The request was refused as malformed (a bug on our side, never shown as such).
    case rejected
    /// The sentence holds something personal: it never left the phone.
    case privateContent
}

extension OnlineFailure {
    /// The fixed sentence of the bank that says it honestly.
    public var sentenceID: SentenceID {
        switch self {
        case .quota, .rateLimited: return .onlineQuota
        case .privateContent: return .onlinePrivate
        default: return .onlineUnavailable
        }
    }
}

private struct WireErrorBody: Decodable {
    struct Inner: Decodable {
        let code: String?
        let retryAfterSeconds: Int?

        enum CodingKeys: String, CodingKey {
            case code
            case retryAfterSeconds = "retry_after_seconds"
        }
    }

    let error: Inner?
}

/// The error body of the contract: `{ "error": { "code", "retry_after_seconds" } }`. Everything else is ignored.
struct OnlineErrorBody {
    let code: String?
    let retryAfter: Int?

    init(data: Data, headers: [String: String]) {
        let wire = try? JSONDecoder().decode(WireErrorBody.self, from: data)
        code = wire?.error?.code
        retryAfter = wire?.error?.retryAfterSeconds ?? headers["retry-after"].flatMap { Int($0) }
    }

    /// What a non-200 answer means.
    static func failure(status: Int, data: Data, headers: [String: String]) -> OnlineFailure {
        let body = OnlineErrorBody(data: data, headers: headers)
        switch status {
        case 400, 413, 415: return .rejected
        case 401: return .unauthorized
        case 403: return body.code == "consent_required" ? .consentRequired : .unavailable(retryAfter: nil)
        case 422: return .unsupportedVersion
        case 429: return body.code == "quota_exceeded" ? .quota : .rateLimited(retryAfter: body.retryAfter)
        default: return .unavailable(retryAfter: body.retryAfter)
        }
    }
}
