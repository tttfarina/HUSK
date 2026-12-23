import SwiftUI

/// The bar above the tabs: the way into the assistant. It looks like the field of the assistant screen but there is
/// only one real field, over there: touching the bar opens it with the keyboard, the microphone opens it listening.
struct CommandBar: View {
    let assistantName: String
    let onOpen: (AssistantStart) -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button { onOpen(.typing) } label: {
                Text("commandbar.placeholder \(assistantName)")
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap, alignment: .leading)
                    .padding(.leading, DSSpace.l)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { onOpen(.voice) } label: {
                Image(systemName: "mic")
                    .font(DSFont.icon)
                    .foregroundStyle(DSColor.textPrimary)
                    .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("voice.talk \(assistantName)"))
        }
        .padding(.trailing, DSSpace.xs)
        .dsPaper(radius: DSRadius.m)
        .padding(.horizontal, DSSpace.l)
        .padding(.vertical, DSSpace.s)
    }
}
