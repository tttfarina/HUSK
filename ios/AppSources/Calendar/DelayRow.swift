import SwiftUI

/// Being late without redoing the day: one quiet line that opens in its place.
struct DelayRow: View {
    let model: AgendaModel
    @State private var isOpen = false

    var body: some View {
        HStack(spacing: DSSpace.l) {
            if isOpen {
                ForEach([10, 30, 60], id: \.self) { minutes in
                    word(Text(verbatim: "+" + PlannerFormat.minutes(minutes))) { model.delayRest(by: minutes) }
                        .accessibilityLabel(Text("delay.by \(PlannerFormat.minutes(minutes))"))
                }
                word(Text("delay.tomorrow")) { model.moveRestToTomorrow() }
            } else {
                Button { withAnimation(DSMotion.settle) { isOpen = true } } label: { label(Text("delay.title")) }
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .font(DSFont.subheadline)
        .foregroundStyle(DSColor.textSecondary)
        .task(id: isOpen) {
            guard isOpen else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { withAnimation(DSMotion.settle) { isOpen = false } }
        }
    }

    private func word(_ text: Text, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(DSMotion.settle) {
                isOpen = false
                action()
            }
        } label: { label(text) }
            .buttonStyle(.plain)
            .foregroundStyle(DSColor.textPrimary)
    }

    private func label(_ text: Text) -> some View {
        text.lineLimit(1).minimumScaleFactor(0.8).frame(minHeight: DSMetrics.minTap).contentShape(Rectangle())
    }
}
