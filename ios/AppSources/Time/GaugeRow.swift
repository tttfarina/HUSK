import SwiftUI
import PlannerCore

/// What is left of the time: the hourglass of the task of the moment, or a candle when the time is free. It stands in a
/// pool of light that draws in as the time goes by. Touching it opens the full page.
struct GaugeRow: View {
    let model: AgendaModel
    let glass: HourglassMotion
    let candle: CandleMotion
    let onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let reading = model.reading(at: timeline.date)
            Button(action: onOpen) { content(reading) }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: label(reading)))
                .accessibilityHint(Text("time.open"))
                .onChange(of: taskID(reading.state), initial: true) { model.syncPause() }
        }
    }

    private func taskID(_ state: GaugeState) -> UUID? {
        if case .task(let id, _, _) = state { return id }
        return nil
    }

    private func content(_ reading: GaugeReading) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: DSSpace.m) {
                    object(reading.state).frame(width: 64, height: 80)
                    words(reading).padding(.leading, 9)
                }
            } else {
                HStack(alignment: .top, spacing: DSSpace.m) {
                    object(reading.state).frame(width: 64, height: 80)
                    words(reading)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, -9)
        .padding(.bottom, DSSpace.m)
        .background(alignment: .topLeading) { GaugeLight(share: share(reading.state)) }
        .contentShape(Rectangle())
    }

    /// A countdown for a task. Free time is not counted down to the second: only how much there is, and what follows.
    private func words(_ reading: GaugeReading) -> some View {
        VStack(alignment: .leading, spacing: DSMetrics.dayCaptionGap) {
            switch reading.state {
            case .task(_, let left, _):
                Text(verbatim: TimeGauge.clock(left))
                    .font(DSFont.clock)
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                if let title = reading.currentTitle {
                    Text(verbatim: title).font(DSFont.subheadline.weight(.semibold))
                }
            case .free(let left, _):
                Group {
                    if let left { Text("time.yours \(minutes(left))") } else { Text("time.calm") }
                }
                .font(DSFont.composer)
            }
            Group {
                if let next = reading.nextTitle {
                    Text("time.then \(next)")
                } else if case .free = reading.state {
                    Text("time.rest")
                }
            }
            .font(DSFont.subheadline)
            .foregroundStyle(DSColor.dayInk)
        }
        .foregroundStyle(DSColor.dayInk)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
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

    private func label(_ reading: GaugeReading) -> String {
        let current: String
        switch reading.state {
        case .task(_, let left, _):
            let title = reading.currentTitle ?? ""
            current = String(localized: "time.left \(title) \(minutes(left))")
        case .free(let left?, _):
            current = String(localized: "time.freeFor \(minutes(left))")
        case .free(nil, _): return L10n.string("time.rest")
        }
        guard let next = reading.nextTitle else { return current }
        return current + ". " + String(localized: "time.then \(next)")
    }
}

/// The light on the ground, seen from the side: it reaches the edge of the screen when all the time is left. A halo
/// stays round the flame. The object stands at 32 points from the left, its foot at 76.
private struct GaugeLight: View {
    let share: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            let reach = 36 + (space.size.width - 36) * min(1, max(0, share))
            EllipticalGradient(
                stops: [
                    .init(color: DSColor.flame.opacity(0.42), location: 0),
                    .init(color: DSColor.flame.opacity(0.36), location: 0.3),
                    .init(color: DSColor.flame.opacity(0.2), location: 0.75),
                    .init(color: DSColor.flame.opacity(0), location: 1),
                ])
                .frame(width: reach * 2, height: 24)
                .position(x: 32, y: 76)
            EllipticalGradient(colors: [DSColor.flame.opacity(0.26), DSColor.flame.opacity(0)])
                .frame(width: 130, height: 130)
                .position(x: 32, y: 30)
        }
        .animation(reduceMotion ? nil : .linear(duration: 1), value: share)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
