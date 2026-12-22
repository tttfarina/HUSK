import SwiftUI
import PlannerCore

/// One block of the timeline: icon, title, times. Colour is never the only signal.
struct PlannerBlockView: View {
    let block: PlannerBlock
    let status: BlockStatus
    let startText: String
    let endText: String
    let isCompact: Bool
    let isLifted: Bool

    private var isMuted: Bool { status == .done || status == .toReplan }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: block.icon.systemName)
                .font(.body)
                .foregroundStyle(block.color.color)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(.subheadline.weight(.semibold))
                    .strikethrough(status == .done)
                    .lineLimit(isCompact ? 1 : 3)
                if !isCompact {
                    Text("planner.block.times \(startText) \(endText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(PlannerFormat.minutes(block.durationMinutes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if status == .toReplan {
                        Text("planner.status.toReplan")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
            statusIcon
        }
        .padding(.horizontal, 8)
        .padding(.vertical, isCompact ? 0 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(block.color.color.opacity(isMuted ? 0.08 : 0.2))
        .overlay(alignment: .leading) {
            Rectangle().fill(block.color.color).frame(width: 4)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if status == .toReplan {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4]))
            } else if status == .current {
                RoundedRectangle(cornerRadius: 8).strokeBorder(.primary, lineWidth: 2)
            }
        }
        .opacity(status == .done ? 0.65 : 1)
        .shadow(radius: isLifted ? 6 : 0)
        .scaleEffect(isLifted ? 1.02 : 1)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch status {
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).accessibilityHidden(true)
        case .toReplan:
            Image(systemName: "arrow.uturn.forward.circle").foregroundStyle(.secondary).accessibilityHidden(true)
        case .current:
            Image(systemName: "play.circle.fill").foregroundStyle(.primary).accessibilityHidden(true)
        case .upcoming:
            EmptyView()
        }
    }
}
