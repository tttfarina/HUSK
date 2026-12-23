import SwiftUI
import ConversationCore
import ProfileCore

/// The assistant: the head of the screen, with one small menu, and the conversation. The settings (voice, replies,
/// online) are in the personal space, not here.
struct AssistantView: View {
    let assistant: AssistantSession
    let profileSession: ProfileSession
    @Binding var start: AssistantStart

    @State private var showsEditor = false
    @State private var showsCapabilities = false

    var body: some View {
        ChatView(assistant: assistant, start: $start, onShowCapabilities: { showsCapabilities = true }) {
            HStack {
                Spacer(minLength: 0)
                menu
            }
        }
        .sheet(isPresented: $showsEditor) {
            AssistantEditorView(assistant: assistant, profileSession: profileSession)
        }
        .sheet(isPresented: $showsCapabilities) {
            CapabilitiesView(onTry: { assistant.submit($0) }, onHow: { assistant.showHonesty() })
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
                .font(.system(.title3, weight: .semibold))
                .foregroundStyle(DSColor.textPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("assistant.menu"))
    }
}
