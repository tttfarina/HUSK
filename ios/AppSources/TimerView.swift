import SwiftUI
import TaskCore

/// Visual timer: a disc that empties, calm colours, no alarm.
struct TimerView: View {
    @State private var session: TimerSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(task: TaskItem, store: TaskStore, minutes: Int? = nil) {
        _session = State(initialValue: TimerSession(task: task, store: store, minutes: minutes))
    }

    var body: some View {
        NavigationStack {
            // Redrawn every second. Remaining time is computed from dates, never counted.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(at: context.date)
            }
            .padding()
            .navigationTitle(Text(session.task.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("timer.close") { dismiss() }
                }
            }
        }
        .alert(Text("error.save.title"), isPresented: Binding(get: { session.saveFailed }, set: { session.saveFailed = $0 })) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        let phase = session.phase(at: date)
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            disc(at: date, phase: phase)
            statusText(phase: phase)
            if let step = session.nextStep, phase != .finished {
                nextStepCard(step)
            }
            Spacer(minLength: 0)
            controls(phase: phase)
        }
        .sensoryFeedback(.success, trigger: phase == .finished)
    }

    private func disc(at date: Date, phase: TaskTimer.Phase) -> some View {
        let fraction = session.fraction(at: date)
        let color: Color = phase == .finished ? .teal : .accentColor
        return ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 24)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(color.opacity(phase == .paused ? 0.5 : 1), style: StrokeStyle(lineWidth: 24, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // No animation at all when the user asked to reduce motion.
                .animation(reduceMotion ? nil : .linear(duration: 1), value: fraction)
            Text(TimerFormat.clock(session.remaining(at: date)))
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .padding(40)
        }
        .frame(maxWidth: 320)
        .aspectRatio(1, contentMode: .fit)
        // One element for VoiceOver. The spoken value changes once per minute, not each second.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("timer.title"))
        .accessibilityValue(spokenValue(at: date, phase: phase))
    }

    private func spokenValue(at date: Date, phase: TaskTimer.Phase) -> Text {
        if phase == .finished { return Text("timer.a11y.finished") }
        let minutes = session.timer.remainingWholeMinutes(at: date)
        switch phase {
        case .paused: return Text("timer.a11y.paused \(minutes)")
        default: return Text("timer.a11y.remaining \(minutes)")
        }
    }

    @ViewBuilder
    private func statusText(phase: TaskTimer.Phase) -> some View {
        switch phase {
        case .idle:
            Text("timer.ready").foregroundStyle(.secondary)
        case .running:
            EmptyView()
        case .paused:
            Text("timer.paused").foregroundStyle(.secondary)
        case .finished:
            VStack(spacing: 6) {
                Text("timer.finished").font(.title3.weight(.medium))
                Text("timer.finished.hint").foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
        }
    }

    private func nextStepCard(_ step: TaskStep) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("timer.nextStep").font(.caption).foregroundStyle(.secondary)
                Text(step.title)
            }
            Spacer()
            Button { session.toggleStep(step) } label: {
                Image(systemName: "checkmark.circle").font(.title2)
            }
            .accessibilityLabel(Text("timer.step.check"))
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func controls(phase: TaskTimer.Phase) -> some View {
        VStack(spacing: 12) {
            switch phase {
            case .idle:
                big("timer.start", "play.fill") { session.start() }
            case .running:
                big("timer.pause", "pause.fill") { session.pause() }
            case .paused:
                big("timer.resume", "play.fill") { session.start() }
                small("timer.reset", "arrow.counterclockwise") { session.reset() }
            case .finished:
                big("timer.done", "checkmark") {
                    session.complete()
                    dismiss()
                }
                small("timer.addFive", "plus") { session.addFiveMinutes() }
                small("timer.reset", "arrow.counterclockwise") { session.reset() }
            }
        }
    }

    private func big(_ key: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(key, systemImage: icon).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func small(_ key: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(key, systemImage: icon).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}
