import SwiftUI
import ConversationCore

/// The closed answers of a question, under the last message of the assistant: one pill per answer, never free text.
/// Each pill is a button with its own text; tapping one shows it as the person's answer and carries on.
struct QuickReplyList: View {
    let replies: [QuickReply]
    let label: (QuickReply) -> String
    let onChoose: (QuickReply) -> Void

    var body: some View {
        // Short answers ("30 min", "1 h", "2 h") on one line; long ones under each other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DSSpace.s) { pills }
            VStack(alignment: .leading, spacing: DSSpace.s) { pills }
        }
        .accessibilityElement(children: .contain)
    }

    private var pills: some View {
        ForEach(replies) { reply in
            Button { onChoose(reply) } label: {
                Chip(verbatim: label(reply))
            }
            .buttonStyle(.plain)
        }
    }
}
