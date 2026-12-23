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
    /// True in the plain list used with the largest text sizes: the title is never cut.
    var wraps = false

    private var isMuted: Bool { status == .done || status == .toReplan }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: block.icon.systemName)
                .font(DSFont.icon)
                .foregroundStyle(block.color.color)
                .frame(minWidth: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.title)
                    .font(DSFont.subheadline)
                    .foregroundStyle(DSColor.textPrimary)
                    .lineLimit(wraps ? nil : (isCompact ? 2 : 3))
                    .minimumScaleFactor(isCompact ? 0.85 : 1)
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
        .background(block.color.color.opacity(isMuted ? 0.04 : 0.1))
        .overlay(alignment: .leading) {
            Rectangle().fill(block.color.color).frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: DSRadius.s))
        .overlay {
            if status == .toReplan {
                RoundedRectangle(cornerRadius: DSRadius.s)
                    .strokeBorder(DSColor.control, style: StrokeStyle(lineWidth: 1, dash: [4]))
            } else if status == .current {
                RoundedRectangle(cornerRadius: DSRadius.s).strokeBorder(block.color.color, lineWidth: 1)
            }
        }
        // Opaque while dragged, so the hours behind do not mix with the text.
        .background(isLifted ? DSColor.surface : Color.clear, in: RoundedRectangle(cornerRadius: DSRadius.s))
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch status {
        case .done:
            Image(systemName: "checkmark").foregroundStyle(DSColor.done).accessibilityHidden(true)
        case .toReplan:
            Image(systemName: "arrow.uturn.forward.circle").foregroundStyle(.secondary).accessibilityHidden(true)
        case .current:
            Image(systemName: "play").foregroundStyle(DSColor.textPrimary).accessibilityHidden(true)
        case .upcoming:
            EmptyView()
        }
    }
}
