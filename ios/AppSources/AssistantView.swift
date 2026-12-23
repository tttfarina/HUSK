import SwiftUI
import ProfileCore

/// The assistant screen: close, one small menu, and the conversation. The settings (voice, replies, online) are in
/// "More", not here.
struct AssistantView: View {
    let assistant: AssistantSession
    let profileSession: ProfileSession
    let start: AssistantStart

    @State private var showsEditor = false
    @State private var showsCapabilities = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ChatView(assistant: assistant, personName: profileSession.profile.displayName, start: start)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.down")
                                .foregroundStyle(DSColor.textPrimary)
                                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                        }
                        .accessibilityLabel(Text("assistant.close"))
                    }
                    ToolbarItem(placement: .primaryAction) { menu }
                }
                .sheet(isPresented: $showsEditor) {
                    AssistantEditorView(assistant: assistant, profileSession: profileSession)
                }
                .sheet(isPresented: $showsCapabilities) {
                    CapabilitiesView(onTry: { assistant.submit($0) }, onHow: { assistant.showHonesty() })
                }
        }
    }

    private var menu: some View {
        Menu {
            Button { assistant.clearHistory() } label: {
                Label("assistant.newConversation", systemImage: "square.and.pencil")
            }
            .disabled(assistant.thread.messages.isEmpty)
            Button { showsCapabilities = true } label: {
                Label("assistant.capabilities", systemImage: "lightbulb")
            }
            Button { showsEditor = true } label: {
                Label("assistant.customize", systemImage: "paintpalette")
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(DSColor.textPrimary)
                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
        }
        .accessibilityLabel(Text("assistant.menu"))
    }
}
