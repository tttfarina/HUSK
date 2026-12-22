import SwiftUI

/// The bar kept above the tabs: type a request, see local suggestions, send. The avatar opens the assistant.
/// No dictation yet (planned for a later step).
struct CommandBar: View {
    let assistant: AssistantSession
    let onOpen: () -> Void
    /// Called after a request was sent.
    let onSubmitted: () -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    private var suggestions: [String] {
        focused ? assistant.suggestions(for: text) : []
    }

    var body: some View {
        VStack(spacing: 4) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button { text = suggestion } label: {
                    HStack {
                        Image(systemName: "text.cursor")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(suggestion)
                            .font(.callout)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("commandbar.suggestion.hint"))
            }
            HStack(spacing: 8) {
                Button(action: onOpen) {
                    AssistantAvatar(name: assistant.name, size: 36)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("assistant.open \(assistant.displayName)"))

                TextField("commandbar.placeholder \(assistant.displayName)", text: $text)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(.quaternary, in: Capsule())

                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(Text("commandbar.send"))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func send() {
        let typed = text
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        text = ""
        focused = false
        assistant.submit(typed)
        onSubmitted()
    }
}
