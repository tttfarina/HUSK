import SwiftUI
import ConversationCore

/// A suggestion under the conversation: what is shown on the pill, and the sentence it sends.
struct ChatSuggestion: Identifiable, Equatable {
    let id: String
    let label: String
    let sentence: String
}

/// The closed answers of a question, under the last message of the assistant: one pill per answer, never free text.
/// Each pill is a button with its own text; tapping one shows it as the person's answer and carries on.
struct QuickReplyList: View {
    let replies: [QuickReply]
    let label: (QuickReply) -> String
    let onChoose: (QuickReply) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            ForEach(replies) { reply in
                Button { onChoose(reply) } label: {
                    Chip(verbatim: label(reply), tint: DSColor.accentSoft)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A row of suggestions that scrolls sideways, above the field: starter ideas for the moment and the three quick
/// pills ("Tired", "Short on time", "Something came up").
struct SuggestionStrip: View {
    let suggestions: [ChatSuggestion]
    let onChoose: (ChatSuggestion) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DSSpace.s) {
                ForEach(suggestions) { suggestion in
                    Button { onChoose(suggestion) } label: {
                        Chip(verbatim: suggestion.label)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, DSSpace.l)
            .padding(.vertical, DSSpace.xs)
        }
        .accessibilityLabel(Text("chat.suggestions.a11y"))
    }
}
