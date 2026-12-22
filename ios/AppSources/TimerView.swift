import SwiftUI
import SwiftData
import AdaptationCore
import TaskCore

/// Visual timer: a disc that empties, calm colours, no alarm.
/// After a finished task, an optional question ("Easier / As planned / Harder") feeds the learned durations; before
/// the start, a learned duration can be proposed (never applied without a tap).
struct TimerView: View {
    @State private var session: TimerSession
    private let store: TaskStore
    @State private var feeling: FeelingPrompt?
    @State private var learned: LearnedDuration?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.adaptation) private var adaptation

    /// The measured run waiting for its (optional) answer.
    private struct FeelingPrompt: Identifiable {
        let id = UUID()
        let recordID: UUID
    }

    init(task: TaskItem, store: TaskStore, minutes: Int? = nil) {
        self.store = store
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
        .onAppear(perform: configureAdaptation)
        // Answered or not, the timer closes once the question is over.
        .sheet(item: $feeling, onDismiss: { dismiss() }) { prompt in
            if let adaptation {
                FeelingQuestionView(question: adaptation.text(AdaptationMessage.feltQuestion)) { answer in
                    keep(answer, for: prompt.recordID)
                }
            }
        }
    }

    // MARK: Learned durations

    /// Measures finished tasks and looks for a learned duration. Only for real tasks: a free timer saves nothing.
    private func configureAdaptation() {
        guard let adaptation, session.task.modelContext != nil else { return }
        session.onCompleted = { run in
            let record = try? adaptation.history.record(
                taskID: session.task.id, category: session.task.domain,
                estimatedMinutes: run.plannedMinutes, actualMinutes: run.actualMinutes)
            if let record { feeling = FeelingPrompt(recordID: record.id) }
        }
        let minutes = Int(session.timer.duration / 60)
        learned = adaptation.history.proposal(for: session.task.domain, estimatedMinutes: minutes)
    }

    private func keep(_ answer: TaskFeeling?, for recordID: UUID) {
        guard let adaptation, let answer, let record = try? adaptation.history.record(id: recordID) else { return }
        try? adaptation.history.setFeeling(record, answer)
    }

    private func accept(_ proposal: LearnedDuration) {
        do {
            try store.setEstimatedMinutes(session.task, proposal.minutes)
            session.adoptMinutes(proposal.minutes)
        } catch {
            session.saveFailed = true
        }
        learned = nil
    }

    @ViewBuilder
    private func learnedCard(_ proposal: LearnedDuration) -> some View {
        if let adaptation {
            VStack(spacing: 10) {
                Text(adaptation.text(AdaptationMessage.learnedProposal, ["minutes": "\(proposal.minutes)"]))
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button { accept(proposal) } label: {
                        Text("adaptation.yes").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { learned = nil } label: {
                        Text("adaptation.no").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .contain)
        }
    }

    /// Marks the task done. When the timer measured something, the optional question comes next, then the timer closes.
    private func finish() {
        session.complete()
        if feeling == nil { dismiss() }
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        let phase = session.phase(at: date)
        VStack(spacing: 28) {
            Spacer(minLength: 0)
            disc(at: date, phase: phase)
            statusText(phase: phase)
            if phase == .idle, let learned { learnedCard(learned) }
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
                small("timer.done", "checkmark") { finish() }
            case .paused:
                big("timer.resume", "play.fill") { session.start() }
                small("timer.done", "checkmark") { finish() }
                small("timer.reset", "arrow.counterclockwise") { session.reset() }
            case .finished:
                big("timer.done", "checkmark") { finish() }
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

/// "How was it?": three closed answers and "Skip". Optional, and only kept on the device.
private struct FeelingQuestionView: View {
    let question: String
    let onAnswer: (TaskFeeling?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Text(question)
                .font(.title3.weight(.medium))
                .accessibilityAddTraits(.isHeader)
            ForEach(TaskFeeling.allCases, id: \.self) { feeling in
                Button {
                    onAnswer(feeling)
                    dismiss()
                } label: {
                    Label(Self.labelKey(feeling), systemImage: Self.icon(feeling))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
            Button {
                onAnswer(nil)
                dismiss()
            } label: {
                Text("feeling.skip").frame(minHeight: 44)
            }
        }
        .padding()
        .presentationDetents([.medium])
    }

    private static func labelKey(_ feeling: TaskFeeling) -> LocalizedStringKey {
        switch feeling {
        case .easier: return "feeling.easier"
        case .asPlanned: return "feeling.asPlanned"
        case .harder: return "feeling.harder"
        }
    }

    private static func icon(_ feeling: TaskFeeling) -> String {
        switch feeling {
        case .easier: return "arrow.down.circle"
        case .asPlanned: return "equal.circle"
        case .harder: return "arrow.up.circle"
        }
    }
}
