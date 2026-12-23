import SwiftUI
import IntentCore
import ProfileCore

/// The assistant screen: a thin container (title with the avatar, close, menu) around the conversation.
struct AssistantView: View {
    let assistant: AssistantSession
    let profileSession: ProfileSession
    let unclassifiedTasks: Int
    let inboxNotes: Int

    @State private var showsEditor = false
    @State private var confirmClear = false
    @State private var showsCapabilities = false
    @SwiftUI.AppStorage("assistant.returnSends") private var returnSends = false
    @SwiftUI.AppStorage("assistant.instantReplies") private var instantReplies = false
    @SwiftUI.AppStorage(DictationController.autoSendKey) private var voiceAutoSend = false
    @SwiftUI.AppStorage(SpokenReplyService.speakRepliesKey) private var speakReplies = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ChatView(
                assistant: assistant, unclassifiedTasks: unclassifiedTasks, inboxNotes: inboxNotes,
                onShowCapabilities: { showsCapabilities = true })
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { title }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("assistant.close") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) { menu }
                }
                .sheet(isPresented: $showsEditor) {
                    AssistantEditorView(assistant: assistant, profileSession: profileSession)
                }
                .sheet(isPresented: $showsCapabilities) {
                    CapabilitiesView { assistant.submit($0) }
                }
                .confirmationDialog(Text("assistant.history.clear.title"), isPresented: $confirmClear, titleVisibility: .visible) {
                    Button("assistant.history.clear", role: .destructive) { assistant.clearHistory() }
                    Button("task.form.cancel", role: .cancel) {}
                }
        }
    }

    private var title: some View {
        HStack(spacing: DSSpace.s) {
            AssistantAvatar(look: assistant.look, name: assistant.name, size: 28)
                .accessibilityHidden(true)
            Text(assistant.displayName)
                .font(DSFont.headline)
                .foregroundStyle(DSColor.textPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var menu: some View {
        Menu {
            Button { showsEditor = true } label: {
                Label("assistant.customize", systemImage: "paintpalette")
            }
            Button { showsCapabilities = true } label: {
                Label("assistant.capabilities", systemImage: "list.bullet.rectangle")
            }
            Button { assistant.showHonesty() } label: {
                Label("assistant.how", systemImage: "questionmark.circle")
            }
            Button { assistant.undoLast() } label: {
                Label("assistant.undo", systemImage: "arrow.uturn.backward")
            }
            Toggle(isOn: $instantReplies) {
                Label("chat.instantReplies", systemImage: "bolt")
            }
            Toggle(isOn: $returnSends) {
                Label("chat.returnSends", systemImage: "return")
            }
            Toggle(isOn: $voiceAutoSend) {
                Label("voice.autoSend", systemImage: "paperplane")
            }
            Toggle(isOn: $speakReplies) {
                Label("voice.speakReplies", systemImage: "speaker.wave.2")
            }
            Button(role: .destructive) { confirmClear = true } label: {
                Label("assistant.history.clear", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
        }
        .accessibilityLabel(Text("assistant.menu"))
    }
}
