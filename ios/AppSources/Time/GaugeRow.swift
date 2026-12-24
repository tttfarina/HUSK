import SwiftUI
import PlannerCore

/// What is left of the time: the hourglass of the task of the moment, or a candle when the time is free, placed on a
/// fine line. Touching it opens the full page.
struct GaugeRow: View {
    let model: AgendaModel
    let glass: HourglassMotion
    let candle: CandleMotion
    let onOpen: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let state = model.now(at: timeline.date)
            Button(action: onOpen) { content(state) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: label(state)))
                .accessibilityHint(Text("time.open"))
                .onChange(of: taskID(state), initial: true) { model.syncPause() }
        }
    }

    private func taskID(_ state: GaugeState) -> UUID? {
        if case .task(let id, _, _) = state { return id }
        return nil
    }

    private func content(_ state: GaugeState) -> some View {
        ZStack(alignment: .leading) {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(DSColor.separator)
                    Capsule().fill(DSColor.flame).frame(width: max(2, space.size.width * share(state)))
                }
            }
            .frame(height: 2)
            .frame(maxHeight: .infinity, alignment: .bottom)
            object(state)
                .frame(width: 64, height: 80)
                .offset(x: -9, y: -5)
            Text(verbatim: text(state))
                .font(DSFont.clock)
                .foregroundStyle(DSColor.textPrimary)
                .contentTransition(.numericText(countsDown: true))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.leading, 58)
        }
        .frame(height: 64)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func object(_ state: GaugeState) -> some View {
        switch state {
        case .task(_, _, let share): HourglassView(share: share, isPaused: model.isPaused, motion: glass)
        case .free(_, let share): CandleView(share: share, motion: candle)
        }
    }

    private func share(_ state: GaugeState) -> Double {
        switch state {
        case .task(_, _, let share), .free(_, let share): return share
        }
    }

    private func text(_ state: GaugeState) -> String {
        switch state {
        case .task(_, let left, _): return TimeGauge.clock(left)
        case .free(let left?, _): return TimeGauge.clock(left)
        case .free(nil, _): return L10n.string("time.free")
        }
    }

    private func label(_ state: GaugeState) -> String {
        switch state {
        case .task(let id, let left, _):
            let title = model.tasks(on: Date()).first { $0.id == id }?.title ?? ""
            return String(localized: "time.left \(title) \(PlannerFormat.minutes(Int((left / 60).rounded(.up))))")
        case .free(let left?, _):
            return String(localized: "time.freeFor \(PlannerFormat.minutes(Int((left / 60).rounded(.up))))")
        case .free(nil, _): return L10n.string("time.untilEvening")
        }
    }
}
