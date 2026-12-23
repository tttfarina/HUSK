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

/// What the assistant proposes, as a plain list: a title and when, on one line. Tap a line to change it; with several
/// lines, a check keeps or leaves out each one. Then one button. Once decided, only a quiet line stays.
/// Nothing is written before the button.
struct ProposalCardInline: View {
    let assistant: AssistantSession
    let proposal: Proposal
    let onEdit: (CardEditTarget) -> Void

    @State private var showsAll = false

    /// Longer lists are folded, so a proposal never fills the screen.
    private static let foldedCount = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch proposal.state {
            case .pending: pending
            case .approved: approved
            case .cancelled: closed("assistant.state.cancelled")
            case .undone: closed("assistant.state.undone")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // A light "done" tap when the proposal is accepted.
        .sensoryFeedback(trigger: proposal.state) { _, new in new == .approved ? .success : nil }
    }

    // MARK: Waiting

    /// One line more than the limit is shown rather than folded: the "show more" line would take the same room.
    private var isFolded: Bool { !showsAll && proposal.cards.count > Self.foldedCount + 1 }

    private var visibleCards: [ActionCard] {
        isFolded ? Array(proposal.cards.prefix(Self.foldedCount)) : proposal.cards
    }

    private var pending: some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow(text: Text("chat.card.eyebrow"))
                    .padding(.top, DSSpace.m)
                    .accessibilityAddTraits(.isHeader)
                ForEach(visibleCards) { card in
                    if card.id != visibleCards.first?.id { line }
                    ProposalCardRow(
                        proposal: proposal, card: card, showsCheck: proposal.cards.count > 1,
                        showsKind: proposal.cards.count == 1 || Set(proposal.cards.map(\.kind)).count > 1,
                        onEdit: { onEdit(CardEditTarget(proposal: proposal, card: card)) })
                }
                if isFolded {
                    line
                    Button { showsAll = true } label: {
                        Text("chat.card.more \(proposal.cards.count - Self.foldedCount)")
                            .font(DSFont.subheadline)
                            .foregroundStyle(DSColor.textSecondary)
                            .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                actions
            }
            .padding(.horizontal, DSSpace.l)
            .padding(.bottom, DSSpace.s)
            .dsPaper(radius: DSRadius.l)
            Label("chat.card.promise", systemImage: "checkmark")
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.done)
        }
    }

    private var line: some View {
        Rectangle().fill(DSColor.separator.opacity(0.6)).frame(height: 0.5)
    }

    private var actions: some View {
        HStack(spacing: DSSpace.l) {
            Button { assistant.approve(proposal) } label: {
                CompactActionLabel(
                    title: proposal.approveCount > 1 ? "chat.card.confirm \(proposal.approveCount)" : "chat.card.confirm",
                    systemImage: "checkmark")
            }
            .buttonStyle(.plain)
            .disabled(proposal.approveCount == 0)
            .opacity(proposal.approveCount == 0 ? 0.45 : 1)
            Button { assistant.cancel(proposal) } label: {
                Text("chat.card.dismiss")
                    .font(DSFont.subheadline)
                    .foregroundStyle(DSColor.textSecondary)
                    .frame(minHeight: DSMetrics.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Decided

    private var approved: some View {
        let isPartial = (proposal.result?.failed ?? 0) > 0
        return HStack(spacing: DSSpace.s) {
            Image(systemName: "checkmark")
                .foregroundStyle(DSColor.done)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(isPartial ? "assistant.state.partial" : "assistant.state.approved"))
                .foregroundStyle(DSColor.textSecondary)
            if assistant.canUndo(proposal) {
                Button { assistant.undoLast() } label: {
                    Text("chat.undo")
                        .foregroundStyle(DSColor.accentText)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("assistant.undo"))
            }
        }
        .font(DSFont.subheadline)
    }

    private func closed(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(DSFont.subheadline)
            .foregroundStyle(DSColor.textSecondary)
    }
}

/// The main action under a proposal: a small filled capsule, with a full-size touch area.
struct CompactActionLabel: View {
    let title: LocalizedStringKey
    var systemImage: String?

    var body: some View {
        HStack(spacing: DSSpace.s) {
            Text(title)
            if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
        }
        .font(DSFont.subheadline.weight(.semibold))
        .foregroundStyle(DSColor.onAccent)
        .padding(.horizontal, DSSpace.l)
        .padding(.vertical, DSSpace.s)
        .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.accent))
        .frame(minHeight: DSMetrics.minTap)
        .contentShape(Rectangle())
    }
}

/// One line of a proposal: the title, then when and how long (under it when the line is too short for both).
/// VoiceOver hears the whole action ("Add the task ...") and gets "Edit" and "Leave out / Include" as actions.
private struct ProposalCardRow: View {
    let proposal: Proposal
    let card: ActionCard
    /// With a single line there is nothing to choose: the button is enough.
    let showsCheck: Bool
    /// The symbol of the kind: for a single line, or when the proposal mixes tasks, shopping and notes.
    let showsKind: Bool
    let onEdit: () -> Void

    private var isIncluded: Bool { proposal.isIncluded(card.id) }
    private var toggleKey: LocalizedStringKey { isIncluded ? "assistant.card.exclude" : "assistant.card.include" }

    var body: some View {
        HStack(spacing: DSSpace.s) {
            if showsCheck {
                Button(action: toggle) {
                    Image(systemName: isIncluded ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isIncluded ? DSColor.accent : DSColor.textSecondary)
                        .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button(action: onEdit) {
                content
                    .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(card.isEditable)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAddTraits(showsCheck && isIncluded ? .isSelected : [])
        .accessibilityAction { if card.isEditable { onEdit() } }
        .accessibilityActions {
            if card.isEditable { Button("assistant.card.edit", action: onEdit) }
            if showsCheck { Button(toggleKey, action: toggle) }
        }
    }

    private var content: some View {
        HStack(spacing: DSSpace.s) {
            if showsKind {
                IconTile(systemImage: card.kind.symbol)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DSSpace.m) {
                    title.lineLimit(1)
                    Spacer(minLength: 0)
                    detail.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    title.multilineTextAlignment(.leading)
                    detail.multilineTextAlignment(.leading)
                }
                .padding(.vertical, DSSpace.s)
            }
            if card.isEditable {
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(DSColor.textSecondary.opacity(0.6))
            }
        }
        .opacity(isIncluded ? 1 : 0.45)
    }

    private var title: Text {
        Text(verbatim: card.title).font(DSFont.body).foregroundStyle(DSColor.textPrimary)
    }

    @ViewBuilder
    private var detail: some View {
        if !card.isComplete {
            Text("assistant.card.incomplete").font(DSFont.footnote).foregroundStyle(DSColor.accentText)
        } else if !details.isEmpty {
            Text(verbatim: details.joined(separator: " · "))
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
        }
    }

    private func toggle() { proposal.setIncluded(card.id, !isIncluded) }

    private var spoken: String {
        var parts = [L10n.string(card.titleKey, card.titleArgument)] + details
        if let note = card.note, !note.isEmpty { parts.append(note) }
        if !card.isComplete { parts.append(L10n.string("assistant.card.incomplete")) }
        return parts.joined(separator: ", ")
    }

    /// Quantity, day, start time, duration and number of steps, as short pieces.
    private var details: [String] {
        var parts: [String] = []
        if let quantity = card.quantity, !quantity.isEmpty { parts.append(quantity) }
        if let key = card.dayKey { parts.append(L10n.string(key)) }
        // A precise day (a dated milestone of a plan).
        if let day = card.exactDay {
            parts.append(day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
        }
        if let start = card.startMinute {
            parts.append(String(format: "%02d:%02d", start / 60, start % 60))
        }
        if let minutes = card.minutes {
            parts.append(String(format: L10n.string("task.row.minutes %lld"), minutes))
        }
        if !card.steps.isEmpty {
            parts.append(String(format: L10n.string("assistant.card.steps %lld"), card.steps.count))
        }
        return parts
    }
}

extension ActionCard.Kind {
    var symbol: String {
        switch self {
        case .createTask: return "checklist"
        case .addShoppingItem: return "cart"
        case .createNote: return "note.text"
        case .planTask: return "calendar"
        case .addSteps: return "list.bullet.indent"
        }
    }
}
