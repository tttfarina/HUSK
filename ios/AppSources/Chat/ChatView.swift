import SwiftUI
import ConversationCore
import IntentCore

/// The conversation with the assistant: bubbles, the typing moment, cards to approve in the thread, closed answers
/// as pills, suggestions and the field. Everything is local; nothing is written before "Approve".
struct ChatView: View {
    let assistant: AssistantSession
    let unclassifiedTasks: Int
    let inboxNotes: Int
    /// Opens "What I can do" (examples by category).
    let onShowCapabilities: () -> Void

    @State private var text = ""
    @State private var editing: CardEditTarget?
    @State private var showsConsent = false
    @SwiftUI.AppStorage("assistant.returnSends") private var returnSends = false
    @SwiftUI.AppStorage("assistant.instantReplies") private var instantReplies = false
    @SwiftUI.AppStorage(SpokenReplyService.speakRepliesKey) private var speakReplies = false
    @State private var speaker = SpokenReplyService()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let bottomID = "chat.bottom"

    var body: some View {
        VStack(spacing: 0) {
            conversation
            if assistant.pendingProposalCount >= 2 { approveAllBar }
            if let online = assistant.online { OnlineStatusLine(online: online) }
            if showsSuggestions {
                SuggestionStrip(suggestions: suggestions) { send($0.sentence) }
            }
            if speakReplies && (speaker.isSpeaking || speaker.isMuted) { voiceControl }
            ChatComposer(
                text: $text, assistantName: assistant.displayName, returnSends: returnSends,
                onSend: sendTyped)
                .padding(.horizontal, DSSpace.l)
                .padding(.vertical, DSSpace.s)
                .background(DSColor.background)
        }
        .dsScreenBackground()
        .sheet(item: $editing) { target in
            CardEditSheet(proposal: target.proposal, card: target.card) { assistant.touch() }
        }
        .sheet(isPresented: $showsConsent) {
            if let online = assistant.online { OnlineConsentView(online: online) }
        }
        .onAppear {
            syncAnimation()
            // Asked once, before the first sentence could be sent: never in the middle of a conversation.
            if assistant.online?.shouldAskConsent == true { showsConsent = true }
        }
        .onChange(of: reduceMotion) { syncAnimation() }
        .onChange(of: instantReplies) { syncAnimation() }
        // Read aloud only a new answer (never the history shown when the screen opens), and only if the setting is on.
        .onChange(of: assistant.thread.messages.last?.id) { speakLastAnswer() }
        .onChange(of: speakReplies) { if !speakReplies { speaker.stop() } }
        .onDisappear { speaker.stop() }
        .sensoryFeedback(.impact(weight: .light), trigger: assistant.sentCount)
    }

    private func speakLastAnswer() {
        if case .assistantText(let value)? = messages.last?.content {
            speaker.speakIfAllowed(value, enabled: speakReplies)
        }
    }

    /// Cut or restore the voice of the answers (this session only). Shown while something is read, or when muted.
    private var voiceControl: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                speaker.setMuted(!speaker.isMuted)
            } label: {
                Chip(
                    speaker.isMuted ? "voice.reply.unmute" : "voice.reply.mute",
                    systemImage: speaker.isMuted ? "speaker.wave.2" : "speaker.slash")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, DSSpace.l)
        .padding(.top, DSSpace.s)
    }

    private func syncAnimation() {
        assistant.animatesReplies = !reduceMotion && !instantReplies
    }

    // MARK: Conversation

    private var messages: [ConversationMessage] { assistant.thread.messages }

    @ViewBuilder
    private var conversation: some View {
        if messages.isEmpty && !assistant.isTyping {
            ScrollView {
                ChatEmptyState(
                    assistant: assistant, examples: assistant.exampleSentences(),
                    suggestions: suggestions, onSend: send,
                    onShowCapabilities: onShowCapabilities)
                    .padding(.horizontal, DSSpace.l)
            }
            .scrollDismissesKeyboard(.interactively)
        } else {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DSSpace.xs) {
                        ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                            row(message, layout: assistant.thread.layout(at: index))
                                .id(message.id)
                        }
                        if assistant.isTyping { typingRow }
                        Color.clear.frame(height: 1).id(Self.bottomID)
                    }
                    .padding(.horizontal, DSSpace.l)
                    .padding(.vertical, DSSpace.m)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: assistant.changeCount) { scrollToBottom(reader) }
                .onChange(of: assistant.isTyping) { scrollToBottom(reader) }
                .onAppear { reader.scrollTo(Self.bottomID, anchor: .bottom) }
            }
        }
    }

    private func scrollToBottom(_ reader: ScrollViewProxy) {
        if reduceMotion {
            reader.scrollTo(Self.bottomID, anchor: .bottom)
        } else {
            withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo(Self.bottomID, anchor: .bottom) }
        }
    }

    @ViewBuilder
    private func row(_ message: ConversationMessage, layout: ConversationThread.Layout) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.xs) {
            if layout.showsTimestamp {
                Text(message.date, format: .dateTime.hour().minute())
                    .font(DSFont.caption)
                    .foregroundStyle(DSColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, DSSpace.s)
                    .accessibilityHidden(true)
            }
            switch message.content {
            case .user(let value):
                ChatBubble(
                    role: .user, text: value,
                    accessibilityText: spoken(author: L10n.string("chat.author.you"), value),
                    endsGroup: layout.endsGroup)
            case .assistantText(let value):
                assistantLine(layout: layout) {
                    ChatBubble(
                        role: .assistant, text: value,
                        accessibilityText: spoken(
                            author: assistant.displayName, value, online: assistant.onlineIDs.contains(message.id)),
                        animated: assistant.animatedIDs.contains(message.id),
                        endsGroup: layout.endsGroup, isOnline: assistant.onlineIDs.contains(message.id))
                }
                .onAppear { announce(value, id: message.id) }
            case .system(let value):
                Text(value)
                    .font(DSFont.footnote)
                    .foregroundStyle(DSColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DSSpace.xs)
            case .proposal(let proposal):
                assistantLine(layout: layout, showsAvatar: false) {
                    ProposalCardInline(assistant: assistant, proposal: proposal) { editing = $0 }
                }
            case .quickReplies(let replies):
                QuickReplyList(replies: replies, label: { assistant.label(of: $0) }, onChoose: { assistant.choose($0) })
                    .padding(.leading, ChatAvatarSlot.size + DSSpace.s)
            }
        }
        .padding(.bottom, layout.endsGroup ? DSSpace.s : 0)
    }

    /// An assistant element with the small avatar at the foot of a group.
    private func assistantLine<Content: View>(
        layout: ConversationThread.Layout, showsAvatar: Bool = true, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .bottom, spacing: DSSpace.s) {
            ChatAvatarSlot(isVisible: showsAvatar && layout.endsGroup, assistant: assistant)
                .accessibilityHidden(true)
            content()
        }
    }

    private var typingRow: some View {
        HStack(alignment: .bottom, spacing: DSSpace.s) {
            ChatAvatarSlot(isVisible: true, assistant: assistant)
                .accessibilityHidden(true)
            TypingIndicator(name: assistant.displayName)
            Spacer(minLength: 0)
        }
    }

    private func spoken(author: String, _ sentence: String, online: Bool = false) -> String {
        let text = String(format: L10n.string("chat.a11y.message"), author, sentence)
        return online ? String(format: L10n.string("chat.a11y.onlineSuffix"), text) : text
    }

    /// VoiceOver hears a new sentence of the assistant without searching for it (only the ones that just appeared).
    private func announce(_ sentence: String, id: UUID) {
        guard assistant.thread.messages.last?.id == id else { return }
        AccessibilityNotification.Announcement(sentence).post()
    }

    // MARK: Approve all

    private var approveAllBar: some View {
        SoftButton(
            title: "chat.approveAll \(assistant.pendingApprovalCount)", systemImage: "checkmark.circle", kind: .primary
        ) {
            assistant.approveAll()
        }
        .padding(.horizontal, DSSpace.l)
        .padding(.top, DSSpace.s)
    }

    // MARK: Suggestions and sending

    /// Under the conversation only: the empty screen shows them in its own list. Hidden while closed answers wait.
    private var showsSuggestions: Bool {
        !messages.isEmpty && assistant.thread.quickReplies.isEmpty && !assistant.isTyping
    }

    private var suggestions: [ChatSuggestion] {
        let language = AppLanguage.current
        let ideas = assistant.chips(unclassifiedTasks: unclassifiedTasks, inboxNotes: inboxNotes).map {
            ChatSuggestion(id: "idea.\($0.id)", label: $0.text[language], sentence: $0.text[language])
        }
        let quick = assistant.quickChips.map {
            ChatSuggestion(id: "quick.\($0.id)", label: L10n.string("quick.\($0.id)"), sentence: $0.text[language])
        }
        return quick + ideas
    }

    private func sendTyped() {
        let typed = text
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        text = ""
        send(typed)
    }

    private func send(_ sentence: String) {
        assistant.submit(sentence)
    }
}
