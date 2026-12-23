import SwiftUI
import OnboardingCore
import PlanCore
import PlannerCore
import TaskCore

/// How the journey ended.
enum PlanOutcome {
    /// The plan and its blocks were created.
    case created
    /// "Skip": nothing was created.
    case skipped
    /// "Another idea": a simple task was created.
    case idea(TaskItem)
}

/// From a goal to a plan, in three steps: proposals, a few questions per chosen proposal, a week-by-week preview.
/// Used by the welcome (third screen) and by "My plans". Nothing reaches the planner before "Confirm".
struct PlanJourneyView: View {
    @Bindable var model: PlanJourneyModel
    /// Where the interrupted journey is kept (one key per entry point).
    let storageKey: String
    /// When set, the first screen shows a "back" arrow that calls it (the welcome has its own header instead).
    var onLeave: (() -> Void)?
    let onFinished: (PlanOutcome) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsOtherIdea = false
    @State private var otherIdeaText = ""
    @State private var otherIdeaFailed = false
    @State private var moveRefusal: MoveCheck?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch model.phase {
                case .proposals, .finished: ProposalsScreen(model: model)
                case .questions: QuestionScreen(model: model)
                case .preview: PreviewScreen(model: model, moveRefusal: $moveRefusal)
                }
            }
            .id(model.phase)
            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            bottomBar
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: model.phase)
        .task {
            if !model.hasLoadedProposals {
                if let saved = JourneyPersistence.load(key: storageKey, goal: model.goalText) {
                    await model.restore(saved)
                }
                if !model.hasLoadedProposals { await model.loadProposals() }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, model.phase != .finished { JourneyPersistence.save(model.snapshot, key: storageKey) }
        }
        .sheet(isPresented: $showsOtherIdea) { otherIdeaSheet }
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
        .alert(Text("plan.move.title"), isPresented: Binding(
            get: { moveRefusal != nil }, set: { if !$0 { moveRefusal = nil } })
        ) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text(moveRefusal == .beforeStart ? LocalizedStringKey("plan.move.before") : LocalizedStringKey("plan.move.refused"))
        }
    }

    // MARK: Bars

    private var showsBack: Bool { model.phase != .proposals || onLeave != nil }

    private var topBar: some View {
        HStack {
            Button {
                if model.phase == .proposals { onLeave?() } else { Task { await model.goBack() } }
            } label: {
                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
            }
            .opacity(showsBack ? 1 : 0)
            .disabled(!showsBack)
            .accessibilityHidden(!showsBack)
            .accessibilityLabel(Text("welcome.back"))
            Spacer()
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var bottomBar: some View {
        switch model.phase {
        case .proposals, .finished:
            VStack(spacing: 8) {
                Button { Task { await model.confirmProposals() } } label: {
                    Text("welcome.continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canContinueFromProposals)
                HStack {
                    Button { showsOtherIdea = true } label: {
                        Text("plan.proposals.other").frame(minHeight: 44)
                    }
                    Spacer()
                    Button { skip() } label: {
                        Text("plan.skip").frame(minHeight: 44)
                    }
                }
            }
            .padding()
        case .questions:
            VStack(spacing: 8) {
                Button { Task { await model.advance() } } label: {
                    Text("welcome.continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button { Task { await model.skipCurrentQuestion() } } label: {
                    Text("plan.question.skip").frame(minHeight: 44)
                }
            }
            .padding()
        case .preview:
            VStack(spacing: 8) {
                Button { validate() } label: {
                    Text("plan.validate").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canValidate)
                Button { skip() } label: {
                    Text("plan.skip").frame(minHeight: 44)
                }
            }
            .padding()
        }
    }

    // MARK: Actions

    private func skip() {
        JourneyPersistence.clear(key: storageKey)
        onFinished(.skipped)
    }

    private func validate() {
        do {
            try model.validate()
            JourneyPersistence.clear(key: storageKey)
            onFinished(.created)
        } catch {
            // `saveFailed` is set by the model: a calm message, and the preview stays as it is.
        }
    }

    private var otherIdeaSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("plan.other.placeholder", text: $otherIdeaText, axis: .vertical)
                        .lineLimit(1...4)
                } header: {
                    Text("plan.other.title")
                } footer: {
                    if otherIdeaFailed { Text("plan.other.tooLong") }
                }
            }
            .dsScreenBackground()
            .navigationTitle(Text("plan.proposals.other"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("note.edit.cancel") { showsOtherIdea = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("plan.other.add") { addOtherIdea() }
                        .disabled(otherIdeaText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func addOtherIdea() {
        do {
            let task = try model.addOtherIdea(otherIdeaText)
            showsOtherIdea = false
            JourneyPersistence.clear(key: storageKey)
            onFinished(.idea(task))
        } catch {
            otherIdeaFailed = true
        }
    }
}

// MARK: - 1. Proposals

private struct ProposalsScreen: View {
    let model: PlanJourneyModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(model.needsDomainChoice ? LocalizedStringKey("plan.domain.title") : LocalizedStringKey("plan.proposals.title"))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                if !model.goalText.isEmpty {
                    Text("welcome.goal.profile.value \(model.goalText)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if model.isLoading || !model.hasLoadedProposals {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else if model.needsDomainChoice {
                    domainChoice
                } else {
                    proposalList
                }
                if model.showsHealthNotice {
                    Label("plan.health", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }

    private var proposalList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("plan.proposals.subtitle")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(model.offered) { proposal in
                let selected = model.isSelected(proposal.id)
                Button { model.toggle(proposal.id) } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: PlanLabels.text(proposal.label))
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .foregroundStyle(selected ? DSColor.accent : Color.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous)
                            .fill(selected ? DSColor.accent.opacity(0.15) : DSColor.surfaceMuted))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private var domainChoice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("plan.domain.subtitle")
                .font(.callout)
                .foregroundStyle(.secondary)
            ForEach(model.bank.families) { family in
                Button { Task { await model.chooseDomain(family.id) } } label: {
                    HStack {
                        Text(verbatim: PlanLabels.text(family.label))
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 2. Questions

private struct QuestionScreen: View {
    let model: PlanJourneyModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let proposal = model.currentProposal {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("plan.question.progress \(model.proposalStep.current) \(model.proposalStep.total)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(verbatim: PlanLabels.text(proposal.label))
                            .font(.headline)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let prompt = model.currentPrompt {
                    Text(verbatim: PlanLabels.text(prompt.question.label))
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    // Why it is asked: the reason written in the bank.
                    Label {
                        Text(verbatim: PlanLabels.text(prompt.question.reason))
                    } icon: {
                        Image(systemName: "questionmark.circle")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    PlanQuestionInput(prompt: prompt, model: model, language: model.language)
                        .id(prompt.id)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding()
                }
                if model.showsHealthNotice {
                    Label("plan.health", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }
}

// MARK: - 3. Preview

private struct PreviewScreen: View {
    let model: PlanJourneyModel
    @Binding var moveRefusal: MoveCheck?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("plan.preview.title")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("plan.preview.subtitle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                adjustments
                if let preview = model.preview {
                    if preview.isEmpty {
                        Text("plan.empty").foregroundStyle(.secondary)
                    }
                    if preview.guardrailsAdjusted {
                        Label("plan.trimmed", systemImage: "leaf")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(preview.weeks) { week in
                        WeekSection(week: week, model: model, moveRefusal: $moveRefusal)
                    }
                    if !preview.unplaced.isEmpty { unplaced(preview.unplaced) }
                }
                if model.showsHealthNotice {
                    Label("plan.health", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }

    private var adjustments: some View {
        HStack(spacing: 8) {
            Button { model.makeLighter() } label: {
                Label("plan.adjust.lighter", systemImage: "minus.circle").frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!model.canMakeLighter)
            Button { model.addSessions() } label: {
                Label("plan.adjust.more", systemImage: "plus.circle").frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(!model.canAddSessions)
        }
        .buttonStyle(.bordered)
    }

    /// Blocks that found no free slot: said calmly, with another day when there is one.
    private func unplaced(_ items: [UnplacedOccurrence]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("plan.unplaced.title").font(.headline)
            ForEach(items, id: \.occurrence.key) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: PlanLabels.text(item.occurrence.title))
                    Text(verbatim: PlanFormat.day(item.occurrence.day)).font(.caption).foregroundStyle(.secondary)
                    if let day = item.suggestedDay {
                        Button {
                            let result = model.acceptSuggestion(for: item.occurrence.key)
                            if result != .allowed { moveRefusal = result }
                        } label: {
                            Text("plan.unplaced.suggest \(PlanFormat.day(day))").frame(minHeight: 44)
                        }
                    } else {
                        Text("plan.unplaced.none").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
            }
        }
    }
}

private struct WeekSection: View {
    let week: WeekPreview
    let model: PlanJourneyModel
    @Binding var moveRefusal: MoveCheck?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("plan.week.title \(week.index + 1)").font(.headline)
                    if week.isLighter {
                        // Written, so the information is not carried by colour alone.
                        Text("plan.week.lighter")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(DSColor.surfaceMuted))
                    }
                }
                HStack(spacing: 4) {
                    Text(verbatim: PlanFormat.day(week.startDay))
                    Text(verbatim: "·")
                    Text("plan.week.sessions \(week.sessionCount)")
                    if week.sessionMinutes > 0 {
                        Text(verbatim: "·")
                        Text("plan.minutes \(week.sessionMinutes)")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if week.occurrences.isEmpty {
                Text("plan.week.empty").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(week.occurrences) { item in
                OccurrenceRow(item: item, week: week, model: model, moveRefusal: $moveRefusal)
            }
        }
    }
}

private struct OccurrenceRow: View {
    let item: PlannedOccurrence
    let week: WeekPreview
    let model: PlanJourneyModel
    @Binding var moveRefusal: MoveCheck?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: item.icon.systemName)
                .foregroundStyle(item.color.color)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: PlanLabels.text(item.title))
                Text(verbatim: "\(PlanFormat.day(item.day)) · \(timeText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            // The same actions as a swipe would give, always visible and reachable by VoiceOver.
            Menu {
                Menu("plan.item.move") {
                    ForEach(0..<7, id: \.self) { offset in
                        let target = week.startDay.adding(days: offset)
                        Button(PlanFormat.day(target)) {
                            let result = model.moveOccurrence(key: item.key, to: target)
                            if result != .allowed { moveRefusal = result }
                        }
                        .disabled(target == item.day)
                    }
                }
                Button(role: .destructive) { model.removeOccurrence(key: item.key) } label: {
                    Label("plan.item.remove", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("plan.item.actions"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).fill(DSColor.surfaceMuted))
    }

    private var timeText: String {
        guard let start = item.startMinute else { return String(localized: "plan.item.noTime") }
        return PlanFormat.time(start) + " · " + PlannerFormat.minutes(item.durationMinutes)
    }
}

// MARK: - Formatting

enum PlanFormat {
    /// "mar. 29 déc." in the language and calendar of the device.
    static func day(_ day: CalendarDay) -> String {
        day.startOfDay(calendar: .current).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func time(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}
