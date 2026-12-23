import SwiftUI
import IntentCore

/// The welcome of an empty conversation: the assistant, one warm sentence, and things to tap to start (an example with
/// several things at once, then simple ideas). What was kept from earlier visits is listed quietly at the bottom.
struct ChatEmptyState: View {
    let assistant: AssistantSession
    let examples: [String]
    let suggestions: [ChatSuggestion]
    let onSend: (String) -> Void
    let onShowCapabilities: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.xl) {
            VStack(spacing: DSSpace.m) {
                AssistantAvatar(look: assistant.look, name: assistant.name, size: 96, describes: true)
                Text("assistant.greeting \(assistant.displayName)")
                    .font(DSFont.title2)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text("chat.empty.message")
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)

            section("chat.examples.title") {
                ForEach(examples, id: \.self) { example in
                    Button { onSend(example) } label: {
                        Chip(verbatim: example, systemImage: "text.bubble")
                    }
                    .buttonStyle(.plain)
                }
            }

            // What the assistant does, so that nothing it declines is a surprise.
            Button(action: onShowCapabilities) {
                Chip("assistant.capabilities", systemImage: "questionmark.circle", tint: DSColor.accentSoft)
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("capabilities.open.hint"))

            section("chat.suggestions.title") {
                ForEach(suggestions) { suggestion in
                    Button { onSend(suggestion.sentence) } label: {
                        Chip(verbatim: suggestion.label, tint: DSColor.accentSoft)
                    }
                    .buttonStyle(.plain)
                }
            }

            earlier
        }
        .padding(.vertical, DSSpace.l)
    }

    private func section<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            SectionHeader(title: title)
            content()
        }
    }

    /// The last things said in earlier visits (light, erasable from the menu).
    @ViewBuilder
    private var earlier: some View {
        if !assistant.previous.isEmpty {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                SectionHeader(title: "assistant.history.title", tint: DSColor.textSecondary)
                ForEach(assistant.previous.suffix(4)) { entry in
                    Text(entry.kind == .request ? entry.text : L10n.string(entry.text, entry.argument))
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                }
            }
        }
    }
}
