import Foundation
import Observation

/// What the person is told when a step of the account did not work. Never the words of the server.
public enum AccountProblem: String, Equatable, Sendable {
    case network, unavailable, tooManyAttempts
    case invalidEmail, emailTaken, emailNotSent, emailNotConfirmed
    case passwordTooShort, passwordTooLong, weakPassword
    case wrongCredentials, wrongCode, sessionEnded

    init(_ failure: AuthFailure) {
        switch failure {
        case .network: self = .network
        case .unavailable, .invalidResponse: self = .unavailable
        case .tooManyAttempts: self = .tooManyAttempts
        case .sessionRefused: self = .sessionEnded
        case .wrongCredentials: self = .wrongCredentials
        case .emailTaken: self = .emailTaken
        case .invalidEmail: self = .invalidEmail
        case .emailNotConfirmed: self = .emailNotConfirmed
        case .emailNotSent: self = .emailNotSent
        case .weakPassword, .samePassword: self = .weakPassword
        case .wrongCode: self = .wrongCode
        }
    }
}

/// Creating an account, signing in, choosing a new password, signing out, deleting the account.
///
/// Creating an account keeps the anonymous session and adds an address to it: same person for the server, same consent,
/// same allowance. The account does not carry the tasks: they stay on the phone until the synchronisation exists.
@MainActor
@Observable
public final class AccountModel {
    public enum Mode: Equatable, Sendable { case create, signIn, forgotten }

    public enum Step: Equatable, Sendable {
        /// The address (and the password, except when it is forgotten).
        case form
        /// The code received by e-mail.
        case code
        /// The address is confirmed, the password is still to be chosen.
        case password
    }

    public static let minPassword = 8
    /// Supabase Auth keeps 72 bytes at most.
    public static let maxPasswordBytes = 72

    /// The person signed in, or chose to go on without an account: the app opens on its own screens. Kept between
    /// launches; signing out brings the first screen back.
    public private(set) var hasEntered: Bool
    /// Who is signed in has been read at least once.
    public private(set) var isLoaded = false
    public private(set) var status: AccountStatus?
    public private(set) var mode: Mode = .create
    public private(set) var step: Step = .form
    public private(set) var isWorking = false
    public private(set) var problem: AccountProblem?
    public var email = ""
    public var password = ""
    public var code = ""

    @ObservationIgnored private let configuration: OnlineConfiguration
    @ObservationIgnored private let transport: any OnlineTransport
    @ObservationIgnored private let auth: AuthClient
    @ObservationIgnored private let session: OnlineSession
    @ObservationIgnored private let consent: OnlineConsent
    @ObservationIgnored private let defaults: UserDefaults
    private static let enteredKey = "account.hasEntered"

    public init(
        configuration: OnlineConfiguration, transport: any OnlineTransport, session: OnlineSession,
        consent: OnlineConsent, defaults: UserDefaults = .standard, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.configuration = configuration
        self.transport = transport
        self.auth = AuthClient(configuration: configuration, transport: transport, now: now)
        self.session = session
        self.consent = consent
        self.defaults = defaults
        self.hasEntered = defaults.bool(forKey: Self.enteredKey)
    }

    /// Reads who is signed in (nothing is sent).
    public func load() async {
        status = await session.account
        isLoaded = true
        // The Keychain outlives the app: after a new installation, the person may still be signed in.
        if let status, !status.needsSignIn, step == .form { setEntered(true) }
        // A session that ended: the only thing to do is to sign in again, with the same address.
        if let status, status.needsSignIn, step == .form, mode == .create {
            mode = .signIn
            email = status.email
        }
    }

    /// "Continue without an account".
    public func enterWithoutAccount() {
        reset()
        setEntered(true)
    }

    private func setEntered(_ value: Bool) {
        guard hasEntered != value else { return }
        hasEntered = value
        defaults.set(value, forKey: Self.enteredKey)
    }

    // MARK: Where the person is

    public func choose(_ mode: Mode) {
        self.mode = mode
        step = .form
        problem = nil
        password = ""
        code = ""
    }

    /// Leaves everything that was typed (the screen closes).
    public func reset() {
        choose(.create)
        email = ""
    }

    /// Whether the main button can be tapped. What is wrong is said after the tap, not while typing.
    public var canSubmit: Bool {
        guard !isWorking else { return false }
        switch step {
        case .form: return !email.isEmpty && (mode == .forgotten || !password.isEmpty)
        case .code: return !cleanCode.isEmpty
        case .password: return !password.isEmpty
        }
    }

    // MARK: Steps

    /// The main button of the screen, whatever the step.
    public func submit() async {
        await run {
            switch self.step {
            case .form: try await self.submitForm()
            case .code: try await self.submitCode()
            case .password: try await self.savePassword()
            }
        }
    }

    /// Asks for another code.
    public func sendCodeAgain() async {
        guard step == .code else { return }
        await run { try await self.sendCode() }
    }

    private func submitForm() async throws {
        email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.looksLikeEmail(email) else { throw Refusal(.invalidEmail) }
        switch mode {
        case .create:
            try checkPassword()
            try await sendCode()
        case .signIn:
            await adopt(try await auth.signIn(email: email, password: password))
            await finish()
        case .forgotten:
            try await sendCode()
        }
    }

    private func sendCode() async throws {
        if mode == .forgotten {
            try await auth.sendRecoveryCode(to: email)
            step = .code
            return
        }
        let token = try await session.accessToken()
        let mustConfirm: Bool
        do {
            mustConfirm = try await auth.addEmail(email, token: token)
        } catch AuthFailure.sessionRefused {
            // The anonymous session is over: a new one does as well.
            let renewed = try await session.accessTokenAfterRejection(of: token)
            mustConfirm = try await auth.addEmail(email, token: renewed)
        }
        if mustConfirm {
            step = .code
        } else {
            // No confirmation asked by the server: the session has to learn its address.
            try await session.renew()
            step = .password
            try await savePassword()
        }
    }

    private func submitCode() async throws {
        let digits = cleanCode
        guard (6...10).contains(digits.count) else { throw Refusal(.wrongCode) }
        let confirmed: StoredSession
        do {
            confirmed = try await auth.verify(
                code: digits, email: email, kind: mode == .forgotten ? .recovery : .emailChange)
        } catch AuthFailure.sessionRefused {
            throw Refusal(.wrongCode)
        }
        // A new account is still the same person for the server; a recovered one is not.
        if mode == .forgotten { await adopt(confirmed) } else { await session.adopt(confirmed) }
        code = ""
        step = .password
        if mode == .create { try await savePassword() }
    }

    private func savePassword() async throws {
        try checkPassword()
        try await auth.setPassword(password, token: try await session.accessToken())
        await finish()
    }

    // MARK: Leaving

    /// Signs out of this phone. Works offline too: the phone forgets the session in any case.
    public func signOut() async {
        await run {
            if self.status?.needsSignIn == false, let token = try? await self.session.accessToken() {
                try? await self.auth.signOut(token: token)
            }
            await self.session.forget()
            self.consent.personChanged()
            await self.finish()
        }
    }

    /// Deletes the account on the server, for good. The password is asked again: the server only accepts a recent sign
    /// in, so that a phone left open is not enough. What is on the phone does not move.
    public func delete(password: String) async -> Bool {
        guard let email = status?.email else { return false }
        return await run {
            let fresh = try await self.auth.signIn(email: email, password: password)
            await self.session.adopt(fresh)
            let response: OnlineHTTPResponse
            do {
                response = try await self.transport.send(OnlineHTTPRequest(
                    method: "POST", url: self.configuration.apiURL("account/deletion"),
                    headers: [
                        "apikey": self.configuration.publishableKey, "Authorization": "Bearer \(fresh.accessToken)",
                        "Content-Type": "application/json", "Accept": "application/json"
                    ],
                    body: Data(#"{"confirm":true}"#.utf8)))
            } catch {
                throw AuthFailure.network
            }
            guard response.status == 202 else {
                throw response.status == 429 ? AuthFailure.tooManyAttempts(retryAfter: nil) : .unavailable(retryAfter: nil)
            }
            await self.session.forget()
            self.consent.forgetLocalDecision()
            await self.finish()
        }
    }

    // MARK: Pieces

    private struct Refusal: Error {
        let problem: AccountProblem
        init(_ problem: AccountProblem) { self.problem = problem }
    }

    /// One thing at a time; what went wrong ends in `problem`.
    @discardableResult
    private func run(_ work: @MainActor () async throws -> Void) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        problem = nil
        defer { isWorking = false }
        do {
            try await work()
            return true
        } catch let refusal as Refusal {
            problem = refusal.problem
        } catch let failure as AuthFailure {
            problem = AccountProblem(failure)
        } catch OnlineFailure.network {
            problem = .network
        } catch OnlineFailure.unauthorized {
            problem = .sessionEnded
        } catch OnlineFailure.rateLimited {
            problem = .tooManyAttempts
        } catch {
            problem = .unavailable
        }
        return false
    }

    /// Another person for the server: it has to be told the decision of this phone about the online assistant.
    private func adopt(_ new: StoredSession) async {
        await session.adopt(new)
        consent.personChanged()
    }

    private func finish() async {
        reset()
        status = await session.account
        setEntered(status != nil)
    }

    private func checkPassword() throws {
        guard password.count >= Self.minPassword else { throw Refusal(.passwordTooShort) }
        guard password.utf8.count <= Self.maxPasswordBytes else { throw Refusal(.passwordTooLong) }
    }

    /// The code as it was copied: spaces and dashes do not matter.
    private var cleanCode: String { code.filter { $0.isASCII && $0.isNumber } }

    /// Only the obvious mistakes: the code sent to the address is the real check.
    static func looksLikeEmail(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, text.count <= 254, !text.contains(where: { $0.isWhitespace }) else {
            return false
        }
        let domain = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        return domain.count >= 2 && domain.allSatisfy { !$0.isEmpty }
    }
}
