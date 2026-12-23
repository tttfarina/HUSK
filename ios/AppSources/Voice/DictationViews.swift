import SwiftUI
import UIKit
import VoiceCore

// The pieces of the interface around the dictation: the microphone button, the message when it did not work, and the
// explanation / agreement shown before the first use. What is shown while listening is `VoiceListeningView`.

// MARK: - Microphone button

struct MicrophoneButton: View {
    let controller: DictationController
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "mic")
                .font(.body.weight(.medium))
                .foregroundStyle(DSColor.textPrimary)
                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(controller.state.isBusy)
        .accessibilityLabel(Text("voice.start"))
        .accessibilityHint(Text("voice.hint"))
    }
}

// MARK: - Status line

extension DictationFailure {
    /// String Catalog key of the short, kind message.
    var messageKey: String {
        switch self {
        case .permissionDenied(.microphone): return "voice.error.microphone"
        case .permissionDenied(.speechRecognition): return "voice.error.speech"
        case .languageUnsupported: return "voice.error.language"
        case .recognizerUnavailable: return "voice.error.unavailable"
        case .noMicrophone: return "voice.error.noMicrophone"
        case .offline: return "voice.error.offline"
        case .noSpeech: return "voice.error.noSpeech"
        case .other: return "voice.error.other"
        }
    }

    var isPermissionRelated: Bool {
        if case .permissionDenied = self { return true }
        return false
    }
}

/// A short message when the dictation did not work, nothing otherwise.
struct DictationStatusView: View {
    let controller: DictationController
    @Environment(\.openURL) private var openURL

    var body: some View {
        if case .failed(let failure) = controller.state { failureCard(failure) }
    }

    private func failureCard(_ failure: DictationFailure) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            Text(LocalizedStringKey(failure.messageKey))
                .font(DSFont.callout)
                .foregroundStyle(DSColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DSSpace.s) {
                if failure.isPermissionRelated {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Text("voice.openSettings").frame(minHeight: DSMetrics.minTap)
                    }
                }
                Spacer(minLength: 0)
                Button { controller.dismissFailure() } label: {
                    Text("voice.dismiss").frame(minHeight: DSMetrics.minTap)
                }
            }
            .font(DSFont.callout)
        }
        .padding(DSSpace.m)
        .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityNotification.Announcement(L10n.string(failure.messageKey)).post() }
    }
}

// MARK: - Explanation and agreement

private struct DictationPresentation: ViewModifier {
    let controller: DictationController

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { controller.state == .explainingPermissions },
                set: { shown in
                    if !shown, controller.state == .explainingPermissions { controller.explanationDeclined() }
                })
            ) {
                VoiceExplanationSheet(controller: controller)
                    .presentationDetents([.medium, .large])
            }
            .alert(
                Text("voice.server.title"),
                isPresented: Binding(
                    get: { controller.state == .awaitingServerConsent },
                    set: { shown in
                        if !shown, controller.state == .awaitingServerConsent { controller.serverConsent(given: false) }
                    })
            ) {
                Button("voice.server.accept") { controller.serverConsent(given: true) }
                Button("voice.server.decline", role: .cancel) { controller.serverConsent(given: false) }
            } message: {
                Text("voice.server.message")
            }
    }
}

extension View {
    /// The explanation before the first permission prompt, and the separate agreement when the device cannot
    /// transcribe the language by itself.
    func dictationPresentation(_ controller: DictationController) -> some View {
        modifier(DictationPresentation(controller: controller))
    }
}

/// Shown once, before the system asks for the microphone and speech recognition.
private struct VoiceExplanationSheet: View {
    let controller: DictationController

    var body: some View {
        ScrollView {
            VStack(spacing: DSSpace.l) {
                Image(systemName: "waveform.and.mic")
                    .font(.largeTitle)
                    .imageScale(.large)
                    .foregroundStyle(DSColor.accentText)
                    .padding(.top, DSSpace.xl)
                    .accessibilityHidden(true)
                Text("voice.explain.title")
                    .font(DSFont.title2)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: DSSpace.m) {
                    line("mic", "voice.explain.mic")
                    line("lock.shield", "voice.explain.private")
                    line("pencil", "voice.explain.edit")
                }
                SoftButton(title: "voice.explain.continue") { controller.explanationAccepted() }
                Button { controller.explanationDeclined() } label: {
                    Text("voice.explain.later")
                        .font(DSFont.callout)
                        .frame(minHeight: DSMetrics.minTap)
                }
            }
            .padding(DSSpace.l)
        }
        .background(DSColor.background.ignoresSafeArea())
    }

    private func line(_ symbol: String, _ key: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: DSSpace.m) {
            Image(systemName: symbol)
                .foregroundStyle(DSColor.accentText)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(key)
                .font(DSFont.body)
                .foregroundStyle(DSColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
