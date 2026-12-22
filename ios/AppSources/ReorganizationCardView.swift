import SwiftUI
import AdaptationCore
import IntentCore

/// The card of a reorganisation (tired, short on time, something came up, heavy day): one line per task to move with
/// its short reason, the before / after lists, then "Approve (n)" / "Cancel". Each move can be left out or its day
/// changed (pencil). Nothing is written before "Approve"; afterwards the last action can be undone.
struct ReorganizationCardView: View {
    let assistant: AssistantSession
    let item: ReorganizationProposal
    let onEdit: (ActionCard) -> Void

    @State private var showsPreview = true

    private var proposal: Proposal { item.proposal }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(assistant.adaptationText(item.plan.introMessageID))
            ForEach(proposal.cards) { card in
                cardRow(card)
            }
            preview
            ProposalFooter(assistant: assistant, proposal: proposal)
        }
    }

    // MARK: One move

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
                Text(L10n.string("adaptation.move.title", card.title)).font(.body)
                if let reason = item.reasonID(of: card) {
                    Text(assistant.adaptationText(reason)).font(.caption).foregroundStyle(.secondary)
                }
                if let key = card.dayKey {
                    Text(L10n.string(key)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if pending {
                Button { onEdit(card) } label: {
                    Image(systemName: "pencil").frame(minWidth: 44, minHeight: 44)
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

    // MARK: Before / after

    @ViewBuilder
    private var preview: some View {
        if proposal.state != .cancelled {
            let result = item.preview()
            DisclosureGroup(isExpanded: $showsPreview) {
                VStack(alignment: .leading, spacing: 10) {
                    list("adaptation.preview.before", item.plan.before)
                    list("adaptation.preview.after", result.stays)
                    if !result.moved.isEmpty { list("adaptation.preview.later", result.moved) }
                }
                .padding(.top, 6)
            } label: {
                Text("adaptation.preview.title").font(.callout.weight(.medium))
            }
            .frame(minHeight: 44)
        }
    }

    private func list(_ titleKey: LocalizedStringKey, _ items: [ReorganizationPlan.Item]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titleKey)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            if items.isEmpty {
                Text("adaptation.preview.empty").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(items) { entry in
                HStack(alignment: .firstTextBaseline) {
                    if let start = entry.startMinute {
                        Text(Self.clock(start)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Text(entry.title).font(.callout)
                    Spacer(minLength: 0)
                    Text(String(format: L10n.string("task.row.minutes %lld"), entry.minutes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// "09:30" from minutes since midnight.
    private static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
