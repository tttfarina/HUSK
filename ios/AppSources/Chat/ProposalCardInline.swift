import SwiftUI
import IntentCore

/// A card of a proposal being edited (the sheet that changes it).
struct CardEditTarget: Identifiable {
    let proposal: Proposal
    let card: ActionCard
    var id: UUID { card.id }
}

extension ActionCard.Kind {
    /// A symbol of its own shape for each kind of card: the colour never carries the meaning alone.
    var symbol: String {
        switch self {
        case .createTask: return "checklist"
        case .addShoppingItem: return "cart"
        case .createNote: return "note.text"
        case .planTask: return "calendar"
        case .addSteps: return "list.bullet.indent"
        }
    }

    /// Soft fill of the card row (text on it stays `DSColor.textPrimary`).
    var tint: Color {
        switch self {
        case .createTask: return DSColor.other
        case .addShoppingItem: return DSColor.shopping
        case .createNote: return DSColor.anytime
        case .planTask: return DSColor.afternoon
        case .addSteps: return DSColor.anytime
        }
    }
}

/// The cards of one proposal, in the conversation: title, duration and day on each, change in place (pencil, or long
/// press), then "Approve (n)" and "Cancel". Once approved the card shrinks to a quiet recap with "Undo".
/// Nothing is written before "Approve".
struct ProposalCardInline: View {
    let assistant: AssistantSession
    let proposal: Proposal
    let onEdit: (CardEditTarget) -> Void

    var body: some View {
        if let reorganization = assistant.reorganization(for: proposal) {
            ReorganizationCardView(
                assistant: assistant, item: reorganization,
                onEdit: { onEdit(CardEditTarget(proposal: proposal, card: $0)) })
        } else {
            Card(padding: DSSpace.m) {
                VStack(alignment: .leading, spacing: DSSpace.s) {
                    ForEach(visibleCards) { card in
                        ProposalCardRow(
                            proposal: proposal, card: card,
                            title: L10n.string(card.titleKey, card.titleArgument),
                            details: Self.details(of: card), note: card.note,
                            onEdit: { onEdit(CardEditTarget(proposal: proposal, card: $0)) })
                    }
                    ProposalFooter(assistant: assistant, proposal: proposal)
                }
            }
        }
    }

    /// While waiting, every card; once approved, only the ones that were kept.
    private var visibleCards: [ActionCard] {
        switch proposal.state {
        case .pending, .cancelled: return proposal.cards
        case .approved, .undone: return proposal.cards.filter { proposal.isIncluded($0.id) }
        }
    }

    /// Quantity, duration and day of a card, as short pieces.
    static func details(of card: ActionCard) -> [String] {
        var parts: [String] = []
        if let quantity = card.quantity, !quantity.isEmpty { parts.append(quantity) }
        if let minutes = card.minutes {
            parts.append(String(format: L10n.string("task.row.minutes %lld"), minutes))
        }
        if let key = card.dayKey { parts.append(L10n.string(key)) }
        // A precise day (a dated milestone of a plan) and a start time, when the card has them.
        if let day = card.exactDay {
            parts.append(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
        }
        if let start = card.startMinute {
            parts.append(String(format: "%02d:%02d", start / 60, start % 60))
        }
        if !card.steps.isEmpty {
            parts.append(String(format: L10n.string("assistant.card.steps %lld"), card.steps.count))
        }
        return parts
    }
}

/// One line of a proposal: keep / leave out, what it is, how long and when, and the pencil. VoiceOver reads it as one
/// element and offers "Edit" and "Leave out / Include" as actions.
struct ProposalCardRow: View {
    let proposal: Proposal
    let card: ActionCard
    let title: String
    let details: [String]
    /// A sentence under the title (the reason of a move), if any.
    var note: String?
    let onEdit: (ActionCard) -> Void

    var body: some View {
        let pending = proposal.state == .pending
        let included = proposal.isIncluded(card.id)
        let toggleKey = included ? "assistant.card.exclude" : "assistant.card.include"
        HStack(spacing: DSSpace.s) {
            if pending {
                Button { proposal.setIncluded(card.id, !included) } label: {
                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(included ? DSColor.done : DSColor.textSecondary)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey(toggleKey)))
            }
            Image(systemName: card.kind.symbol)
                .foregroundStyle(DSColor.accentText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                Text(title)
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                if let note, !note.isEmpty {
                    Text(note).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                }
                if !card.isComplete && pending {
                    Text("assistant.card.incomplete").font(DSFont.footnote).foregroundStyle(DSColor.accentText)
                }
            }
            Spacer(minLength: 0)
            if pending {
                Button { onEdit(card) } label: {
                    Image(systemName: "pencil")
                        .foregroundStyle(DSColor.accentText)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                }
                .accessibilityLabel(Text("assistant.card.edit"))
            }
        }
        .padding(.horizontal, DSSpace.m)
        .padding(.vertical, DSSpace.xs)
        .frame(minHeight: DSMetrics.minTap)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.s, style: .continuous)
                .fill(card.kind.tint.opacity(included ? 1 : 0.4)))
        .opacity(proposal.state == .cancelled ? 0.5 : 1)
        // Long press: the same actions as the buttons.
        .contextMenu {
            if pending {
                Button { onEdit(card) } label: { Label("assistant.card.edit", systemImage: "pencil") }
                Button { proposal.setIncluded(card.id, !included) } label: {
                    Label(LocalizedStringKey(toggleKey), systemImage: included ? "minus.circle" : "plus.circle")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text("assistant.card.edit")) { if pending { onEdit(card) } }
        .accessibilityAction(named: Text(LocalizedStringKey(toggleKey))) {
            proposal.setIncluded(card.id, !included)
        }
    }
}

/// "Approve (n)" and "Cancel" while pending, then a quiet line of what happened, with "Undo" for the last approved
/// action. Shared by every proposal of the assistant (cards of requests and reorganisations). No red, no blame.
struct ProposalFooter: View {
    let assistant: AssistantSession
    let proposal: Proposal

    var body: some View {
        Group {
            switch proposal.state {
            case .pending:
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DSSpace.s) { approveButton; cancelButton }
                    VStack(spacing: DSSpace.s) { approveButton; cancelButton }
                }
            case .approved:
                HStack(spacing: DSSpace.s) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(DSColor.done)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey((proposal.result?.failed ?? 0) > 0 ? "assistant.state.partial" : "assistant.state.approved"))
                        .font(DSFont.callout)
                        .foregroundStyle(DSColor.textPrimary)
                    Spacer(minLength: 0)
                    if assistant.canUndo(proposal) {
                        SoftButton(title: "chat.undo", systemImage: "arrow.uturn.backward", kind: .secondary, fillsWidth: false) {
                            assistant.undoLast()
                        }
                        .accessibilityLabel(Text("assistant.undo"))
                    }
                }
            case .cancelled:
                Label("assistant.state.cancelled", systemImage: "xmark")
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.textSecondary)
            case .undone:
                Label("assistant.state.undone", systemImage: "arrow.uturn.backward")
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.textSecondary)
            }
        }
        // A light "done" tap when the cards are approved.
        .sensoryFeedback(trigger: proposal.state) { _, new in new == .approved ? .success : nil }
    }

    private var approveButton: some View {
        SoftButton(title: "assistant.approve \(proposal.approveCount)", systemImage: "checkmark", kind: .primary) {
            assistant.approve(proposal)
        }
        .disabled(proposal.approveCount == 0)
    }

    private var cancelButton: some View {
        SoftButton(title: "assistant.cancel", kind: .secondary) {
            assistant.cancel(proposal)
        }
    }
}
