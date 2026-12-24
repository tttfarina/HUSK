import SwiftUI
import PlannerCore

/// What is left of the time: the hourglass of the task of the moment, or a candle when the time is free. It stands in a
/// pool of light that draws in as the time goes by. Touching it opens the full page.
struct GaugeRow: View {
    let model: AgendaModel
    let glass: HourglassMotion
    let candle: CandleMotion
    let onOpen: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let state = model.now(at: timeline.date)
            Button(action: onOpen) { content(state, at: timeline.date) }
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

    private func content(_ state: GaugeState, at date: Date) -> some View {
        HStack(alignment: .center, spacing: DSSpace.m) {
            object(state).frame(width: 64, height: 80)
            words(state, at: date)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, DSSpace.l)
        }
        .padding(.leading, -9)
        .padding(.bottom, DSSpace.m)
        .background(alignment: .topLeading) { GaugeLight(share: share(state)) }
        .contentShape(Rectangle())
    }

    /// A countdown for a task. Free time is not counted down to the second: only how much there is, and what follows.
    @ViewBuilder
    private func words(_ state: GaugeState, at date: Date) -> some View {
        switch state {
        case .task(_, let left, _):
            Text(verbatim: TimeGauge.clock(left))
                .font(DSFont.clock)
                .foregroundStyle(DSColor.textPrimary)
                .contentTransition(.numericText(countsDown: true))
        case .free(let left, _):
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let left { Text("time.yours \(minutes(left))") } else { Text("time.calm") }
                }
                .font(DSFont.composer)
                .foregroundStyle(DSColor.textPrimary)
                Group {
                    if let next = model.nextTitle(at: date) { Text("time.then \(next)") } else { Text("time.rest") }
                }
                .font(DSFont.subheadline)
                .foregroundStyle(DSColor.textSecondary)
            }
        }
    }

    private func minutes(_ left: TimeInterval) -> String {
        PlannerFormat.minutes(Int((left / 60).rounded(.up)))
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

    private func label(_ state: GaugeState) -> String {
        switch state {
        case .task(let id, let left, _):
            let title = model.tasks(on: Date()).first { $0.id == id }?.title ?? ""
            return String(localized: "time.left \(title) \(minutes(left))")
        case .free(let left?, _):
            return String(localized: "time.freeFor \(minutes(left))")
        case .free(nil, _): return L10n.string("time.rest")
        }
    }
}

/// The light on the ground, seen from the side: it reaches the edge of the screen when all the time is left. A halo
/// stays round the flame. The object stands at 32 points from the left, its foot at 76.
private struct GaugeLight: View {
    let share: Double

    var body: some View {
        GeometryReader { space in
            let reach = 36 + (space.size.width - 36) * min(1, max(0, share))
            EllipticalGradient(
                stops: [
                    .init(color: DSColor.flame.opacity(0.6), location: 0),
                    .init(color: DSColor.flame.opacity(0.36), location: 0.3),
                    .init(color: DSColor.flame.opacity(0.2), location: 0.75),
                    .init(color: DSColor.flame.opacity(0), location: 1),
                ])
                .frame(width: reach * 2, height: 32)
                .position(x: 32, y: 76)
            EllipticalGradient(colors: [DSColor.flame.opacity(0.26), DSColor.flame.opacity(0)])
                .frame(width: 130, height: 130)
                .position(x: 32, y: 30)
        }
        .animation(.linear(duration: 1), value: share)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
