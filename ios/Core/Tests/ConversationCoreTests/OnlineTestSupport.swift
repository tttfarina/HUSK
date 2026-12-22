import XCTest
import Foundation
import IntentCore
import OnboardingCore
import ProfileCore
@testable import ConversationCore

// Shared helpers of the online assistant tests: a transport that never touches the network, an API that answers
// what the test says, and small builders of the JSON of the contract.

/// Answers each request with `handler` and keeps what was sent.
final class FakeTransport: OnlineTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [OnlineHTTPRequest] = []
    var handler: @Sendable (OnlineHTTPRequest) throws -> OnlineHTTPResponse

    init(_ handler: @escaping @Sendable (OnlineHTTPRequest) throws -> OnlineHTTPResponse = { _ in OnlineHTTPResponse(status: 200) }) {
        self.handler = handler
    }

    var requests: [OnlineHTTPRequest] {
        lock.lock(); defer { lock.unlock() }
        return log
    }

    func send(_ request: OnlineHTTPRequest) async throws -> OnlineHTTPResponse {
        lock.lock()
        log.append(request)
        lock.unlock()
        return try handler(request)
    }
}

struct NoNetwork: Error {}

/// An API that returns what the test set, and records what the app asked.
final class FakeAPI: OnlineAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var turns: [TurnRequest] = []
    private var puts: [(granted: Bool, version: String)] = []
    var turnResults: [Result<OnlineTurnResponse, OnlineFailure>] = []
    var putResults: [Result<Void, OnlineFailure>] = []
    var consentOnServer = ServerConsent(granted: false)
    var fetchFails = false

    var sentTurns: [TurnRequest] { lock.lock(); defer { lock.unlock() }; return turns }
    var consentPuts: [(granted: Bool, version: String)] { lock.lock(); defer { lock.unlock() }; return puts }

    func turn(_ request: TurnRequest) async throws -> OnlineTurnResponse {
        lock.lock()
        turns.append(request)
        let next = turnResults.isEmpty ? Result<OnlineTurnResponse, OnlineFailure>.failure(.unavailable(retryAfter: nil)) : turnResults.removeFirst()
        lock.unlock()
        return try next.get()
    }

    func putConsent(granted: Bool, policyVersion: String) async throws {
        lock.lock()
        puts.append((granted, policyVersion))
        let next = putResults.isEmpty ? Result<Void, OnlineFailure>.success(()) : putResults.removeFirst()
        lock.unlock()
        try next.get()
    }

    func fetchConsent() async throws -> ServerConsent {
        if fetchFails { throw OnlineFailure.network }
        return consentOnServer
    }
}

/// A consent storage in memory.
final class MemoryConsentStorage: ConsentStorage {
    var record: ConsentRecord?
    init(_ record: ConsentRecord? = nil) { self.record = record }
    func load() -> ConsentRecord? { record }
    func save(_ record: ConsentRecord) { self.record = record }
    func clear() { record = nil }
}

final class MemorySwitchStorage: OnlineSwitchStorage {
    var value: Bool?
    init(_ value: Bool? = nil) { self.value = value }
    func loadEnabled() -> Bool? { value }
    func saveEnabled(_ value: Bool) { self.value = value }
}

enum OnlineJSON {
    /// The body of a 200 answer of the contract.
    static func turn(
        reply: String = "Voilà.", actions: [[String: Any]] = [], clarification: Any = NSNull(),
        meta: [String: Any] = ["request_id": "req_01", "quota_remaining": 14, "dropped_context_items": 0, "local": false],
        extra: [String: Any] = [:], version: Int = 1
    ) -> Data {
        var object: [String: Any] = [
            "schema_version": version, "reply": reply, "actions": actions, "clarification": clarification, "meta": meta
        ]
        for (key, value) in extra { object[key] = value }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    static func task(
        id: String? = "a1", title: String = "Appeler le plombier", date: String? = "2024-03-16",
        start: String? = nil, minutes: Int = 15
    ) -> [String: Any] {
        var action: [String: Any] = ["type": "create_task", "title": title, "duration_minutes": minutes]
        if let id { action["id"] = id }
        if let date { action["date"] = date }
        if let start { action["start_time"] = start }
        return action
    }

    static func error(_ code: String, retryAfter: Int? = nil) -> Data {
        var inner: [String: Any] = ["code": code, "request_id": "req_01"]
        if let retryAfter { inner["retry_after_seconds"] = retryAfter }
        return (try? JSONSerialization.data(withJSONObject: ["error": inner])) ?? Data()
    }

    static func decoded(_ data: Data) throws -> OnlineTurnResponse { try OnlineTurnResponse.decode(data) }
}

/// UTC calendar and the instant used everywhere: Friday 2024-03-15 10:00 UTC.
enum OnlineClock {
    static let now = Date(timeIntervalSince1970: 1_710_496_800)
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func day(_ iso: String) -> Date {
        CivilDate(iso: iso)!.startOfDay(calendar: calendar)!
    }
}

@MainActor
func makeConsent(
    granted: Bool = true, version: String = "v1", inSync: Bool = true, api: (any OnlineAPI)? = nil
) -> OnlineConsent {
    let record = ConsentRecord(granted: granted, policyVersion: version, decidedAt: OnlineClock.now, serverInSync: inSync)
    return OnlineConsent(storage: MemoryConsentStorage(record), policyVersion: version, api: api, now: { OnlineClock.now })
}

@MainActor
func makeGate(
    consent: OnlineConsent, configured: Bool = true, online: Bool = true, enabled: Bool? = nil,
    clock: @escaping () -> Date = { OnlineClock.now }
) -> OnlineGate {
    OnlineGate(
        isConfigured: configured, consent: consent, reachability: FixedReachability(isOnline: online),
        switchStorage: MemorySwitchStorage(enabled), now: clock, calendar: OnlineClock.calendar)
}

/// A counter a `@Sendable` closure may change (tests only).
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    @discardableResult func next() -> Int {
        lock.lock(); defer { lock.unlock() }
        count += 1
        return count
    }
}

/// Answers the online assistant with a fixed outcome and counts the calls.
@MainActor
final class SpyOnline: OnlineAssistant {
    var outcome: OnlineOutcome
    private(set) var calls = 0
    private(set) var asked: [String] = []

    init(_ outcome: OnlineOutcome) { self.outcome = outcome }

    func respondOnline(to text: String, context: ConversationContext) async -> OnlineOutcome {
        calls += 1
        asked.append(text)
        return outcome
    }
}

extension ConversationReply {
    /// The discreet lines of the reply.
    var systemLines: [String] {
        parts.compactMap { part in
            if case .system(let value) = part { return value }
            return nil
        }
    }
}

/// A valid anonymous session answer of Supabase Auth.
func authJSON(access: String, refresh: String, expiresIn: Int = 3600) -> Data {
    let object: [String: Any] = [
        "access_token": access, "refresh_token": refresh, "expires_in": expiresIn, "token_type": "bearer",
        "user": ["id": "00000000-0000-0000-0000-000000000000", "is_anonymous": true]
    ]
    return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

func testConfiguration() -> OnlineConfiguration {
    OnlineConfiguration(
        projectURL: "https://abcdefgh.supabase.co", publishableKey: "sb_publishable_0123456789abcdef", policyVersion: "v1")!
}
