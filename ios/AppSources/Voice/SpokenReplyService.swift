import AVFoundation
import Foundation
import Observation
import UIKit
import VoiceCore

/// Reads the assistant's answers aloud with the voice of the system, in the language of the app. Optional and off by
/// default (setting "voice.speakReplies"). The text read is the one already shown: nothing is sent anywhere.
@MainActor
@Observable
final class SpokenReplyService: NSObject, AVSpeechSynthesizerDelegate {
    nonisolated static let speakRepliesKey = "voice.speakReplies"

    private(set) var isSpeaking = false
    /// Sound cut for this session with the speaker button (the setting itself is not changed).
    private(set) var isMuted = false

    /// Cuts or restores the voice for this session (cutting also stops what is being read).
    func setMuted(_ muted: Bool) {
        isMuted = muted
        if muted { stop() }
    }

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    /// The sentence being read: a late callback about an older one (cut short) is ignored.
    @ObservationIgnored private var currentID: ObjectIdentifier?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Speaks `text` when the setting is on, the sound is not cut, and VoiceOver is off.
    func speakIfAllowed(_ text: String, enabled: Bool) {
        guard SpokenReply.shouldSpeak(
            enabled: enabled, muted: isMuted, voiceOverRunning: UIAccessibility.isVoiceOverRunning) else { return }
        let speakable = SpokenReply.speakableText(text)
        guard !speakable.isEmpty else { return }
        stop()
        let language = VoiceLanguage(code: Bundle.main.preferredLocalizations.first)
        let utterance = AVSpeechUtterance(string: speakable)
        utterance.voice = AVSpeechSynthesisVoice(language: language.localeIdentifier)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            return
        }
        currentID = ObjectIdentifier(utterance)
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        currentID = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        finish()
    }

    private func finish() {
        guard isSpeaking else { return }
        isSpeaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: AVSpeechSynthesizerDelegate (called off the main actor)

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in if self.currentID == id { self.finish() } }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in if self.currentID == id { self.finish() } }
    }
}
