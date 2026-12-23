import SwiftUI

/// The three places of the app.
enum AppTab: Hashable { case lists, assistant, day }

/// The bar at the foot of the screen: three symbols, no word. The assistant is in the middle, on a raised disc.
/// Every symbol keeps its name for VoiceOver and for the large content viewer (long press with a very large text).
struct AppBar: View {
    @Binding var selection: AppTab
    /// Nil when the assistant is not available: the bar then has two symbols.
    let assistantName: String?
    /// A long press on the star: the assistant opens listening.
    let onTalk: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            item(.lists, symbol: "checkmark.square", label: "tab.lists")
            if let assistantName { star(name: assistantName) }
            item(.day, symbol: "calendar", label: "tab.day")
        }
        .padding(.horizontal, DSSpace.l)
        .padding(.top, DSSpace.s)
        .padding(.bottom, DSSpace.xs)
        .background(alignment: .top) {
            DSColor.surface
                .overlay(alignment: .top) {
                    Rectangle().fill(DSColor.separator).frame(height: DSMetrics.hairline)
                }
                .ignoresSafeArea(edges: .bottom)
        }
        // Symbols do not need to grow without end: the names are read in the large content viewer.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func item(_ tab: AppTab, symbol: String, label: LocalizedStringKey) -> some View {
        let isSelected = selection == tab
        return Button { selection = tab } label: {
            Image(systemName: symbol)
                .font(.system(.title3, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? DSColor.accentText : DSColor.textSecondary)
                .frame(width: 60, height: 36)
                .background { if isSelected { Capsule().fill(DSColor.accentSoft) } }
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
    }

    private func star(name: String) -> some View {
        let isSelected = selection == .assistant
        return Circle()
            .fill(DSColor.accent)
            .overlay { SparkleShape().fill(DSColor.star).frame(width: 30, height: 32) }
            .frame(width: 64, height: 64)
            .padding(5)
            .background(Circle().fill(isSelected ? DSColor.accentSoft : DSColor.surface))
            .overlay(Circle().strokeBorder(
                isSelected ? DSColor.accentText : DSColor.separator, lineWidth: DSMetrics.hairline))
            .contentShape(Circle())
            .onTapGesture { selection = .assistant }
            .onLongPressGesture(minimumDuration: 0.4) { talk() }
            // The disc rises above the bar without making it taller.
            .padding(.top, -26)
            .frame(maxWidth: .infinity)
            .sensoryFeedback(.selection, trigger: isSelected)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("assistant.open \(name)"))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = .assistant }
            .accessibilityAction(named: Text("voice.talk \(name)")) { talk() }
    }

    private func talk() {
        selection = .assistant
        onTalk()
    }
}
