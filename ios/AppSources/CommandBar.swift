import SwiftUI
import IntentCore
import OnboardingCore
import ProfileCore
import VoiceCore

/// The rounded bar that floats above the tabs: type a request, see local suggestions, send.
/// The assistant itself opens from its avatar at the top right of each screen.
/// The microphone dictates into the field (see `DictationController`); the text can be corrected before sending.
@MainActor
struct CommandBar: View {
    let assistant: AssistantSession
    /// Called after a request was sent.
    let onSubmitted: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var dictation = DictationController.make(maxLength: MultiIntentSplitter.maxInputLength)
    @Environment(\.scenePhase) private var scenePhase

    private var suggestions: [String] {
        focused ? assistant.suggestions(for: text) : []
    }

    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: DSSpace.s) {
            if !focused && text.isEmpty { quickPills }
            if !suggestions.isEmpty { suggestionList }
            DictationStatusView(controller: dictation)
            field
        }
        .padding(.horizontal, DSSpace.m)
        .padding(.top, DSSpace.s)
        .padding(.bottom, DSSpace.s)
        .dictationPresentation(dictation)
        .onAppear {
            dictation.onText = { text = $0 }
            dictation.onSend = { send() }
        }
        .onDisappear { dictation.screenLeft() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { dictation.screenLeft() }
        }
    }

    private var field: some View {
        HStack(spacing: DSSpace.s) {
            Image(systemName: "sparkles")
                .foregroundStyle(DSColor.accentText)
                .padding(.leading, DSSpace.m)
                .accessibilityHidden(true)
            TextField("commandbar.placeholder \(assistant.displayName)", text: $text)
                .font(DSFont.body)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
                .frame(minHeight: DSMetrics.minTap)
                .disabled(dictation.state.isListening)
            MicrophoneButton(controller: dictation, currentText: text)
            if canSend {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                        .foregroundStyle(DSColor.accent)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .accessibilityLabel(Text("commandbar.send"))
                .disabled(dictation.state.isListening)
            }
        }
        .padding(.trailing, DSSpace.xs)
        .background(Capsule().fill(DSColor.surface))
        .overlay(Capsule().stroke(DSColor.separator, lineWidth: 1))
        .dsShadow()
    }

    private var suggestionList: some View {
        VStack(spacing: 0) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button { text = suggestion } label: {
                    HStack(spacing: DSSpace.s) {
                        Image(systemName: "text.cursor")
                            .foregroundStyle(DSColor.textSecondary)
                            .accessibilityHidden(true)
                        Text(suggestion)
                            .font(DSFont.callout)
                            .foregroundStyle(DSColor.textPrimary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, DSSpace.l)
                    .frame(minHeight: DSMetrics.minTap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("commandbar.suggestion.hint"))
            }
        }
        .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surface))
        .dsShadow()
    }

    /// "Tired", "Short on time", "Something came up": one tap sends the matching sentence, like a typed request.
    private var quickPills: some View {
        let language = AppLanguage.current
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DSSpace.s) {
                ForEach(assistant.quickChips, id: \.id) { chip in
                    Button {
                        assistant.submit(chip.text[language])
                        notifySubmitted()
                    } label: {
                        Chip(verbatim: L10n.string("quick.\(chip.id)"))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, DSSpace.xs)
        }
    }

    private func send() {
        let typed = text
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        text = ""
        focused = false
        assistant.submit(typed)
        notifySubmitted()
    }

    /// The assistant opens after the sentence is in the conversation (one turn later), so a route opened by the
    /// answer is not closed again by the opening.
    private func notifySubmitted() {
        Task { @MainActor in
            await Task.yield()
            onSubmitted()
        }
    }
}
