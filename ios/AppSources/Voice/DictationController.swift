import Foundation
import Observation
import SwiftUI
import VoiceCore

/// Runs the dictation of one field: feeds the events of the recogniser and of the screen to `DictationMachine`
/// and performs what it asks. One per field (command bar, chat). Only the transcribed text leaves this class,
/// through `onText` and `onSend`: the sending itself goes through the usual pipeline (`AssistantSession.submit`:
/// sensitive-data filter, consent, router).
@MainActor
@Observable
final class DictationController {
    nonisolated static let explanationSeenKey = "voice.explanationSeen"
    nonisolated static let serverConsentKey = "voice.serverConsent"
    nonisolated static let autoSendKey = "voice.autoSend"

    private(set) var machine: DictationMachine
    /// The field has to show this text now (live transcript, then the final text).
    @ObservationIgnored var onText: ((String) -> Void)?
    /// The dictation ended and "send automatically" is on: send what the field now contains.
    @ObservationIgnored var onSend: (() -> Void)?

    @ObservationIgnored private let recognizer: any SpeechRecognizing
    @ObservationIgnored private let defaults: UserDefaults
    /// The controller whose microphone is open: two fields never listen at the same time.
    private static weak var current: DictationController?

    var state: DictationState { machine.state }

    init(
        recognizer: any SpeechRecognizing, language: VoiceLanguage, maxLength: Int?,
        defaults: UserDefaults = .standard
    ) {
        self.recognizer = recognizer
        self.defaults = defaults
        self.machine = DictationMachine(
            language: language, autoSend: defaults.bool(forKey: Self.autoSendKey), maxLength: maxLength)
        recognizer.onEvent = { [weak self] event in self?.receive(event) }
    }

    /// The real one, in the language the app is displayed in.
    static func make(maxLength: Int?) -> DictationController {
        let language = VoiceLanguage(code: Bundle.main.preferredLocalizations.first)
        return DictationController(
            recognizer: AppleSpeechRecognizer(language: language), language: language, maxLength: maxLength)
    }

    // MARK: From the screen

    func tapMicrophone(currentText: String) {
        if let other = Self.current, other !== self { other.screenLeft() }
        Self.current = self
        // Read again at each start: the setting may have changed.
        machine.autoSend = defaults.bool(forKey: Self.autoSendKey)
        receive(.microphoneTapped(
            currentText: currentText, explanationSeen: defaults.bool(forKey: Self.explanationSeenKey)))
    }

    func explanationAccepted() {
        defaults.set(true, forKey: Self.explanationSeenKey)
        receive(.explanationAccepted)
    }

    func explanationDeclined() { receive(.explanationDeclined) }

    func serverConsent(given: Bool) {
        if given { defaults.set(true, forKey: Self.serverConsentKey) }
        receive(given ? .serverConsentGiven : .serverConsentDeclined)
    }

    /// The screen closed or the app left the foreground: stop at once.
    func screenLeft() { receive(.screenLeft) }

    func dismissFailure() { receive(.failureDismissed) }

    // MARK: Events and effects

    private func receive(_ event: DictationEvent) {
        let before = machine.state
        let effects = machine.handle(event)
        for effect in effects { perform(effect) }
        announceIfNeeded(from: before, to: machine.state)
    }

    private func perform(_ effect: DictationEffect) {
        switch effect {
        case .showPermissionExplanation, .askServerConsent:
            break // the state drives the sheet / the alert
        case .requestPermissions:
            Task { await askPermissions() }
        case .startRecognition(let requireOnDevice):
            recognizer.start(requireOnDevice: requireOnDevice)
        case .stopRecognition:
            recognizer.stopListening()
        case .cancelRecognition:
            recognizer.cancel()
        case .textChanged(let text):
            onText?(text)
        case .deliver(let text, let send):
            onText?(text)
            if send { onSend?() }
        }
    }

    private func askPermissions() async {
        let outcome = await recognizer.requestPermissions()
        switch outcome {
        case .granted(let onDevice):
            receive(.permissionsGranted(
                onDeviceAvailable: onDevice, serverConsentGiven: defaults.bool(forKey: Self.serverConsentKey)))
        case .denied(let permission):
            receive(.permissionsDenied(permission))
        case .languageUnsupported:
            receive(.failed(.languageUnsupported))
        case .recognizerUnavailable:
            receive(.failed(.recognizerUnavailable))
        }
    }

    /// VoiceOver hears when the microphone opens and closes (the button label changes too).
    private func announceIfNeeded(from before: DictationState, to after: DictationState) {
        guard before != after else { return }
        if after == .listening {
            AccessibilityNotification.Announcement(L10n.string("voice.a11y.started")).post()
        } else if before.isListening && !after.isListening {
            AccessibilityNotification.Announcement(L10n.string("voice.a11y.stopped")).post()
        }
    }
}
