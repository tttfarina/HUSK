import XCTest
import Foundation
@testable import ConversationCore

/// A small Supabase Auth: answers by path, as set by the test.
private final class FakeAuth: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: [OnlineHTTPResponse]] = [:]
    lazy var transport = FakeTransport { [unowned self] request in
        try self.answer(request)
    }

    /// "METHOD path", with the grant type for tokens: "POST token password". The last answer is repeated.
    static func name(_ request: OnlineHTTPRequest) -> String {
        let parts = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
        let grant = parts?.queryItems?.first { $0.name == "grant_type" }?.value
        return ([request.method, request.url.lastPathComponent] + (grant.map { [$0] } ?? [])).joined(separator: " ")
    }

    func on(_ name: String, _ status: Int, _ body: Data = Data("{}".utf8)) {
        lock.lock(); defer { lock.unlock() }
        answers[name, default: []].append(OnlineHTTPResponse(status: status, body: body))
    }

    private func answer(_ request: OnlineHTTPRequest) throws -> OnlineHTTPResponse {
        lock.lock(); defer { lock.unlock() }
        let name = Self.name(request)
        guard var list = answers[name], let first = list.first else { throw NoNetwork() }
        if list.count > 1 {
            list.removeFirst()
            answers[name] = list
        }
        return first
    }

    var asked: [String] { transport.requests.map(Self.name) }

    func body(_ name: String) -> [String: String]? {
        transport.requests.last { Self.name($0) == name }?.body
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
    }

    func bearer(_ name: String) -> String? {
        transport.requests.last { Self.name($0) == name }?.headers["Authorization"]
    }
}

private func accountJSON(access: String, refresh: String = "r", email: String) -> Data {
    let object: [String: Any] = [
        "access_token": access, "refresh_token": refresh, "expires_in": 3600,
        "user": ["id": "00000000-0000-0000-0000-000000000000", "is_anonymous": false, "email": email]
    ]
    return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

private func refusal(_ code: String) -> Data { Data(#"{"code":400,"error_code":"\#(code)","msg":"server words"}"#.utf8) }

private let address = "lea@example.org"
private let secret = "correct horse"

final class OnlineSessionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func make(_ auth: FakeAuth, _ store: InMemorySessionStore) -> OnlineSession {
        let now = now
        return OnlineSession(configuration: testConfiguration(), transport: auth.transport, store: store, now: { now })
    }

    private func stored(email: String?, expired: Bool = true) -> StoredSession {
        StoredSession(
            accessToken: "old", refreshToken: "old-refresh", expiresAt: now.addingTimeInterval(expired ? -10 : 3600),
            email: email)
    }

    func testAnonymousSessionThatIsRefusedIsReplaced() async throws {
        let auth = FakeAuth()
        auth.on("POST token refresh_token", 400, refusal("refresh_token_not_found"))
        auth.on("POST signup", 200, authJSON(access: "new", refresh: "n"))
        let store = InMemorySessionStore(session: stored(email: nil))
        let token = try await make(auth, store).accessToken()
        XCTAssertEqual(token, "new")
        XCTAssertNil(store.load()?.email)
    }

    func testAccountThatIsRefusedIsNeverReplacedByAnAnonymousSession() async {
        let auth = FakeAuth()
        auth.on("POST token refresh_token", 400, refusal("refresh_token_not_found"))
        auth.on("POST signup", 200, authJSON(access: "new", refresh: "n"))
        let store = InMemorySessionStore(session: stored(email: address))
        let session = make(auth, store)
        for _ in 0..<2 {
            do {
                _ = try await session.accessToken()
                XCTFail("a token was given")
            } catch { XCTAssertEqual(error as? OnlineFailure, .unauthorized) }
        }
        XCTAssertEqual(auth.asked, ["POST token refresh_token"], "asked once, and no anonymous sign up")
        let account = await session.account
        XCTAssertEqual(account, AccountStatus(email: address, needsSignIn: true))
        let afterRestart = await make(auth, store).account
        XCTAssertEqual(afterRestart?.needsSignIn, true)
    }

    func testAccountStaysSignedInWithoutNetworkOrWhenTheServerIsDown() async {
        for status in [nil, 503, 429] as [Int?] {
            let auth = FakeAuth()
            if let status { auth.on("POST token refresh_token", status) }
            let session = make(auth, InMemorySessionStore(session: stored(email: address)))
            _ = try? await session.accessToken()
            let account = await session.account
            XCTAssertEqual(account, AccountStatus(email: address, needsSignIn: false))
        }
    }

    func testRenewalKeepsTheAddress() async throws {
        let auth = FakeAuth()
        auth.on("POST token refresh_token", 200, Data(#"{"access_token":"a2","refresh_token":"r2","expires_in":3600}"#.utf8))
        let store = InMemorySessionStore(session: stored(email: address))
        _ = try await make(auth, store).accessToken()
        XCTAssertEqual(store.load()?.email, address)
        XCTAssertEqual(store.load()?.refreshToken, "r2")
    }

    func testSessionSavedByAnOlderVersionIsStillRead() throws {
        let old = Data(#"{"accessToken":"a","refreshToken":"r","expiresAt":0}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(StoredSession.self, from: old).email)
    }
}

@MainActor
final class AccountModelTests: XCTestCase {
    private struct Setup {
        let auth: FakeAuth
        let store: InMemorySessionStore
        let session: OnlineSession
        let consent: OnlineConsent
        let model: AccountModel
    }

    private let suite = "account-tests"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    override func setUp() async throws {
        UserDefaults(suiteName: "account-tests")?.removePersistentDomain(forName: "account-tests")
    }

    private func make(_ stored: StoredSession? = nil) -> Setup {
        let auth = FakeAuth()
        let store = InMemorySessionStore(session: stored)
        let session = OnlineSession(configuration: testConfiguration(), transport: auth.transport, store: store)
        let consent = OnlineConsent(
            storage: MemoryConsentStorage(
                ConsentRecord(granted: true, policyVersion: "v1", decidedAt: .distantPast, serverInSync: true)),
            policyVersion: "v1")
        let model = AccountModel(
            configuration: testConfiguration(), transport: auth.transport, session: session, consent: consent,
            defaults: defaults)
        return Setup(auth: auth, store: store, session: session, consent: consent, model: model)
    }

    private func signedIn() -> StoredSession {
        StoredSession(
            accessToken: "mine", refreshToken: "r", expiresAt: Date().addingTimeInterval(3600), email: address)
    }

    private func type(_ model: AccountModel, _ mode: AccountModel.Mode, password: String = secret) {
        model.choose(mode)
        model.email = " \(address) "
        model.password = password
    }

    // MARK: The first screen

    func testTheAppOpensOnTheAccountUntilSignedInAndAgainAfterSigningOut() async {
        let s = make()
        await s.model.load()
        XCTAssertTrue(s.model.isLoaded)
        XCTAssertFalse(s.model.hasEntered)
        s.auth.on("POST token password", 400, refusal("invalid_credentials"))
        s.auth.on("POST token password", 200, accountJSON(access: "full", email: address))
        type(s.model, .signIn)
        await s.model.submit()
        XCTAssertFalse(s.model.hasEntered, "a refusal does not open the app")
        await s.model.submit()
        XCTAssertTrue(s.model.hasEntered)
        XCTAssertTrue(make().model.hasEntered, "kept at the next launch")
        await s.model.signOut()
        XCTAssertFalse(s.model.hasEntered)
        XCTAssertFalse(make().model.hasEntered)
    }

    func testGoingOnWithoutAnAccountIsRememberedAndSendsNothing() async {
        let s = make()
        type(s.model, .create)
        s.model.enterWithoutAccount()
        XCTAssertTrue(s.model.hasEntered)
        XCTAssertEqual(s.model.password, "")
        XCTAssertTrue(make().model.hasEntered)
        XCTAssertEqual(s.auth.asked, [])
    }

    func testStillSignedInAfterANewInstallation() async {
        let s = make(signedIn())
        XCTAssertFalse(s.model.hasEntered)
        await s.model.load()
        XCTAssertTrue(s.model.hasEntered)
    }

    func testAnEndedSessionDoesNotCloseTheApp() async {
        defaults.set(true, forKey: "account.hasEntered")
        var ended = signedIn()
        ended.refreshToken = ""
        let s = make(ended)
        await s.model.load()
        XCTAssertTrue(s.model.hasEntered)
    }

    // MARK: Creating

    func testCreatingKeepsTheAnonymousPersonAndTheConsent() async {
        let s = make()
        s.auth.on("POST signup", 200, authJSON(access: "anon", refresh: "r"))
        s.auth.on("PUT user", 200, Data(#"{"email":"","new_email":"lea@example.org","is_anonymous":true}"#.utf8))
        s.auth.on("POST verify", 200, accountJSON(access: "full", email: address))
        type(s.model, .create)
        await s.model.submit()
        XCTAssertEqual(s.model.step, .code)
        XCTAssertNil(s.model.problem)
        XCTAssertEqual(s.auth.body("PUT user"), ["email": address], "no password before the address is confirmed")
        XCTAssertEqual(s.auth.bearer("PUT user"), "Bearer anon")

        s.model.code = "123 456"
        await s.model.submit()
        XCTAssertEqual(s.auth.body("POST verify"), ["type": "email_change", "email": address, "token": "123456"])
        XCTAssertEqual(s.auth.body("PUT user"), ["password": secret])
        XCTAssertEqual(s.auth.bearer("PUT user"), "Bearer full")
        XCTAssertEqual(s.model.status, AccountStatus(email: address, needsSignIn: false))
        XCTAssertEqual(s.store.load()?.email, address)
        XCTAssertEqual(s.consent.record?.serverInSync, true)
        XCTAssertEqual(s.model.password, "", "nothing typed is kept")
        XCTAssertEqual(s.model.code, "")
    }

    func testCreatingWhenTheServerAsksForNoConfirmation() async {
        let s = make()
        s.auth.on("POST signup", 200, authJSON(access: "anon", refresh: "r"))
        s.auth.on("PUT user", 200, Data(#"{"email":"lea@example.org","is_anonymous":false}"#.utf8))
        s.auth.on("POST token refresh_token", 200, accountJSON(access: "full", email: address))
        type(s.model, .create)
        await s.model.submit()
        XCTAssertEqual(s.model.status?.email, address)
        XCTAssertEqual(s.auth.bearer("PUT user"), "Bearer full")
    }

    func testPasswordNotSavedCanBeTriedAgainWithoutANewCode() async {
        let s = make()
        s.auth.on("POST signup", 200, authJSON(access: "anon", refresh: "r"))
        s.auth.on("PUT user", 200, Data(#"{"new_email":"lea@example.org"}"#.utf8))
        s.auth.on("PUT user", 503)
        s.auth.on("PUT user", 200)
        s.auth.on("POST verify", 200, accountJSON(access: "full", email: address))
        type(s.model, .create)
        await s.model.submit()
        s.model.code = "123456"
        await s.model.submit()
        XCTAssertEqual(s.model.step, .password)
        XCTAssertEqual(s.model.problem, .unavailable)
        await s.model.submit()
        XCTAssertEqual(s.model.status?.email, address)
        XCTAssertEqual(s.auth.asked.filter { $0 == "POST verify" }.count, 1)
    }

    func testWhatIsWrongIsSaidBeforeAnythingIsSent() async {
        let s = make()
        for (email, password, problem) in [
            ("lea", secret, AccountProblem.invalidEmail), ("lea@example", secret, .invalidEmail),
            ("a b@example.org", secret, .invalidEmail), (address, "short", .passwordTooShort),
            (address, String(repeating: "é", count: 40), .passwordTooLong)
        ] {
            type(s.model, .create, password: password)
            s.model.email = email
            await s.model.submit()
            XCTAssertEqual(s.model.problem, problem, email)
        }
        XCTAssertEqual(s.auth.asked, [])
    }

    func testAddressAlreadyUsed() async {
        let s = make()
        s.auth.on("POST signup", 200, authJSON(access: "anon", refresh: "r"))
        s.auth.on("PUT user", 422, refusal("email_exists"))
        type(s.model, .create)
        await s.model.submit()
        XCTAssertEqual(s.model.problem, .emailTaken)
        XCTAssertEqual(s.model.step, .form)
        XCTAssertNil(s.model.status)
    }

    func testAnonymousSessionThatIsOverIsReplacedWhileCreating() async {
        let s = make(StoredSession(accessToken: "gone", refreshToken: "r", expiresAt: Date().addingTimeInterval(3600)))
        s.auth.on("PUT user", 403, refusal("user_not_found"))
        s.auth.on("PUT user", 200, Data(#"{"new_email":"lea@example.org"}"#.utf8))
        s.auth.on("POST token refresh_token", 400, refusal("refresh_token_not_found"))
        s.auth.on("POST signup", 200, authJSON(access: "anon2", refresh: "r2"))
        type(s.model, .create)
        await s.model.submit()
        XCTAssertEqual(s.model.step, .code)
        XCTAssertEqual(s.auth.bearer("PUT user"), "Bearer anon2")
    }

    func testWrongCodeStaysOnTheCode() async {
        let s = make()
        s.auth.on("POST signup", 200, authJSON(access: "anon", refresh: "r"))
        s.auth.on("PUT user", 200, Data(#"{"new_email":"lea@example.org"}"#.utf8))
        s.auth.on("POST verify", 403, refusal("otp_expired"))
        type(s.model, .create)
        await s.model.submit()
        for code in ["12", "123456"] {
            s.model.code = code
            await s.model.submit()
            XCTAssertEqual(s.model.problem, .wrongCode)
            XCTAssertEqual(s.model.step, .code)
        }
        XCTAssertEqual(s.auth.asked.filter { $0 == "POST verify" }.count, 1, "a code that is too short is not sent")
    }

    // MARK: Signing in

    func testSigningInTellsTheServerTheConsentAgain() async {
        let s = make()
        s.auth.on("POST token password", 200, accountJSON(access: "full", email: address))
        type(s.model, .signIn, password: "old1")
        await s.model.submit()
        XCTAssertEqual(s.model.status?.email, address)
        XCTAssertEqual(s.auth.body("POST token password"), ["email": address, "password": "old1"])
        XCTAssertEqual(s.consent.record?.serverInSync, false)
        XCTAssertTrue(s.consent.isGranted, "the decision itself does not change")
    }

    func testWrongPasswordAndNoNetwork() async {
        let s = make()
        type(s.model, .signIn)
        await s.model.submit()
        XCTAssertEqual(s.model.problem, .network)
        s.auth.on("POST token password", 400, refusal("invalid_credentials"))
        await s.model.submit()
        XCTAssertEqual(s.model.problem, .wrongCredentials)
        XCTAssertEqual(s.model.password, secret, "nothing to type again")
        XCTAssertNil(s.model.status)
    }

    func testAnEndedSessionAsksToSignInWithTheSameAddress() async {
        var ended = signedIn()
        ended.refreshToken = ""
        ended.expiresAt = .distantPast
        let s = make(ended)
        await s.model.load()
        XCTAssertEqual(s.model.status?.needsSignIn, true)
        XCTAssertEqual(s.model.mode, .signIn)
        XCTAssertEqual(s.model.email, address)
    }

    func testForgottenPassword() async {
        let s = make()
        s.auth.on("POST recover", 200)
        s.auth.on("POST verify", 200, accountJSON(access: "full", email: address))
        s.auth.on("PUT user", 422, refusal("same_password"))
        type(s.model, .forgotten, password: "")
        await s.model.submit()
        XCTAssertEqual(s.model.step, .code)
        s.model.code = "123456"
        await s.model.submit()
        XCTAssertEqual(s.auth.body("POST verify")?["type"], "recovery")
        XCTAssertEqual(s.model.step, .password)
        XCTAssertNil(s.model.problem)
        s.model.password = secret
        await s.model.submit()
        XCTAssertNil(s.model.problem, "the same password again is fine")
        XCTAssertEqual(s.model.status?.email, address)
    }

    // MARK: Leaving

    func testSigningOutWorksWithoutNetwork() async {
        let s = make(signedIn())
        await s.model.load()
        await s.model.signOut()
        XCTAssertNil(s.model.status)
        XCTAssertNil(s.model.problem)
        XCTAssertNil(s.store.load())
        XCTAssertEqual(s.auth.asked, ["POST logout"])
        XCTAssertEqual(s.consent.record?.serverInSync, false)
    }

    func testDeletingAsksThePasswordAndForgetsEverythingOnline() async {
        let s = make(signedIn())
        s.auth.on("POST token password", 200, accountJSON(access: "fresh", email: address))
        s.auth.on("POST deletion", 202)
        await s.model.load()
        let done = await s.model.delete(password: secret)
        XCTAssertTrue(done)
        XCTAssertEqual(s.auth.bearer("POST deletion"), "Bearer fresh")
        XCTAssertNil(s.store.load())
        XCTAssertNil(s.model.status)
        XCTAssertEqual(s.consent.state, .notAsked)
    }

    func testDeletingThatFailsIsNeverSaidDone() async {
        let wrong = make(signedIn())
        wrong.auth.on("POST token password", 400, refusal("invalid_credentials"))
        await wrong.model.load()
        let first = await wrong.model.delete(password: "no")
        XCTAssertFalse(first)
        XCTAssertEqual(wrong.model.problem, .wrongCredentials)
        XCTAssertFalse(wrong.auth.asked.contains("POST deletion"))

        let down = make(signedIn())
        down.auth.on("POST token password", 200, accountJSON(access: "fresh", email: address))
        down.auth.on("POST deletion", 404)
        await down.model.load()
        let second = await down.model.delete(password: secret)
        XCTAssertFalse(second)
        XCTAssertEqual(down.model.problem, .unavailable)
        XCTAssertEqual(down.model.status?.email, address)
        XCTAssertNotNil(down.store.load())
    }
}
