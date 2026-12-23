import AVFoundation
import Foundation
import Speech
import VoiceCore

/// What asking for the two permissions led to.
enum SpeechPermissionOutcome: Equatable {
    case granted(onDeviceAvailable: Bool)
    case denied(DictationPermission)
    case languageUnsupported
    case recognizerUnavailable
}

/// The speech-to-text engine, behind a protocol so the controller can be tested with a fake one.
/// Nothing here records to a file or sends audio to a server of ours: the audio goes to the recogniser of the
/// device (or, only after a separate agreement, to Apple's recogniser) and the app keeps only the text.
@MainActor
protocol SpeechRecognizing: AnyObject {
    /// Results and problems, as events of the dictation machine.
    var onEvent: ((DictationEvent) -> Void)? { get set }
    /// Loudness of the microphone, 0 to 1, several times a second while listening.
    var onLevel: ((Double) -> Void)? { get set }
    /// Asks for microphone then speech recognition (answers at once when already decided).
    func requestPermissions() async -> SpeechPermissionOutcome
    func start(requireOnDevice: Bool)
    /// Closes the microphone and waits for the last result.
    func stopListening()
    /// Stops everything now. Safe to call several times.
    func cancel()
}

/// `SFSpeechRecognizer` + `AVAudioEngine`. Not testable without a device: the logic is in `DictationMachine`.
@MainActor
final class AppleSpeechRecognizer: SpeechRecognizing {
    var onEvent: ((DictationEvent) -> Void)?
    var onLevel: ((Double) -> Void)?

    /// Silence after speech that ends the dictation by itself.
    private static let silenceAfterSpeech: Duration = .seconds(2.5)
    /// Nothing said at all.
    private static let silenceBeforeSpeech: Duration = .seconds(8)
    /// Wait for the last result after the person stopped.
    private static let finishDelay: Duration = .seconds(2)

    private let language: VoiceLanguage
    private var recognizer: SFSpeechRecognizer?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timer: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    /// Results of an older session are ignored.
    private var generation = 0
    private var isRunning = false
    private var heardSomething = false
    /// The person stopped: the finish timer must not be replaced by the silence timer.
    private var isStopping = false

    init(language: VoiceLanguage) {
        self.language = language
    }

    // MARK: Permissions

    func requestPermissions() async -> SpeechPermissionOutcome {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.localeIdentifier)) else {
            return .languageUnsupported
        }
        self.recognizer = recognizer

        let speech = await withCheckedContinuation { (continuation: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speech == .authorized else { return .denied(.speechRecognition) }

        // iOS 17: AVAudioApplication replaces AVAudioSession.requestRecordPermission.
        let microphone = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
        }
        guard microphone else { return .denied(.microphone) }

        guard recognizer.isAvailable else { return .recognizerUnavailable }
        return .granted(onDeviceAvailable: recognizer.supportsOnDeviceRecognition)
    }

    // MARK: Start and stop

    func start(requireOnDevice: Bool) {
        cancel()
        guard let recognizer, recognizer.isAvailable else {
            onEvent?(.failed(.recognizerUnavailable))
            return
        }
        generation += 1
        let session = generation
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            // When the device can do it, the audio never leaves it.
            request.requiresOnDeviceRecognition = requireOnDevice
            // A short, closed vocabulary of the assistant could be added here later (contextualStrings).

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                try? audio.setActive(false, options: .notifyOthersOnDeactivation)
                onEvent?(.failed(.noMicrophone))
                return
            }
            Self.installTap(on: input, format: format, request: request) { [weak self] level in
                Task { @MainActor in self?.receive(level: level, session: session) }
            }
            engine.prepare()
            try engine.start()

            self.request = request
            self.engine = engine
            self.isRunning = true
            self.heardSomething = false
            self.isStopping = false
            self.task = Self.makeTask(recognizer: recognizer, request: request) { [weak self] text, isFinal, error in
                Task { @MainActor in self?.receive(text: text, isFinal: isFinal, error: error, session: session) }
            }
            observeInterruptions()
            armTimer(after: Self.silenceBeforeSpeech, event: .silenceDetected, session: session)
        } catch {
            teardown()
            onEvent?(.failed(.noMicrophone))
        }
    }

    func stopListening() {
        guard isRunning, !isStopping else { return }
        isStopping = true
        timer?.cancel()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        armTimer(after: Self.finishDelay, event: .finishTimedOut, session: generation)
    }

    func cancel() {
        generation += 1
        teardown()
    }

    // MARK: Results

    private func receive(level: Double, session: Int) {
        guard session == generation, isRunning, !isStopping else { return }
        onLevel?(level)
    }

    private func receive(text: String?, isFinal: Bool, error: Error?, session: Int) {
        guard session == generation, isRunning else { return }
        if let text, !text.isEmpty {
            heardSomething = true
            if isFinal {
                onEvent?(.finalResult(text))
                return
            }
            onEvent?(.partialResult(text))
            if !isStopping { armTimer(after: Self.silenceAfterSpeech, event: .silenceDetected, session: session) }
            return
        }
        if isFinal {
            onEvent?(.finalResult(""))
        } else if let error {
            onEvent?(.failed(Self.failure(for: error, heardSomething: heardSomething)))
        }
    }

    /// Maps the system error to a short, kind message. Error 1110 of the assistant domain = no speech detected.
    private static func failure(for error: Error, heardSomething: Bool) -> DictationFailure {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return .offline }
        if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 1110 { return .noSpeech }
        return heardSomething ? .other : .noSpeech
    }

    private func armTimer(after delay: Duration, event: DictationEvent, session: Int) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            guard let self, session == self.generation, self.isRunning else { return }
            self.onEvent?(event)
        }
    }

    // MARK: Interruptions

    /// A call, an alarm, Siri, headphones unplugged, the audio engine changed: the dictation stops.
    private func observeInterruptions() {
        let center = NotificationCenter.default
        let stop: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in self?.onEvent?(.interrupted) }
        }
        observers = [
            center.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main, using: stop),
            center.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main, using: stop),
            center.addObserver(
                forName: AVAudioSession.mediaServicesWereLostNotification, object: nil, queue: .main, using: stop)
        ]
    }

    // MARK: Teardown

    private func teardown() {
        timer?.cancel()
        timer = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        let wasRunning = isRunning
        isRunning = false
        if engine?.isRunning == true { engine?.stop() }
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        engine = nil
        request = nil
        task = nil
        if wasRunning {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: Audio-thread helpers (kept outside the main actor on purpose)

    /// The tap runs on the audio thread: it must not be isolated to the main actor.
    private nonisolated static func installTap(
        on input: AVAudioInputNode, format: AVAudioFormat, request: SFSpeechAudioBufferRecognitionRequest,
        onLevel: @escaping @Sendable (Double) -> Void
    ) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            onLevel(VoiceLevelMeter.normalized(rms: rms(of: buffer)))
        }
    }

    /// Loudness of the first channel of a buffer. Nothing of the sound is kept.
    private nonisolated static func rms(of buffer: AVAudioPCMBuffer) -> Float {
        let count = Int(buffer.frameLength)
        guard count > 0, let samples = buffer.floatChannelData?[0] else { return 0 }
        var sum: Float = 0
        for index in 0..<count {
            // `stride` skips the other channels when they are interleaved.
            let sample = samples[index * buffer.stride]
            sum += sample * sample
        }
        return (sum / Float(count)).squareRoot()
    }

    /// The recogniser calls back on its own queue.
    private nonisolated static func makeTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        handler: @escaping @Sendable (String?, Bool, Error?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result?.bestTranscription.formattedString, result?.isFinal ?? false, error)
        }
    }
}
