import SwiftUI

/// One sentence of the conversation: the person's in a rose bubble on the right, the assistant's in a white one after
/// its star. The name is written on the first bubble of a group. One accessibility element: the author, then the
/// sentence (`accessibilityText` is built by the screen, in the language of the app).
struct ChatBubble: View {
    enum Role { case user, assistant }

    let role: Role
    let author: String
    let showsAuthor: Bool
    let text: String
    let accessibilityText: String
    var animated = false
    /// The sentence came from the online assistant: a small cloud and "Online" under it (never colour alone).
    var isOnline = false

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Room kept on the left of the person's bubble, so long sentences never reach the other edge.
    private static let sideRoom: CGFloat = 56

    var body: some View {
        switch role {
        case .user:
            HStack(spacing: 0) {
                Spacer(minLength: Self.sideRoom)
                bubble
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous).fill(DSColor.accentSoft))
            }
        case .assistant:
            HStack(alignment: .top, spacing: DSSpace.s) {
                if !typeSize.isAccessibilitySize {
                    StarBadge().opacity(showsAuthor ? 1 : 0)
                }
                bubble.dsPaper(radius: DSRadius.l)
                Spacer(minLength: 0)
            }
        }
    }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            if showsAuthor {
                Eyebrow(text: Text(verbatim: author)).accessibilityHidden(true)
            }
            sentence
            if isOnline {
                // Spoken as part of the sentence (the screen adds "online answer" to its label).
                Label("chat.online.badge", systemImage: "cloud")
                    .font(DSFont.caption)
                    .foregroundStyle(DSColor.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, DSSpace.l)
        .padding(.vertical, DSSpace.m)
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
