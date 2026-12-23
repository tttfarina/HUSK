import Foundation
import Observation
import SwiftUI
import VoiceCore

/// Runs the dictation of one field: feeds the events of the recogniser and of the screen to `DictationMachine`
/// and performs what it asks. Only the transcribed text leaves this class,
/// through `onText` and `onSend`: the sending itself goes through the usual pipeline (`AssistantSession.submit`:
/// sensitive-data filter, consent, router).
@MainActor
@Observable
final class DictationController {
    nonisolated static let explanationSeenKey = "voice.explanationSeen"
    nonisolated static let serverConsentKey = "voice.serverConsent"
    nonisolated static let autoSendKey = "voice.autoSend"

    private(set) var machine: DictationMachine
    /// Loudness of the voice while listening, 0 to 1 and smoothed: only used by the animation.
    private(set) var level = 0.0
    /// The field has to show this text now (live transcript, then the final text).
    @ObservationIgnored var onText: ((String) -> Void)?
    /// The dictation ended and "send automatically" is on: send what the field now contains.
    @ObservationIgnored var onSend: (() -> Void)?

    @ObservationIgnored private var meter = VoiceLevelMeter()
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
        recognizer.onLevel = { [weak self] value in self?.receiveLevel(value) }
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

    /// "Cancel" while listening: the field goes back to what it was before the dictation.
    func cancelDictation() {
        guard state.isListening else { return }
        let before = machine.baseText
        receive(.screenLeft)
        onText?(before)
    }

    /// The app left the foreground. The permission prompts of iOS also make the app inactive for a moment: that must
    /// not stop the dictation the person just asked for, so "inactive" only counts while the microphone is open.
    func sceneChanged(isBackground: Bool) {
        if isBackground || state.isListening { screenLeft() }
    }

    func dismissFailure() { receive(.failureDismissed) }

    // MARK: Events and effects

    private func receive(_ event: DictationEvent) {
        let before = machine.state
        let effects = machine.handle(event)
        if !machine.state.isListening {
            meter = VoiceLevelMeter()
            level = 0
        }
        for effect in effects { perform(effect) }
        announceIfNeeded(from: before, to: machine.state)
    }

    private func receiveLevel(_ value: Double) {
        guard state == .listening else { return }
        level = meter.add(value)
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
