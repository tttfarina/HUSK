import SwiftUI
import ConversationCore
import IntentCore
import ProfileCore
import PlannerCore

/// The page of the spirit. It tells the day in one sentence; a request rewrites the sentence, and the person says yes
/// or no. The spirit is the microphone. Older requests are behind one small drawing, on the left.
struct AssistantPage: View {
    let assistant: AssistantSession
    let profileSession: ProfileSession
    let agenda: AgendaModel
    @Binding var start: AssistantStart
    /// Opens the calendar on a task.
    let onShowTask: (UUID) -> Void

    @State private var text = ""
    @State private var editing: CardEditTarget?
    @State private var motion = SpiritMotion()
    /// This message and those before are history: they are only in the drawer.
    @State private var seenID: UUID?
    @State private var hasOpened = false
    /// The proposal that was just accepted.
    @State private var noted: Proposal?
    @State private var showsDrawer = false
    @State private var showsCapabilities = false
    @State private var showsConsent = false
    @State private var askedConsent = false
    @State private var stroke = 0.0
    @State private var strokeAt: CGFloat?
    @State private var speaker = SpokenReplyService()
    @State private var dictation = DictationController.make(maxLength: MultiIntentSplitter.maxInputLength)
    @FocusState private var isWriting: Bool
    @SwiftUI.AppStorage(SpokenReplyService.speakRepliesKey) private var speakReplies = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    // MARK: What is shown

    private var messages: [ConversationMessage] { assistant.thread.messages }

    /// The last exchange, from the last thing the person said.
    private var current: [ConversationMessage] {
        let from = messages.lastIndex { if case .user = $0.content { return true } else { return false } } ?? 0
        let seen = seenID.flatMap { id in messages.lastIndex { $0.id == id } }.map { $0 + 1 } ?? 0
        return Array(messages.dropFirst(max(from, seen)))
    }

    private var asked: String? {
        for case .user(let text) in current.map(\.content) { return text }
        return nil
    }

    private var answers: [String] {
        current.compactMap {
            switch $0.content {
            case .assistantText(let text), .system(let text): return text
            default: return nil
            }
        }
    }

    private var proposal: Proposal? { current.compactMap(\.proposal).last { $0.state == .pending } }
    private var replies: [QuickReply] { current.last?.quickReplies ?? [] }
    private var isListening: Bool { dictation.state.isListening }
    private var isThinking: Bool { assistant.isTyping || (asked != nil && current.count == 1) }
    private var isAnswering: Bool { asked != nil || !answers.isEmpty || proposal != nil }

    private var mood: SpiritMood {
        if isListening { return .listening }
        if isThinking { return .thinking }
        if proposal != nil { return .proud }
        if isWriting { return text.isEmpty ? .listening : .reading }
        return .calm
    }

    var body: some View {
        page
            .background(DSColor.background.ignoresSafeArea())
            .overlay { if showsDrawer { drawer } }
            .animation(reduceMotion ? nil : DSMotion.settle, value: showsDrawer)
            .dictationPresentation(dictation)
            .sheet(item: $editing) { target in
                CardEditSheet(proposal: target.proposal, card: target.card) { assistant.touch() }
            }
            .sheet(isPresented: $showsCapabilities) {
                CapabilitiesView(onTry: { send($0) }, onHow: { assistant.showHonesty() })
            }
            .sheet(isPresented: $showsConsent, onDismiss: begin) {
                if let online = assistant.online { OnlineConsentView(online: online) }
            }
            .onAppear(perform: appear)
            .onDisappear {
                speaker.stop()
                dictation.screenLeft()
            }
            .onChange(of: start) { if !showsConsent { begin() } }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { dictation.sceneChanged(isBackground: phase == .background) }
            }
            .onChange(of: isListening) { if isListening { speaker.stop() } }
            .onChange(of: messages.last?.id) { react() }
            .sensoryFeedback(.impact(weight: .light), trigger: assistant.sentCount)
            .sensoryFeedback(.selection, trigger: isListening)
            .sensoryFeedback(.success, trigger: noted?.id) { _, new in new != nil }
    }

    private var page: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.m) {
                    status
                    sentence
                    if !isListening, !replies.isEmpty {
                        QuickReplyList(
                            replies: replies, label: { assistant.label(of: $0) }, onChoose: { assistant.choose($0) })
                            .padding(.top, DSSpace.s)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.leading, DSSpace.page + 20)
                .padding(.trailing, DSSpace.page)
                .padding(.top, DSSpace.xl)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .frame(maxHeight: .infinity)
            spirit
            foot
                .padding(.horizontal, DSSpace.page)
                .padding(.bottom, DSSpace.m)
        }
        .overlay(alignment: .topLeading) {
            Button { showsDrawer = true } label: {
                Drawing("past", .line, size: 18)
                    .foregroundStyle(DSColor.textSecondary)
                    .frame(width: 40, height: DSMetrics.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 13)
            .accessibilityLabel(Text("requests.title"))
        }
    }

    // MARK: Sentence

    private var status: some View {
        HStack(spacing: DSSpace.s) {
            Group {
                if isListening { Text("voice.listening.short") }
                else if isThinking { Text("assistant.page.thinking") }
                else if proposal != nil { Text(hint) }
                else if noted != nil { Text("assistant.page.noted") }
                else if !isAnswering {
                    if profileSession.profile.displayName.isEmpty { Text("assistant.page.hello") }
                    else { Text("assistant.page.hello \(profileSession.profile.displayName)") }
                }
                else if isOnline { Label("chat.online.badge", systemImage: "cloud") }
                else { Text(verbatim: assistant.displayName) }
            }
            .foregroundStyle(DSColor.textSecondary)
            if let noted, !isAnswering, assistant.canUndo(noted) {
                Button {
                    assistant.undoLast()
                    self.noted = nil
                    motion.flash(.tender, 1.3)
                } label: {
                    Text("undo.action").underline().foregroundStyle(DSColor.textPrimary)
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .font(DSFont.subheadline)
        .frame(minHeight: DSMetrics.minTap, alignment: .leading)
    }

    private var hint: LocalizedStringKey {
        (proposal?.cards.count ?? 0) > 1 ? "assistant.page.hint.many" : "assistant.page.hint.one"
    }

    private var isOnline: Bool { current.contains { assistant.onlineIDs.contains($0.id) } }

    @ViewBuilder
    private var sentence: some View {
        if isListening {
            Text(verbatim: text.isEmpty ? " " : text).font(DSFont.voice).foregroundStyle(DSColor.textPrimary)
        } else if isThinking {
            Text(verbatim: asked ?? "").font(DSFont.voice).foregroundStyle(DSColor.textSecondary)
        } else if let proposal {
            if let answer = answers.last {
                Text(verbatim: answer).font(DSFont.callout).foregroundStyle(DSColor.textSecondary)
            }
            StoryView(
                pieces: DayStory.pieces(proposal: proposal), isCompact: proposal.cards.count > 6,
                onTouch: { touch($0, in: proposal) }, onHold: { edit($0, in: proposal) })
            ForEach(Array(DayStory.details(of: proposal).enumerated()), id: \.offset) { _, detail in
                Text(verbatim: detail).font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
            }
        } else if isAnswering {
            let long = answers.joined(separator: "\n\n")
            Text(verbatim: long)
                .font(long.count > 220 ? .system(.title3, weight: .light) : DSFont.voice)
                .foregroundStyle(DSColor.textPrimary)
                .textSelection(.enabled)
        } else {
            TimelineView(.everyMinute) { timeline in
                let tasks = agenda.tasks(on: timeline.date)
                StoryView(
                    pieces: DayStory.pieces(
                        tasks: tasks, now: PlannerLogic.minuteOfDay(timeline.date, calendar: .current), marked: markedIDs),
                    isCompact: tasks.filter { !$0.isDone }.count > 6, onTouch: onShowTask)
            }
        }
    }

    /// The tasks the last accepted proposal touched, for the coloured line under their name.
    private var markedIDs: Set<UUID> {
        guard let noted else { return [] }
        let names = Set(noted.cards.filter { noted.isIncluded($0.id) }.map { $0.title.localizedLowercase })
        return Set(agenda.tasks(on: Date()).filter { names.contains($0.title.localizedLowercase) }.map(\.id))
    }

    private func touch(_ id: UUID, in proposal: Proposal) {
        if proposal.cards.count > 1 {
            proposal.setIncluded(id, !proposal.isIncluded(id))
        } else {
            edit(id, in: proposal)
        }
    }

    private func edit(_ id: UUID, in proposal: Proposal) {
        guard let card = proposal.cards.first(where: { $0.id == id }), card.isEditable else { return }
        editing = CardEditTarget(proposal: proposal, card: card)
    }

    // MARK: Spirit

    private var spirit: some View {
        GeometryReader { space in
            SpiritView(look: SpiritPalette.shared.look, mood: mood, motion: motion)
                .contentShape(Rectangle())
                .onTapGesture(perform: talk)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            motion.look(at: CGPoint(
                                x: (value.location.x - space.size.width / 2) / 140,
                                y: (value.location.y - space.size.height * 0.6) / 180))
                            stroke += abs(value.location.x - (strokeAt ?? value.location.x))
                            strokeAt = value.location.x
                            if stroke > 190 {
                                stroke = 0
                                motion.flash(.cuddle, 1.6)
                            }
                        }
                        .onEnded { _ in strokeAt = nil; stroke = 0 })
        }
        .frame(height: isWriting ? 130 : 250)
        .animation(reduceMotion ? nil : DSMotion.settle, value: isWriting)
        .accessibilityElement()
        .accessibilityLabel(Text(isListening ? "voice.stop" : "voice.talk \(assistant.displayName)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, talk)
    }

    private func talk() {
        motion.wake()
        guard isListening || !dictation.state.isBusy else { return }
        isWriting = false
        dictation.tapMicrophone(currentText: text)
    }

    // MARK: Foot

    @ViewBuilder
    private var foot: some View {
        VStack(spacing: DSSpace.s) {
            if let online = assistant.online { OnlineStatusLine(online: online) }
            DictationStatusView(controller: dictation)
            if speakReplies, speaker.isSpeaking || speaker.isMuted { voiceControl }
            if isListening {
                choices(no: "voice.cancel", yes: "voice.stop", onNo: { dictation.cancelDictation() }, onYes: talk)
            } else if let proposal, !isThinking {
                choices(
                    no: "assistant.page.no", yes: "assistant.page.yes", canSayYes: proposal.approveCount > 0,
                    onNo: { refuse(proposal) }, onYes: { accept(proposal) })
            } else {
                if isAnswering, !isThinking, replies.isEmpty {
                    Button(action: close) {
                        Text("assistant.page.ok").font(DSFont.callout).foregroundStyle(DSColor.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                field
            }
        }
    }

    private func choices(
        no: LocalizedStringKey, yes: LocalizedStringKey, canSayYes: Bool = true, onNo: @escaping () -> Void,
        onYes: @escaping () -> Void
    ) -> some View {
        HStack(spacing: DSSpace.xl) {
            Button(action: onNo) {
                Text(no).foregroundStyle(DSColor.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
            }
            Button(action: onYes) {
                Text(yes).fontWeight(.medium).foregroundStyle(DSColor.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(DSColor.accent))
            }
            .disabled(!canSayYes)
            .opacity(canSayYes ? 1 : 0.35)
        }
        .font(DSFont.callout)
        .buttonStyle(.plain)
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 0) {
            TextField(text: $text, axis: .vertical) { Text("assistant.page.talkTo \(assistant.displayName)") }
                .lineLimit(1...5)
                .font(DSFont.body)
                .focused($isWriting)
                .submitLabel(.send)
                .padding(.vertical, DSSpace.m)
                .onChange(of: text) { _, new in changed(new) }
            if !text.isEmpty {
                Button(action: sendTyped) {
                    Drawing("up", .line, size: 22)
                        .frame(width: DSMetrics.minTap, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("commandbar.send"))
            }
        }
        .foregroundStyle(DSColor.textPrimary)
        .overlay(alignment: .bottom) {
            Rectangle().fill(isWriting ? DSColor.flame : DSColor.textPrimary).frame(height: 1.5)
        }
    }

    private var voiceControl: some View {
        Button { speaker.setMuted(!speaker.isMuted) } label: {
            Chip(
                speaker.isMuted ? "voice.reply.unmute" : "voice.reply.mute",
                systemImage: speaker.isMuted ? "speaker.wave.2" : "speaker.slash")
        }
        .buttonStyle(.plain)
    }

    private func changed(_ new: String) {
        if new.count > MultiIntentSplitter.maxInputLength {
            text = String(new.prefix(MultiIntentSplitter.maxInputLength))
        } else if new.hasSuffix("\n"), !isListening {
            // One request at a time: the return key sends.
            text = String(new.dropLast())
            sendTyped()
        }
    }

    // MARK: Actions

    private func sendTyped() {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        text = ""
        isWriting = false
        send(typed)
    }

    private func send(_ request: String) {
        noted = nil
        assistant.submit(request)
    }

    private func accept(_ proposal: Proposal) {
        assistant.approve(proposal)
        motion.flash(.joy, 1.6)
        if (proposal.result?.failed ?? 0) > 0 {
            agenda.undo.show(L10n.string("assistant.state.partial"))
        }
        noted = proposal
        seenID = messages.last?.id
    }

    private func refuse(_ proposal: Proposal) {
        assistant.cancel(proposal)
        motion.flash(.tender, 1.3)
        seenID = messages.last?.id
    }

    private func close() {
        seenID = messages.last?.id
        noted = nil
    }

    private func react() {
        guard let last = messages.last else { return }
        switch last.content {
        case .proposal: motion.flash(.surprise, 0.45)
        case .assistantText(let value):
            speaker.speakIfAllowed(value, enabled: speakReplies)
            AccessibilityNotification.Announcement(value).post()
        default: break
        }
    }

    // MARK: Opening

    private func appear() {
        // The sentence is short: it is shown at once, the spirit does the moving.
        assistant.animatesReplies = false
        if !hasOpened {
            hasOpened = true
            if assistant.pendingProposalCount == 0 { seenID = messages.last?.id }
        }
        dictation.onText = { text = $0 }
        dictation.onSend = { sendTyped() }
        if !askedConsent, assistant.online?.shouldAskConsent == true {
            askedConsent = true
            showsConsent = true
        } else {
            begin()
        }
    }

    private func begin() {
        let wanted = start
        guard wanted != .home else { return }
        start = .home
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            switch wanted {
            case .home: break
            case .typing: isWriting = true
            case .voice: talk()
            }
        }
    }

    // MARK: Drawer

    private var drawer: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.25).ignoresSafeArea()
                .onTapGesture { showsDrawer = false }
                .transition(.opacity)
                .accessibilityHidden(true)
            RequestDrawer(
                assistant: assistant,
                onAgain: { request in
                    showsDrawer = false
                    send(request)
                },
                onCapabilities: {
                    showsDrawer = false
                    showsCapabilities = true
                },
                onClose: { showsDrawer = false })
                .padding(.trailing, 48)
                .transition(reduceMotion ? .opacity : .move(edge: .leading))
        }
    }
}
