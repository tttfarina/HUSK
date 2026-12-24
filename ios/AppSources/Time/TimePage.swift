import SwiftUI
import PlannerCore

/// The time alone on the screen. The hourglass: a touch lays it down (pause), a wide gesture turns it over (ten minutes
/// more). The candle: the finger blows on the flame.
struct TimePage: View {
    let model: AgendaModel
    let glass: HourglassMotion
    let candle: CandleMotion
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var namedID: UUID?
    @FocusState private var isNaming: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            content(model.now(at: timeline.date))
        }
        .background(DSColor.background.ignoresSafeArea())
        .overlay(alignment: .bottom) { UndoToast(center: model.undo) }
    }

    private func content(_ state: GaugeState) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Drawing("cv", .line, size: 24)
                        .foregroundStyle(DSColor.textSecondary)
                        .frame(width: DSMetrics.minTap, height: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("cal.close"))
                Spacer()
            }
            .padding(.leading, DSSpace.m)
            switch state {
            case .task(let id, let left, let share): taskPage(id, left, share)
            case .free(let left, let share): freePage(left, share)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 40).onEnded { value in
                // The object keeps its own gestures: only a drag from the upper part closes the page.
                let move = value.translation
                if move.height > 110, abs(move.width) < 70, value.startLocation.y < 220 { dismiss() }
            })
    }

    // MARK: A task

    private func taskPage(_ id: UUID, _ left: TimeInterval, _ share: Double) -> some View {
        let task = model.tasks(on: Date()).first { $0.id == id }
        return VStack(spacing: DSSpace.s) {
            HStack(spacing: DSSpace.s) {
                Drawing(task?.drawing ?? "star", size: 18)
                TextField(text: $name) { Text("cal.name") }
                    .font(DSFont.callout)
                    .multilineTextAlignment(.center)
                    .fixedSize()
                    .submitLabel(.done)
                    .focused($isNaming)
                    .onSubmit(keepName)
                    .onChange(of: isNaming) { _, focused in if !focused { keepName() } }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, DSSpace.page)
            bigTime(TimeGauge.clock(left))
            Spacer(minLength: 0)
            HourglassView(share: share, isPaused: model.isPaused, motion: glass)
                .frame(maxWidth: 300, maxHeight: 375)
                .contentShape(Rectangle())
                .onTapGesture { model.togglePause() }
                .gesture(turn(id))
                .accessibilityElement()
                .accessibilityLabel(model.isPaused ? Text("time.resume") : Text("time.pause"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.togglePause() }
                .accessibilityAction(named: Text("time.tenMore")) { model.addTenMinutes(id) }
            Text(model.isPaused ? "time.paused" : "time.flip")
                .font(DSFont.subheadline)
                .foregroundStyle(DSColor.textSecondary)
            Spacer(minLength: 0)
            Button {
                keepName()
                model.finish(id)
                dismiss()
            } label: {
                Drawing("ok", .line, size: 26)
                    .foregroundStyle(DSColor.onAccent)
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(DSColor.accent))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("cal.finish"))
            .padding(.bottom, DSSpace.xl)
        }
        .onAppear { follow(id, task?.title) }
        .onChange(of: id) { follow(id, task?.title) }
        .onDisappear(perform: keepName)
        .sensoryFeedback(.impact(weight: .light), trigger: model.isPaused)
    }

    private func follow(_ id: UUID, _ title: String?) {
        keepName()
        namedID = id
        name = title ?? ""
        model.syncPause()
    }

    /// The name typed, even if the person never touched "Done". Nothing happens when it did not change.
    private func keepName() {
        if let namedID { model.rename(namedID, name) }
    }

    private func turn(_ id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                glass.pull = max(-1.2, min(1.2, value.translation.width / 150))
                glass.tip = max(-0.5, min(0.5, value.translation.height / 300))
            }
            .onEnded { value in
                glass.pull = 0
                glass.tip = 0
                guard abs(value.translation.width) > 115 else { return }
                glass.flip(forward: value.translation.width > 0)
                if model.isPaused { model.togglePause() }
                model.addTenMinutes(id)
            }
    }

    // MARK: Free time

    private func freePage(_ left: TimeInterval?, _ share: Double) -> some View {
        VStack(spacing: DSSpace.s) {
            Text(left == nil ? "time.rest" : "time.forYou").font(DSFont.callout).foregroundStyle(DSColor.textPrimary)
            if let left { bigTime(TimeGauge.clock(left)) } else {
                Text("time.calm").font(DSFont.composer).foregroundStyle(DSColor.textPrimary)
            }
            Spacer(minLength: 0)
            CandleView(share: share, motion: candle)
                .frame(maxWidth: 300, maxHeight: 375)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { value in
                        candle.blow(value.velocity.width / 160)
                    })
            Text("time.blow").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
            Spacer(minLength: DSSpace.xxl)
        }
    }

    private func bigTime(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(.largeTitle, weight: .light).monospacedDigit())
            .scaleEffect(1.5)
            .frame(minHeight: 66)
            .foregroundStyle(DSColor.textPrimary)
            .contentTransition(.numericText(countsDown: true))
    }
}
