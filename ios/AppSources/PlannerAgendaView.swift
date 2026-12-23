import SwiftUI
import PlannerCore

/// The blocks of the day one under the other, at their natural height. Used with the accessibility text sizes, where a
/// timeline to scale would cut the titles. Moving a block is done from its edit screen.
struct PlannerAgendaView: View {
    let model: PlannerViewModel
    let now: Date
    let onOpen: (PlannerBlock, BlockStatus) -> Void
    let onEdit: (PlannerBlock) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: DSSpace.s) {
                ForEach(model.blocks) { block in
                    let status = model.status(of: block, at: now)
                    Button { onOpen(block, status) } label: {
                        PlannerBlockView(
                            block: block, status: status,
                            startText: PlannerFormat.time(model.date(atMinute: block.startMinute)),
                            endText: PlannerFormat.time(model.date(atMinute: block.visibleEndMinute)),
                            isCompact: false, isLifted: false, wraps: true)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu { actions(block, status) }
                    .accessibilityActions { actions(block, status) }
                }
            }
            .padding(DSSpace.l)
        }
    }

    @ViewBuilder
    private func actions(_ block: PlannerBlock, _ status: BlockStatus) -> some View {
        Button("task.edit") { onEdit(block) }
        Button(status == .done ? LocalizedStringKey("task.undone") : LocalizedStringKey("task.done")) {
            model.toggleDone(id: block.id)
        }
        if status == .toReplan {
            Button("planner.action.restore") { model.restore(id: block.id) }
        } else if status != .done {
            Button("planner.action.skip") { model.skipToday(id: block.id) }
        }
        Button("task.delete", role: .destructive) { model.requestDelete(id: block.id) }
    }
}
