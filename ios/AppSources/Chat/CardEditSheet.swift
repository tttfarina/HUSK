import SwiftUI
import IntentCore

/// A card of a proposal being edited (the sheet that changes it).
struct CardEditTarget: Identifiable {
    let proposal: Proposal
    let card: ActionCard
    var id: UUID { card.id }
}

extension ActionCard {
    /// False for the steps added to a task: the edit sheet has nothing to change there.
    var isEditable: Bool { canEditTitle || canEditQuantity || canEditMinutes || canEditDay }
}

/// Changing a card before approving it: title, quantity, duration, day. Nothing is written until "Approve".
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
                        .listRowBackground(DSColor.surface)
                }
                if card.canEditQuantity {
                    Section { TextField("assistant.edit.quantity", text: $quantity) }
                        .listRowBackground(DSColor.surface)
                }
                if card.canEditMinutes {
                    Section {
                        Stepper(value: $minutes, in: 1...600, step: 5) {
                            Text("task.row.minutes \(minutes)")
                        }
                    }
                    .listRowBackground(DSColor.surface)
                }
                if card.canEditDay {
                    Section {
                        if let exact = card.exactDay {
                            // The day chosen by the plan: shown as it is until another day is picked below.
                            Text(exact, format: .dateTime.weekday(.wide).day().month(.wide))
                                .font(DSFont.callout)
                                .foregroundStyle(DSColor.textSecondary)
                        }
                        dayChips
                            .listRowInsets(EdgeInsets(top: DSSpace.s, leading: DSSpace.m, bottom: DSSpace.s, trailing: DSSpace.m))
                    } header: {
                        Text("assistant.edit.day")
                    }
                    .listRowBackground(DSColor.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .dsScreenBackground()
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
        .presentationDetents([.medium, .large])
    }

    /// The days as pills that wrap on several lines when the text is large.
    private var dayChips: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DSSpace.s) { chipButtons }
            VStack(alignment: .leading, spacing: DSSpace.s) { chipButtons }
        }
    }

    private var chipButtons: some View {
        ForEach(dayChoices, id: \.self) { choice in
            Button { day = choice } label: {
                Chip(verbatim: label(choice), isSelected: choice == day)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(choice == day ? .isSelected : [])
        }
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
            // A day picked here replaces the exact day of a plan; no pick keeps it.
            if value.canEditDay, day != nil || value.exactDay == nil { value.day = day }
        }
        onChanged()
        dismiss()
    }
}
