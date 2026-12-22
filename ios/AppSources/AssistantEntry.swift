import SwiftUI
import ProfileCore

/// What every screen needs to show the assistant's avatar at the top right and open the assistant.
/// Set once by the root view; nil when the assistant is not available (the avatar is then not shown).
struct AssistantEntry {
    let look: AssistantLook
    let name: String
    let open: () -> Void
}

private struct AssistantEntryKey: EnvironmentKey {
    static let defaultValue: AssistantEntry? = nil
}

extension EnvironmentValues {
    var assistantEntry: AssistantEntry? {
        get { self[AssistantEntryKey.self] }
        set { self[AssistantEntryKey.self] = newValue }
    }
}

/// The avatar button of the top bar. Always the look the person chose.
struct AssistantToolbarModifier: ViewModifier {
    @Environment(\.assistantEntry) private var entry

    func body(content: Content) -> some View {
        content.toolbar {
            if let entry {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: entry.open) {
                        AssistantAvatar(look: entry.look, size: 34)
                            .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                    }
                    .accessibilityLabel(Text("assistant.open \(entry.name)"))
                }
            }
        }
    }
}

extension View {
    /// Adds the assistant's avatar at the top right of a screen that sits in a `NavigationStack`.
    func assistantToolbar() -> some View { modifier(AssistantToolbarModifier()) }
}
