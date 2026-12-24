import SwiftUI
import TaskCore

/// A duration: the slider goes by five minutes, the two small signs by one.
struct DurationControl: View {
    @Binding var minutes: Int
    var tint: Color = DSColor.flame
    /// The finger left the slider, or the small signs have been quiet for a moment.
    var onEnd: () -> Void = {}

    @State private var isSliding = false
    @State private var touches = 0

    var body: some View {
        HStack(spacing: 0) {
            Slider(value: value, in: 0...Double(max(180, (minutes + 4) / 5 * 5)), step: 5) {
                Text("cal.duration")
            } onEditingChanged: { editing in
                isSliding = editing
                if !editing { onEnd() }
            }
            .tint(tint)
            .accessibilityValue(Text(verbatim: PlannerFormat.minutes(minutes)))
            .padding(.trailing, DSSpace.xs)
            sign("minus", "cal.minuteLess", -1)
            Text(verbatim: PlannerFormat.minutes(minutes))
                .font(DSFont.subheadline.monospacedDigit())
                .foregroundStyle(DSColor.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(minWidth: 58)
                .accessibilityHidden(true)
            sign("plus", "cal.minuteMore", 1)
        }
        .task(id: touches) {
            guard touches > 0 else { return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled, !isSliding { onEnd() }
        }
    }

    private var value: Binding<Double> {
        Binding(get: { Double(minutes) }, set: { minutes = max(TaskLimits.minMinutes, Int($0.rounded())) })
    }

    private func sign(_ symbol: String, _ label: LocalizedStringKey, _ change: Int) -> some View {
        Button {
            minutes = min(max(minutes + change, TaskLimits.minMinutes), TaskLimits.maxMinutes)
            touches += 1
        } label: {
            Image(systemName: symbol)
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
                .frame(width: 32, height: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(Text(label))
    }
}
