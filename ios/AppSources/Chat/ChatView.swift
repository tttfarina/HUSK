import SwiftUI
import ConversationCore
import IntentCore

/// The conversation with the assistant. Empty: a greeting with the field under it, in the middle of the screen. As soon
/// as something is said, the field goes to the foot and the conversation takes the screen. While the microphone is
/// open, `VoiceListeningView` covers everything. Nothing is written in the app before "Approve".
@MainActor
struct ChatView: View {
    let assistant: AssistantSession
    let personName: String
    let start: AssistantStart

    @State private var text = ""
    @State private var editing: CardEditTarget?
    @State private var showsConsent = false
    @State private var hasStarted = false
    @State private var speaker = SpokenReplyService()
    @State private var dictation = DictationController.make(maxLength: MultiIntentSplitter.maxInputLength)
    @FocusState private var focused: Bool
    @SwiftUI.AppStorage("assistant.returnSends") private var returnSends = false
    @SwiftUI.AppStorage("assistant.instantReplies") private var instantReplies = false
    @SwiftUI.AppStorage(SpokenReplyService.speakRepliesKey) private var speakReplies = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static let bottomID = "chat.bottom"
    /// The keyboard and the microphone wait for the end of the opening of the screen.
    private static let openingDelay: Duration = .milliseconds(400)

    private var messages: [ConversationMessage] { assistant.thread.messages }
    private var isHome: Bool { messages.isEmpty && !assistant.isTyping }
    private var isListening: Bool { dictation.state.isListening }

    var body: some View {
        screen
            .dictationPresentation(dictation)
            .sheet(item: $editing) { target in
                CardEditSheet(proposal: target.proposal, card: target.card) { assistant.touch() }
            }
            .sheet(isPresented: $showsConsent, onDismiss: begin) {
                if let online = assistant.online { OnlineConsentView(online: online) }
            }
            .onAppear(perform: appear)
            .onDisappear {
                speaker.stop()
                dictation.screenLeft()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { dictation.sceneChanged(isBackground: phase == .background) }
            }
            .onChange(of: isListening) { if isListening { speaker.stop() } }
            .onChange(of: reduceMotion) { syncAnimation() }
            .onChange(of: instantReplies) { syncAnimation() }
            // Read aloud only a new answer (never the history shown when the screen opens), and only if the setting is on.
            .onChange(of: messages.last?.id) { speakLastAnswer() }
            .onChange(of: speakReplies) { if !speakReplies { speaker.stop() } }
    }

    /// What is drawn, with its transitions (the events are in `body`).
    private var screen: some View {
        layout
            .background { if isHome { AssistantHomeBackdrop().transition(.opacity) } }
            .dsScreenBackground()
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: isHome)
            .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: focused)
            .accessibilityHidden(isListening)
            .overlay {
                if isListening {
                    VoiceListeningView(controller: dictation, look: assistant.look, transcript: text)
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isListening)
            .toolbar(isListening ? .hidden : .visible, for: .navigationBar)
            .sensoryFeedback(.impact(weight: .light), trigger: assistant.sentCount)
            .sensoryFeedback(.selection, trigger: isListening)
    }

    /// The field keeps the same place in this stack in both states, so it glides from the middle to the foot and the
    /// keyboard stays open.
    private var layout: some View {
        VStack(spacing: 0) {
            if isHome {
                Spacer(minLength: 0)
                AssistantHomeGreeting(assistant: assistant, personName: personName, isCompact: focused)
                    .padding(.bottom, DSSpace.xl)
                    .transition(.opacity)
            } else {
                conversation
                    .transition(.opacity)
            }
            notices
            ChatComposer(
                text: $text, assistantName: assistant.displayName, returnSends: returnSends,
                dictation: dictation, focused: $focused, onSend: sendTyped)
                .padding(.horizontal, DSSpace.l)
                .padding(.vertical, DSSpace.s)
            if isHome {
                if !focused && text.isEmpty {
                    AssistantQuickRow(assistant: assistant, onSend: send)
                        .padding(.top, DSSpace.s)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                // Twice below, once above: the field sits a little over the middle, where the eye is.
                if !focused { Spacer(minLength: 0) }
            }
        }
    }

    /// What sometimes shows above the field: several cards to approve, the online assistant unavailable, the voice of
    /// the answers, a dictation that did not work. Usually nothing.
    @ViewBuilder
    private var notices: some View {
        if assistant.pendingProposalCount >= 2 { approveAllBar }
        if let online = assistant.online { OnlineStatusLine(online: online) }
        if speakReplies && (speaker.isSpeaking || speaker.isMuted) { voiceControl }
        DictationStatusView(controller: dictation)
            .padding(.horizontal, DSSpace.l)
    }

    // MARK: Opening

    private func appear() {
        syncAnimation()
        dictation.onText = { text = $0 }
        dictation.onSend = { sendTyped() }
        // Asked once, before the first sentence could be sent: never in the middle of a conversation.
        if !hasStarted, assistant.online?.shouldAskConsent == true {
            showsConsent = true
        } else {
            begin()
        }
    }

    /// Opens the keyboard or the microphone when the screen was opened for that. Once.
    private func begin() {
        guard !hasStarted else { return }
        hasStarted = true
        guard start != .home else { return }
        Task { @MainActor in
            try? await Task.sleep(for: Self.openingDelay)
            switch start {
            case .home: break
            case .typing: focused = true
            case .voice: if !dictation.state.isBusy { dictation.tapMicrophone(currentText: text) }
            }
        }
    }

    private func syncAnimation() {
        assistant.animatesReplies = !reduceMotion && !instantReplies
    }

    // MARK: Conversation

    private var conversation: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DSSpace.s) {
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        row(message, endsGroup: assistant.thread.layout(at: index).endsGroup)
                            .id(message.id)
                    }
                    if assistant.isTyping { TypingIndicator(name: assistant.displayName) }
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

    private func scrollToBottom(_ reader: ScrollViewProxy) {
        if reduceMotion {
            reader.scrollTo(Self.bottomID, anchor: .bottom)
        } else {
            withAnimation(.easeOut(duration: 0.25)) { reader.scrollTo(Self.bottomID, anchor: .bottom) }
        }
    }

    private func row(_ message: ConversationMessage, endsGroup: Bool) -> some View {
        content(of: message)
            .padding(.bottom, endsGroup ? DSSpace.m : 0)
    }

    @ViewBuilder
    private func content(of message: ConversationMessage) -> some View {
        switch message.content {
        case .user(let value):
            ChatBubble(
                role: .user, text: value, accessibilityText: spoken(author: L10n.string("chat.author.you"), value))
        case .assistantText(let value):
            let isOnline = assistant.onlineIDs.contains(message.id)
            ChatBubble(
                role: .assistant, text: value,
                accessibilityText: spoken(author: assistant.displayName, value, online: isOnline),
                animated: assistant.animatedIDs.contains(message.id), isOnline: isOnline)
                .onAppear { announce(value, id: message.id) }
        case .system(let value):
            Text(value)
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DSSpace.xs)
        case .proposal(let proposal):
            ProposalCardInline(assistant: assistant, proposal: proposal) { editing = $0 }
        case .quickReplies(let replies):
            QuickReplyList(replies: replies, label: { assistant.label(of: $0) }, onChoose: { assistant.choose($0) })
        }
    }

    private func spoken(author: String, _ sentence: String, online: Bool = false) -> String {
        let text = String(format: L10n.string("chat.a11y.message"), author, sentence)
        return online ? String(format: L10n.string("chat.a11y.onlineSuffix"), text) : text
    }

    /// VoiceOver hears a new sentence of the assistant without searching for it (only the ones that just appeared).
    private func announce(_ sentence: String, id: UUID) {
        guard messages.last?.id == id else { return }
        AccessibilityNotification.Announcement(sentence).post()
    }

    // MARK: Notices

    private var approveAllBar: some View {
        SoftButton(
            title: "chat.approveAll \(assistant.pendingApprovalCount)", systemImage: "checkmark.circle", kind: .primary
        ) {
            assistant.approveAll()
        }
        .padding(.horizontal, DSSpace.l)
        .padding(.top, DSSpace.s)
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

    // MARK: Sending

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
