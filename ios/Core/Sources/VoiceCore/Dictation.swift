import Foundation

/// What a permission refusal is about.
public enum DictationPermission: Equatable, Sendable {
    case microphone
    case speechRecognition
}

/// Why a dictation could not happen. Every case has a short, kind message in the app: none blames the person.
public enum DictationFailure: Equatable, Sendable {
    case permissionDenied(DictationPermission)
    /// The language of the app is not supported by the recogniser.
    case languageUnsupported
    case recognizerUnavailable
    case noMicrophone
    /// The recogniser of this device cannot work offline for this language and there is no network.
    case offline
    /// Nothing was heard (silence or noise).
    case noSpeech
    case other
}

public enum DictationState: Equatable, Sendable {
    case idle
    /// The explanation shown before the first system permission prompt.
    case explainingPermissions
    case requestingPermissions
    /// On-device recognition is not available for this language: a separate agreement is needed before using Apple's servers.
    case awaitingServerConsent
    case listening
    /// Stopped by the person (or by silence): waiting for the last result.
    case finishing
    case failed(DictationFailure)

    /// Something is going on (the microphone button shows "stop").
    public var isBusy: Bool {
        switch self {
        case .idle, .failed: return false
        default: return true
        }
    }

    /// The microphone is open.
    public var isListening: Bool { self == .listening || self == .finishing }
}

public enum DictationEvent: Equatable, Sendable {
    case microphoneTapped(currentText: String, explanationSeen: Bool)
    case explanationAccepted
    case explanationDeclined
    case permissionsGranted(onDeviceAvailable: Bool, serverConsentGiven: Bool)
    case permissionsDenied(DictationPermission)
    case serverConsentGiven
    case serverConsentDeclined
    case partialResult(String)
    case finalResult(String)
    /// A long silence after speech: same as tapping the microphone again.
    case silenceDetected
    /// The last result never came after stopping.
    case finishTimedOut
    /// A call, an alarm, another app took the audio.
    case interrupted
    /// The screen closed or the app went to the background.
    case screenLeft
    case failed(DictationFailure)
    case failureDismissed
}

/// What the app layer must do after an event. VoiceCore performs none of it.
public enum DictationEffect: Equatable, Sendable {
    case showPermissionExplanation
    /// Ask for microphone then speech recognition (answers at once when already decided).
    case requestPermissions
    case askServerConsent
    case startRecognition(requireOnDevice: Bool)
    /// Ask the recogniser for its last result.
    case stopRecognition
    /// Stop everything now; safe to send more than once.
    case cancelRecognition
    /// The live text of the field changed.
    case textChanged(String)
    /// The dictation is over: put `text` in the field, and send it when `send` is true.
    case deliver(text: String, send: Bool)
}

/// The dictation as a state machine. No audio, no Apple API: the app layer feeds events and performs effects.
///
/// Rules:
/// - "Send automatically" only applies when the person ended the dictation (tap, silence) or the recogniser
///   gave its final result. After an interruption or an error the text is kept in the field and never sent.
/// - Text that had to be cut to `maxLength` is never sent automatically.
/// - Leaving the screen stops everything and delivers nothing.
public struct DictationMachine: Sendable {
    public private(set) var state: DictationState = .idle
    public var autoSend: Bool
    public let language: VoiceLanguage
    public let maxLength: Int?
    /// Text that was in the field when the dictation started: the transcript is added after it.
    public private(set) var baseText = ""
    /// The cleaned transcript of this dictation so far.
    public private(set) var transcript = ""

    public init(language: VoiceLanguage, autoSend: Bool = false, maxLength: Int? = nil) {
        self.language = language
        self.autoSend = autoSend
        self.maxLength = maxLength
    }

    /// The whole text of the field (base + transcript), cut to `maxLength`.
    public var composedText: String {
        let text = SpokenTextNormalizer.compose(base: baseText, transcript: transcript)
        guard let maxLength, text.count > maxLength else { return text }
        return String(text.prefix(maxLength))
    }

    public var isTruncated: Bool {
        guard let maxLength else { return false }
        return SpokenTextNormalizer.compose(base: baseText, transcript: transcript).count > maxLength
    }

    public mutating func handle(_ event: DictationEvent) -> [DictationEffect] {
        switch event {
        case .microphoneTapped(let text, let explanationSeen):
            switch state {
            case .idle, .failed:
                baseText = text
                transcript = ""
                if explanationSeen {
                    state = .requestingPermissions
                    return [.requestPermissions]
                }
                state = .explainingPermissions
                return [.showPermissionExplanation]
            case .listening:
                return stop()
            default:
                return []
            }

        case .explanationAccepted:
            guard state == .explainingPermissions else { return [] }
            state = .requestingPermissions
            return [.requestPermissions]

        case .explanationDeclined:
            guard state == .explainingPermissions else { return [] }
            state = .idle
            return []

        case .permissionsGranted(let onDevice, let consent):
            guard state == .requestingPermissions else { return [] }
            if onDevice {
                state = .listening
                return [.startRecognition(requireOnDevice: true)]
            }
            if consent {
                state = .listening
                return [.startRecognition(requireOnDevice: false)]
            }
            state = .awaitingServerConsent
            return [.askServerConsent]

        case .permissionsDenied(let permission):
            guard state == .requestingPermissions else { return [] }
            state = .failed(.permissionDenied(permission))
            return []

        case .serverConsentGiven:
            guard state == .awaitingServerConsent else { return [] }
            state = .listening
            return [.startRecognition(requireOnDevice: false)]

        case .serverConsentDeclined:
            guard state == .awaitingServerConsent else { return [] }
            state = .idle
            return []

        case .partialResult(let text):
            guard state.isListening else { return [] }
            transcript = SpokenTextNormalizer.normalize(text, language: language)
            return [.textChanged(composedText)]

        case .finalResult(let text):
            guard state.isListening else { return [] }
            let cleaned = SpokenTextNormalizer.normalize(text, language: language)
            if !cleaned.isEmpty { transcript = cleaned }
            return complete()

        case .silenceDetected:
            guard state == .listening else { return [] }
            return stop()

        case .finishTimedOut:
            guard state == .finishing else { return [] }
            return complete()

        case .interrupted:
            guard state.isListening else {
                if state.isBusy { state = .idle }
                return []
            }
            return end(state: .idle, keepText: true)

        case .screenLeft:
            let wasListening = state.isListening
            state = .idle
            transcript = ""
            return wasListening ? [.cancelRecognition] : []

        case .failed(let failure):
            if state.isListening { return end(state: .failed(failure), keepText: true) }
            if state.isBusy { state = .failed(failure) }
            return []

        case .failureDismissed:
            if case .failed = state { state = .idle }
            return []
        }
    }

    // MARK: Endings

    private mutating func stop() -> [DictationEffect] {
        state = .finishing
        return [.stopRecognition]
    }

    /// The normal ending: the text is delivered, and sent when "send automatically" is on.
    private mutating func complete() -> [DictationEffect] {
        guard !transcript.isEmpty else {
            state = .failed(.noSpeech)
            return [.cancelRecognition]
        }
        let text = composedText
        let send = autoSend && !isTruncated
        state = .idle
        transcript = ""
        return [.cancelRecognition, .deliver(text: text, send: send)]
    }

    /// An ending that was not the person's choice: what was heard stays in the field, never sent.
    private mutating func end(state newState: DictationState, keepText: Bool) -> [DictationEffect] {
        var effects: [DictationEffect] = [.cancelRecognition]
        if keepText, !transcript.isEmpty { effects.append(.deliver(text: composedText, send: false)) }
        state = newState
        transcript = ""
        return effects
    }
}
