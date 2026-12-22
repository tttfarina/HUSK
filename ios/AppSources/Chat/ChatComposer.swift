import SwiftUI
import IntentCore

/// The field at the foot of the conversation: several lines that grow (up to five), a send button, optional "send with
/// Return". The text is cut at `MultiIntentSplitter.maxInputLength` characters. Dictation comes in a later step.
struct ChatComposer: View {
    @Binding var text: String
    let assistantName: String
    let returnSends: Bool
    let onSend: () -> Void

    @FocusState private var focused: Bool

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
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
            Button(action: onSend) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(canSend ? DSColor.accent : DSColor.textSecondary)
                    .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            }
            .disabled(!canSend)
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
