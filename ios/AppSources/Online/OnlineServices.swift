import Foundation
import Network
import Observation
import ConversationCore

/// Whether the phone has a network, from the system's path monitor. Only a hint: a call that fails is handled anyway.
@MainActor
@Observable
final class PathReachability: OnlineReachability {
    private(set) var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        // The path monitor needs a dispatch queue: the one place where one is unavoidable.
        monitor.start(queue: DispatchQueue(label: "app.husk.network-path"))
    }

    deinit { monitor.cancel() }
}

/// Everything the online assistant needs, built once in `AppStorage`: the configuration read from the build, the
/// session (Keychain, anonymous until an account exists), the account, the API client, the consent and the gate that decides, turn after turn, whether the
/// online assistant may be asked.
///
/// Without a configuration (no server address or no public key in the build) there is no API: the gate says
/// "not configured", the settings say so, and the assistant answers locally. No secret is stored in the repository.
@MainActor
@Observable
final class OnlineServices {
    let configuration: OnlineConfiguration?
    let api: (any OnlineAPI)?
    let consent: OnlineConsent
    let gate: OnlineGate
    /// Nil without a server: there is nothing to sign in to.
    let account: AccountModel?

    init(
        bundle: Bundle = .main, defaults: UserDefaults = .standard, transport: any OnlineTransport = URLSessionTransport(),
        sessionStore: any SessionStore = KeychainSessionStore()
    ) {
        let configuration = OnlineConfiguration(info: bundle.infoDictionary)
        var api: (any OnlineAPI)?
        var session: OnlineSession?
        if let configuration {
            let created = OnlineSession(configuration: configuration, transport: transport, store: sessionStore)
            session = created
            api = HTTPOnlineAPI(configuration: configuration, transport: transport, session: created)
        }
        let consent = OnlineConsent(
            storage: UserDefaultsConsentStorage(defaults: defaults),
            policyVersion: configuration?.policyVersion ?? OnlineConfiguration.defaultPolicyVersion, api: api)
        self.configuration = configuration
        self.api = api
        self.consent = consent
        if let configuration, let session {
            self.account = AccountModel(
                configuration: configuration, transport: transport, session: session, consent: consent,
                defaults: defaults)
        } else {
            self.account = nil
        }
        self.gate = OnlineGate(
            isConfigured: configuration != nil, consent: consent, reachability: PathReachability(),
            switchStorage: UserDefaultsSwitchStorage(defaults: defaults))
    }

    var isConfigured: Bool { configuration != nil }

    /// The consent screen is offered when the person has not decided yet, or the policy text changed.
    var shouldAskConsent: Bool {
        isConfigured && (consent.state == .notAsked || consent.state == .outdated)
    }

    /// "Accept": consent given, switch on, pauses forgotten.
    func accept() async {
        await consent.accept()
        gate.isEnabled = true
        gate.resetPauses()
    }

    /// "Refuse" or "Withdraw": nothing is sent from now on, everything keeps working locally.
    func decline() async {
        await consent.decline()
    }

    /// Reads what the server has on record (settings screen) and sends the phone's decision again if they differ.
    func refresh() async {
        await consent.refreshFromServer()
    }
}
