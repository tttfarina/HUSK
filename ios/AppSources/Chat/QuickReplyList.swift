import SwiftUI
import ConversationCore

/// The closed answers of a question, under the last message of the assistant: one small pill per answer, side by side,
/// on as many lines as needed. Tapping one shows it as the person's answer and carries on; typing works as well.
struct QuickReplyList: View {
    let replies: [QuickReply]
    let label: (QuickReply) -> String
    let onChoose: (QuickReply) -> Void

    var body: some View {
        FlowLayout(spacing: DSSpace.s) {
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

/// Puts views side by side and goes to the next line when there is no room left.
struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, in: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, in: bounds.width).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, in width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            // A very long answer (or a very large text) wraps inside its own pill.
            let size = subview.sizeThatFits(ProposedViewSize(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (size: CGSize(width: widest, height: y + lineHeight), frames: frames)
    }
}
