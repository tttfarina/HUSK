import SwiftUI
import IntentCore
import VoiceCore

/// The one field of the assistant: several lines that grow (up to six), the microphone, send. The text is cut at
/// `MultiIntentSplitter.maxInputLength` characters.
struct ChatComposer: View {
    @Binding var text: String
    let assistantName: String
    let returnSends: Bool
    let dictation: DictationController
    let focused: FocusState<Bool>.Binding
    let onSend: () -> Void

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField("commandbar.placeholder \(assistantName)", text: $text, axis: .vertical)
                .lineLimit(1...6)
                .font(DSFont.body)
                .foregroundStyle(DSColor.textPrimary)
                .tint(DSColor.accent)
                .focused(focused)
                .submitLabel(returnSends ? .send : .return)
                .padding(.leading, DSSpace.l)
                .padding(.vertical, DSSpace.m)
                .frame(minHeight: DSMetrics.minTap)
                .onChange(of: text) { _, newValue in handleChange(newValue) }
            MicrophoneButton(controller: dictation) {
                focused.wrappedValue = false
                dictation.tapMicrophone(currentText: text)
            }
            sendButton
        }
        .padding(DSSpace.xs)
        .background(RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous).fill(DSColor.surface))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous).stroke(DSColor.separator, lineWidth: 1))
        .dsShadow()
    }

    private var sendButton: some View {
        Button(action: onSend) {
            Image(systemName: "arrow.up")
                .font(.body.weight(.bold))
                .foregroundStyle(canSend ? DSColor.onAccent : DSColor.textSecondary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(canSend ? DSColor.accent : DSColor.surfaceMuted))
                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(Text("commandbar.send"))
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
