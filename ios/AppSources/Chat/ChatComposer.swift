import SwiftUI
import IntentCore
import VoiceCore

/// The field at the foot of the conversation: several lines that grow (up to five), a send button, optional "send with
/// Return". The text is cut at `MultiIntentSplitter.maxInputLength` characters. The microphone dictates into the
/// field (live text, correction before sending, optional automatic sending).
@MainActor
struct ChatComposer: View {
    @Binding var text: String
    let assistantName: String
    let returnSends: Bool
    let onSend: () -> Void

    @FocusState private var focused: Bool
    @State private var dictation = DictationController.make(maxLength: MultiIntentSplitter.maxInputLength)
    @Environment(\.scenePhase) private var scenePhase

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: DSSpace.s) {
            DictationStatusView(controller: dictation)
            row
        }
        .dictationPresentation(dictation)
        .onAppear {
            dictation.onText = { text = $0 }
            dictation.onSend = { onSend() }
        }
        .onDisappear { dictation.screenLeft() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { dictation.screenLeft() }
        }
    }

    private var row: some View {
        HStack(alignment: .bottom, spacing: DSSpace.s) {
            TextField("commandbar.placeholder \(assistantName)", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .font(DSFont.body)
                .foregroundStyle(DSColor.textPrimary)
                .focused($focused)
                .submitLabel(returnSends ? .send : .return)
                .padding(.horizontal, DSSpace.l)
                .padding(.vertical, DSSpace.m)
                .frame(minHeight: DSMetrics.minTap)
                .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surface))
                .overlay(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).stroke(DSColor.separator, lineWidth: 1))
                .onChange(of: text) { _, newValue in handleChange(newValue) }
                .disabled(dictation.state.isListening)
            MicrophoneButton(controller: dictation, currentText: text)
            Button(action: onSend) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(canSend ? DSColor.accent : DSColor.textSecondary)
                    .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            }
            .disabled(!canSend || dictation.state.isListening)
            .accessibilityLabel(Text("commandbar.send"))
        }
    }

    private func handleChange(_ newValue: String) {
        if newValue.count > MultiIntentSplitter.maxInputLength {
            text = String(newValue.prefix(MultiIntentSplitter.maxInputLength))
            return
        }
        // "Send with Return": the line break typed by Return sends instead.
        if returnSends, newValue.hasSuffix("\n") {
            text = String(newValue.dropLast())
            onSend()
        }
    }
}
