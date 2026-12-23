import SwiftUI

/// One sentence of the conversation: the person's in a quiet bubble on the right, the assistant's as plain text over
/// the whole width. One accessibility element: the author, then the sentence (`accessibilityText` is built by the
/// screen, in the language of the app).
struct ChatBubble: View {
    enum Role { case user, assistant }

    let role: Role
    let text: String
    let accessibilityText: String
    var animated = false
    /// The sentence came from the online assistant: a small cloud and "Online" under it (never colour alone).
    var isOnline = false

    /// Room kept on the left of the person's bubble, so long sentences never reach the other edge.
    private static let sideRoom: CGFloat = 56

    var body: some View {
        switch role {
        case .user:
            HStack(spacing: 0) {
                Spacer(minLength: Self.sideRoom)
                sentence
                    .padding(.horizontal, DSSpace.l)
                    .padding(.vertical, DSSpace.m)
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
            }
        case .assistant:
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                sentence
                if isOnline {
                    // Spoken as part of the sentence (the screen adds "online answer" to its label).
                    Label("chat.online.badge", systemImage: "cloud")
                        .font(DSFont.caption)
                        .foregroundStyle(DSColor.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sentence: some View {
        RevealingText(text: text, animated: animated)
            .font(DSFont.body)
            .foregroundStyle(DSColor.textPrimary)
            .multilineTextAlignment(.leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityText))
    }
}
