import SwiftUI

/// One bubble of the conversation: the person's on the right (accent fill), the assistant's on the left (soft surface).
/// The corner next to the avatar is sharper on the last bubble of a group. One accessibility element: the author, then
/// the sentence (`accessibilityText` is built by the screen, in the language of the app).
struct ChatBubble: View {
    enum Role { case user, assistant }

    let role: Role
    let text: String
    let accessibilityText: String
    var animated = false
    var endsGroup = true
    /// The sentence came from the online assistant: a small cloud and "Online" under it (never colour alone).
    var isOnline = false

    /// Room kept on the side opposite to the bubble, so long sentences never reach the other edge.
    private static let sideRoom: CGFloat = 48
    private static let sharpCorner: CGFloat = 6

    private var shape: UnevenRoundedRectangle {
        let big = DSRadius.m
        switch role {
        case .user:
            return UnevenRoundedRectangle(
                topLeadingRadius: big, bottomLeadingRadius: big,
                bottomTrailingRadius: endsGroup ? Self.sharpCorner : big, topTrailingRadius: big, style: .continuous)
        case .assistant:
            return UnevenRoundedRectangle(
                topLeadingRadius: big, bottomLeadingRadius: endsGroup ? Self.sharpCorner : big,
                bottomTrailingRadius: big, topTrailingRadius: big, style: .continuous)
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            if role == .user { Spacer(minLength: Self.sideRoom) }
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                bubble
                if isOnline {
                    // Spoken as part of the bubble (the screen adds "online answer" to its label).
                    Label("chat.online.badge", systemImage: "cloud")
                        .font(DSFont.caption)
                        .foregroundStyle(DSColor.textSecondary)
                        .padding(.leading, DSSpace.s)
                        .accessibilityHidden(true)
                }
            }
            if role == .assistant { Spacer(minLength: Self.sideRoom) }
        }
    }

    private var bubble: some View {
        RevealingText(text: text, animated: animated)
            .font(DSFont.body)
            .foregroundStyle(role == .user ? DSColor.onAccent : DSColor.textPrimary)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, DSSpace.l)
            .padding(.vertical, DSSpace.m)
            .background(shape.fill(role == .user ? DSColor.accent : DSColor.surface))
            .overlay(shape.stroke(DSColor.separator, lineWidth: role == .user ? 0 : 1))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityText))
    }
}

/// The small avatar at the foot of a group of assistant bubbles, or an empty space of the same size so that the
/// bubbles of a group line up.
struct ChatAvatarSlot: View {
    static let size: CGFloat = 32

    let isVisible: Bool
    let assistant: AssistantSession

    var body: some View {
        if isVisible {
            AssistantAvatar(look: assistant.look, name: assistant.name, size: Self.size)
        } else {
            Color.clear.frame(width: Self.size, height: Self.size)
        }
    }
}
