import SwiftUI
import AdaptationCore
import IntentCore
import OnboardingCore
import ProfileCore

/// The assistant screen: starter chips, what was said, cards to approve or cancel.
struct AssistantView: View {
    let assistant: AssistantSession
    let profileSession: ProfileSession
    let unclassifiedTasks: Int
    let inboxNotes: Int

    @State private var text = ""
    @State private var showsEditor = false
    @State private var editing: CardEdit?
    @State private var confirmClear = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct CardEdit: Identifiable {
        let proposal: Proposal
        let card: ActionCard
        var id: UUID { card.id }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            header
                            if assistant.items.isEmpty { chips; quickPills }
                            previousEntries
                            ForEach(assistant.items) { item in
                                row(for: item, isLast: item.id == assistant.items.last?.id)
                                    .id(item.id)
                            }
                        }
                        .padding()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: assistant.changeCount) {
                        guard let last = assistant.items.last?.id else { return }
                        if reduceMotion {
                            reader.scrollTo(last, anchor: .bottom)
                        } else {
                            withAnimation { reader.scrollTo(last, anchor: .bottom) }
                        }
                    }
                }
                inputRow
            }
            .navigationTitle(Text(assistant.displayName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) { menu }
            }
            .sheet(item: $editing) { edit in
                CardEditSheet(proposal: edit.proposal, card: edit.card) { assistant.touch() }
            }
            .sheet(isPresented: $showsEditor) {
                AssistantEditorView(assistant: assistant, profileSession: profileSession)
            }
            .confirmationDialog(Text("assistant.history.clear.title"), isPresented: $confirmClear, titleVisibility: .visible) {
                Button("assistant.history.clear", role: .destructive) { assistant.clearHistory() }
                Button("task.form.cancel", role: .cancel) {}
            }
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 12) {
            AssistantAvatar(look: assistant.look, name: assistant.name, size: 48)
            Text("assistant.greeting \(assistant.displayName)")
                .font(.title3.weight(.medium))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var chips: some View {
        let list = assistant.chips(unclassifiedTasks: unclassifiedTasks, inboxNotes: inboxNotes)
        let language = AppLanguage.current
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(list, id: \.id) { chip in
                let label = chip.text[language]
                Button { assistant.submit(label) } label: {
                    Text(label)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// "Tired", "Short on time", "Something came up": the sentence they send is the one of the intent bank.
    private var quickPills: some View {
        let language = AppLanguage.current
        return VStack(alignment: .leading, spacing: 8) {
            Text("assistant.quick.title")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(assistant.quickChips, id: \.id) { chip in
                Button { assistant.submit(chip.text[language]) } label: {
                    Text(L10n.string("quick.\(chip.id)"))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(.quaternary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var previousEntries: some View {
        if !assistant.previous.isEmpty && assistant.items.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("assistant.history.title")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(assistant.previous.suffix(6)) { entry in
                    Text(entry.kind == .request ? entry.text : L10n.string(entry.text, entry.argument))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func row(for item: AssistantItem, isLast: Bool) -> some View {
        switch item.content {
        case .request(let request):
            Text(request)
                .padding(10)
                .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .line(let key, let argument):
            Text(L10n.string(key, argument))
        case .honesty:
            Text(assistant.honestyText)
        case .clarification(let clarification):
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.string(clarification.questionKey, assistant.displayName))
                if isLast { optionButtons(clarification.options) }
            }
        case .notUnderstood(let value):
            VStack(alignment: .leading, spacing: 8) {
                Text("assistant.notUnderstood")
                if isLast { optionButtons(value.options) }
            }
        case .proposal(let proposal):
            ProposalView(
                assistant: assistant, proposal: proposal,
                onEdit: { editing = CardEdit(proposal: proposal, card: $0) })
        case .adaptationLine(let id):
            Text(assistant.adaptationText(id))
        case .quickQuestion(let flow):
            VStack(alignment: .leading, spacing: 8) {
                if let id = flow.questionMessageID { Text(assistant.adaptationText(id)) }
                if isLast { quickQuestionButtons(flow) }
            }
        case .reorganization(let item):
            ReorganizationCardView(
                assistant: assistant, item: item,
                onEdit: { editing = CardEdit(proposal: item.proposal, card: $0) })
        }
    }

    /// The closed answers of a quick action: never free text.
    @ViewBuilder
    private func quickQuestionButtons(_ flow: QuickActionFlow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch flow.step {
            case .askTimeLeft:
                ForEach(QuickActionFlow.timeLeftChoices, id: \.self) { choice in
                    answerButton(QuickActionFlow.durationLabelKey(choice)) { assistant.chooseTimeLeft(choice) }
                }
            case .askDuration:
                ForEach(QuickActionFlow.unexpectedDurations, id: \.self) { minutes in
                    answerButton(QuickActionFlow.durationLabelKey(minutes)) { assistant.chooseDuration(minutes) }
                }
            case .askStart:
                ForEach(UnexpectedStart.allCases, id: \.self) { start in
                    answerButton(QuickActionFlow.startLabelKey(start)) { assistant.chooseStart(start) }
                }
            case .ready:
                EmptyView()
            }
        }
    }

    private func answerButton(_ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.string(key)).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
    }

    private func optionButtons(_ options: [ClarificationOption]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(options, id: \.labelKey) { option in
                Button { assistant.choose(option) } label: {
                    Text(L10n.string(option.labelKey))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var inputRow: some View {
        HStack(spacing: 8) {
            TextField("commandbar.placeholder \(assistant.displayName)", text: $text)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(.quaternary, in: Capsule())
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(Text("commandbar.send"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var menu: some View {
        Menu {
            Button { showsEditor = true } label: {
                Label("assistant.customize", systemImage: "paintpalette")
            }
            Button { assistant.showHonesty() } label: {
                Label("assistant.how", systemImage: "questionmark.circle")
            }
            Button { assistant.undoLast() } label: {
                Label("assistant.undo", systemImage: "arrow.uturn.backward")
            }
            Button(role: .destructive) { confirmClear = true } label: {
                Label("assistant.history.clear", systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(Text("assistant.menu"))
    }

    private func send() {
        let typed = text
        guard !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        text = ""
        assistant.submit(typed)
    }
}

// MARK: Cards

/// The cards of one proposal, with "Approve (n)" and "Cancel".
private struct ProposalView: View {
    let assistant: AssistantSession
    let proposal: Proposal
    let onEdit: (ActionCard) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.string(proposal.introKey, assistant.displayName))
            ForEach(proposal.cards) { card in
                cardRow(card)
            }
            ProposalFooter(assistant: assistant, proposal: proposal)
        }
    }

    private func cardRow(_ card: ActionCard) -> some View {
        let included = proposal.isIncluded(card.id)
        let pending = proposal.state == .pending
        return HStack(spacing: 8) {
            if pending {
                Button { proposal.setIncluded(card.id, !included) } label: {
                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(included ? "assistant.card.exclude" : "assistant.card.include")))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.string(card.titleKey, card.titleArgument))
                    .font(.body)
                if let detail = detail(card) {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                if !card.isComplete && pending {
                    Text("assistant.card.incomplete").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if pending {
                Button { onEdit(card) } label: {
                    Image(systemName: "pencil")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(Text("assistant.card.edit"))
            }
        }
        .padding(.horizontal, 10)
        .background(.quaternary.opacity(included ? 1 : 0.4), in: RoundedRectangle(cornerRadius: 14))
        .opacity(proposal.state == .cancelled ? 0.5 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("assistant.card.edit")) { if pending { onEdit(card) } }
        .accessibilityAction(named: Text(LocalizedStringKey(included ? "assistant.card.exclude" : "assistant.card.include"))) {
            proposal.setIncluded(card.id, !included)
        }
    }

    private func detail(_ card: ActionCard) -> String? {
        var parts: [String] = []
        if let quantity = card.quantity, !quantity.isEmpty { parts.append(quantity) }
        if let minutes = card.minutes {
            parts.append(String(format: L10n.string("task.row.minutes %lld"), minutes))
        }
        if let key = card.dayKey { parts.append(L10n.string(key)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

}

/// "Approve (n)" and "Cancel" while pending, then what happened, with "Undo" for the last approved action.
/// Shared by every proposal of the assistant (cards of requests and reorganisations).
struct ProposalFooter: View {
    let assistant: AssistantSession
    let proposal: Proposal

    var body: some View {
        switch proposal.state {
        case .pending:
            HStack(spacing: 12) {
                Button { assistant.approve(proposal) } label: {
                    Text("assistant.approve \(proposal.approveCount)")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(proposal.approveCount == 0)
                Button { assistant.cancel(proposal) } label: {
                    Text("assistant.cancel")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        case .approved:
            HStack {
                Label(
                    LocalizedStringKey((proposal.result?.failed ?? 0) > 0 ? "assistant.state.partial" : "assistant.state.approved"),
                    systemImage: "checkmark")
                    .font(.callout)
                Spacer()
                if assistant.canUndo(proposal) {
                    Button("assistant.undo") { assistant.undoLast() }
                        .frame(minHeight: 44)
                }
            }
        case .cancelled:
            Label("assistant.state.cancelled", systemImage: "xmark").font(.callout).foregroundStyle(.secondary)
        case .undone:
            Label("assistant.state.undone", systemImage: "arrow.uturn.backward").font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// Changing a card before approving it: title, quantity, duration, day.
struct CardEditSheet: View {
    let proposal: Proposal
    let card: ActionCard
    let onChanged: () -> Void

    @State private var title: String
    @State private var quantity: String
    @State private var minutes: Int
    @State private var day: DayReference?
    @Environment(\.dismiss) private var dismiss

    init(proposal: Proposal, card: ActionCard, onChanged: @escaping () -> Void) {
        self.proposal = proposal
        self.card = card
        self.onChanged = onChanged
        _title = State(initialValue: card.title)
        _quantity = State(initialValue: card.quantity ?? "")
        _minutes = State(initialValue: card.minutes ?? 15)
        _day = State(initialValue: card.day)
    }

    private var dayChoices: [DayReference?] {
        var choices: [DayReference?] = [nil, .today, .tomorrow, .dayAfterTomorrow]
        if let day, !choices.contains(where: { $0 == day }) { choices.append(day) }
        return choices
    }

    var body: some View {
        NavigationStack {
            Form {
                if card.canEditTitle {
                    Section { TextField("assistant.edit.title", text: $title) }
                }
                if card.canEditQuantity {
                    Section { TextField("assistant.edit.quantity", text: $quantity) }
                }
                if card.canEditMinutes {
                    Section {
                        Stepper(value: $minutes, in: 1...600, step: 5) {
                            Text("task.row.minutes \(minutes)")
                        }
                    }
                }
                if card.canEditDay {
                    Section {
                        Picker("assistant.edit.day", selection: $day) {
                            ForEach(dayChoices, id: \.self) { choice in
                                Text(label(choice)).tag(choice)
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text("assistant.card.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("task.form.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("capture.done", action: save)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func label(_ choice: DayReference?) -> String {
        switch choice {
        case .none: return L10n.string("assistant.edit.day.none")
        case .today: return L10n.string("assistant.day.today")
        case .tomorrow: return L10n.string("assistant.day.tomorrow")
        case .dayAfterTomorrow: return L10n.string("assistant.day.dayAfterTomorrow")
        case .weekday(let n): return L10n.string("assistant.day.weekday.\(n)")
        }
    }

    private func save() {
        let newTitle = title
        let newQuantity = quantity.trimmingCharacters(in: .whitespacesAndNewlines)
        proposal.edit(card.id) { value in
            if value.canEditTitle { value.title = newTitle }
            if value.canEditQuantity { value.quantity = newQuantity.isEmpty ? nil : newQuantity }
            if value.canEditMinutes { value.minutes = minutes }
            if value.canEditDay { value.day = day }
        }
        onChanged()
        dismiss()
    }
}
