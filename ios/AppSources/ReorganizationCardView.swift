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

    @State private var showsPreview = false

    private var proposal: Proposal { item.proposal }

    var body: some View {
        Card(padding: DSSpace.m) {
            VStack(alignment: .leading, spacing: DSSpace.s) {
                ForEach(proposal.cards) { card in
                    ProposalCardRow(
                        proposal: proposal, card: card,
                        title: L10n.string("adaptation.move.title", card.title),
                        details: card.dayKey.map { [L10n.string($0)] } ?? [],
                        note: item.reasonID(of: card).map { assistant.adaptationText($0) },
                        onEdit: onEdit)
                }
                preview
                ProposalFooter(assistant: assistant, proposal: proposal)
            }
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
                Text("adaptation.preview.title").font(DSFont.callout).foregroundStyle(DSColor.textPrimary)
            }
            .frame(minHeight: DSMetrics.minTap)
        }
    }

    private func list(_ titleKey: LocalizedStringKey, _ items: [ReorganizationPlan.Item]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titleKey)
                .font(DSFont.footnote.weight(.semibold))
                .foregroundStyle(DSColor.textSecondary)
                .accessibilityAddTraits(.isHeader)
            if items.isEmpty {
                Text("adaptation.preview.empty").font(DSFont.callout).foregroundStyle(DSColor.textSecondary)
            }
            ForEach(items) { entry in
                HStack(alignment: .firstTextBaseline) {
                    if let start = entry.startMinute {
                        Text(Self.clock(start)).font(DSFont.callout.monospacedDigit()).foregroundStyle(DSColor.textSecondary)
                    }
                    Text(entry.title).font(DSFont.callout).foregroundStyle(DSColor.textPrimary)
                    Spacer(minLength: 0)
                    Text(String(format: L10n.string("task.row.minutes %lld"), entry.minutes))
                        .font(DSFont.caption)
                        .foregroundStyle(DSColor.textSecondary)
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
