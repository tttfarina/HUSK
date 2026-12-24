import SwiftUI
import ProfileCore
import TaskCore
import OnboardingCore
import PlanCore
import CompletionCore

/// The short welcome shown on the first opening: introduction, goal, first action.
/// Replaces the long questionnaire (which stays reachable as "My profile").
struct WelcomeView: View {
    @State private var flow: OnboardingFlow
    @State private var saveFailed = false
    /// Completion of the goal sentence (screen 2). Nil when the banks could not be read: the old list is shown instead.
    @State private var assistant: CompletionAssistant?
    /// The plan journey of the third screen. Nil when the banks could not be read (old first action instead).
    private let plan: PlanServices?
    /// Called once the welcome is over, with the first-action task (if added) and whether to start its timer.
    let onFinished: (TaskItem?, Bool) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        profile: Profile,
        profileStore: ProfileStore,
        taskStore: TaskStore,
        plan: PlanServices?,
        onFinished: @escaping (TaskItem?, Bool) -> Void
    ) {
        // The language the app is actually displayed in, not the device's first language.
        let language = OnboardingLanguage(code: Bundle.main.preferredLocalizations.first)
        _flow = State(initialValue: OnboardingFlow(
            profile: profile, store: profileStore, taskStore: taskStore, language: language))
        _assistant = State(initialValue: CompletionServices.makeAssistant(profile: profile))
        self.plan = plan
        self.onFinished = onFinished
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch flow.step {
                case .introduction:
                    IntroductionStep(profile: flow.profile, onSubmit: { run { try flow.advance() } })
                case .assistantName:
                    AssistantNameStep(profile: flow.profile)
                case .goal:
                    GoalStep(flow: flow, assistant: assistant)
                case .firstAction:
                    FirstActionStep(flow: flow, plan: plan, planFamilyID: assistant?.planFamilyID) { outcome in
                        finish(with: outcome)
                    }
                }
            }
            .id(flow.step)
            .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            buttons
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: flow.step)
        .onChange(of: scenePhase) { _, phase in
            // Keeps what was typed if the app is interrupted.
            if phase != .active { try? flow.saveProgress() }
        }
        .alert(Text("error.save.title"), isPresented: $saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    // MARK: Header and buttons

    /// The spirit already has its name when it was met before.
    private var steps: [OnboardingStep] {
        OnboardingStep.allCases.filter { $0 != .assistantName || flow.profile.spiritMetAt == nil }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { run { try flow.back() } } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .opacity(flow.step.previous == nil ? 0 : 1)
            .disabled(flow.step.previous == nil)
            .accessibilityHidden(flow.step.previous == nil)
            .accessibilityLabel(Text("welcome.back"))

            Spacer()
            // Three discreet dots. The current one is also larger, so colour is not the only cue.
            HStack(spacing: 8) {
                ForEach(steps, id: \.self) { step in
                    Circle()
                        .fill(step == flow.step ? DSColor.accent : Color.secondary.opacity(0.35))
                        .frame(width: step == flow.step ? 10 : 7, height: step == flow.step ? 10 : 7)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("welcome.progress \((steps.firstIndex(of: flow.step) ?? 0) + 1)"))
            Spacer()
            // Keeps the dots centred.
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var buttons: some View {
        switch flow.step {
        case .introduction:
            VStack(spacing: 8) { continueButton }
                .padding()
        case .assistantName:
            VStack(spacing: 8) {
                continueButton
                Button { run { try flow.skipAssistantName() } } label: {
                    Text("welcome.assistantName.skip").frame(minHeight: 44)
                }
            }
            .padding()
        case .goal:
            VStack(spacing: 8) {
                continueButton
                Button { run { try flow.skipGoal() } } label: {
                    Text("welcome.goal.skip").frame(minHeight: 44)
                }
            }
            .padding()
        case .firstAction where plan == nil:
            VStack(spacing: 8) {
                Button { finish(startTimer: true) } label: {
                    Text("welcome.action.start").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button { finish(startTimer: false) } label: {
                    Text("welcome.action.later").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Button { skipAll() } label: {
                    Text("welcome.action.skip").frame(minHeight: 44)
                }
            }
            .padding()
        case .firstAction:
            // The plan journey draws its own buttons.
            EmptyView()
        }
    }

    private var continueButton: some View {
        Button {
            // While the closed questions are open, "Continue" is possible at any time: the best proposition so far is kept.
            if flow.step == .goal, let text = assistant?.continueWithProvisional() { flow.updateGoalText(text) }
            run { try flow.advance() }
        } label: {
            Text("welcome.continue").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!flow.canContinue)
    }

    // MARK: Actions

    /// Only a save failure is reported, in a calm message: no content, no technical detail.
    private func run(_ action: () throws -> Void) {
        do { try action() } catch ProfileError.nameRequired { /* the button is disabled anyway */ } catch { saveFailed = true }
    }

    private func finish(startTimer: Bool) {
        do {
            let task = try flow.finish(addTask: true)
            onFinished(task, startTimer)
        } catch {
            saveFailed = true
        }
    }

    /// The plan journey ended: a plan was created, an idea was noted, or the person skipped. The welcome is over.
    private func finish(with outcome: PlanOutcome) {
        do {
            _ = try flow.finish(addTask: false)
            if case .idea(let task) = outcome {
                onFinished(task, false)
            } else {
                onFinished(nil, false)
            }
        } catch {
            saveFailed = true
        }
    }

    private func skipAll() {
        do {
            try flow.finish(addTask: false)
            onFinished(nil, false)
        } catch {
            saveFailed = true
        }
    }
}

// MARK: Screen 1

private struct IntroductionStep: View {
    @Bindable var profile: Profile
    let onSubmit: () -> Void
    @FocusState private var nameFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("welcome.intro.title")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("profile.q.displayName.title")
                    .font(.title3)
                VStack(alignment: .leading, spacing: 8) {
                    TextField("profile.name.placeholder", text: $profile.displayName)
                        .textContentType(.nickname)
                        .submitLabel(.continue)
                        .focused($nameFocused)
                        .font(.title3)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(onSubmit)
                        .task { nameFocused = true }
                    if ProfileValidator.nameIssue(profile.displayName) == .nameTooLong {
                        Label("profile.name.tooLong", systemImage: "text.badge.minus")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("welcome.intro.birth.title")
                        .font(.headline)
                    ProfileQuestionInput(profile: profile, question: .birthDate)
                    Text("welcome.intro.birth.hint")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: Assistant name

private struct AssistantNameStep: View {
    let profile: Profile

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("welcome.assistantName.title")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("welcome.assistantName.hint")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                AssistantNameEditor(profile: profile)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

// MARK: Screen 2

private struct GoalStep: View {
    let flow: OnboardingFlow
    /// Nil when the banks could not be read: the previous list of suggestions is used.
    let assistant: CompletionAssistant?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("welcome.goal.title")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                field
                if flow.isGoalTooLong {
                    Label("welcome.goal.tooLong", systemImage: "text.badge.minus")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let assistant, showsCompletion {
                    CompletionPanelView(assistant: assistant) { text in flow.updateGoalText(text) }
                    if assistant.panel == .none, assistant.selectedCompletionID == nil, flow.hasGoal {
                        Text("welcome.goal.none")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    suggestionList
                }
                Label("welcome.goal.privacy", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: flow.suggestions.count) { _, count in
            // Tells VoiceOver how many suggestions there are now (the starter list, shown when the field is empty).
            if assistant == nil || !showsCompletion {
                AccessibilityNotification.Announcement(String(localized: "welcome.goal.count \(count)")).post()
            }
        }
        .onAppear { assistant?.textChanged(flow.goalText) }
    }

    /// Completion follows what is typed. The starter list stays for an empty field and for a chosen starter.
    private var showsCompletion: Bool {
        flow.hasGoal && flow.selectedSuggestionId == nil
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("welcome.goal.prefix")
                .font(.title3.weight(.semibold))
                .accessibilityHidden(true)
            TextField(
                "welcome.goal.placeholder",
                text: Binding(
                    get: { flow.goalText },
                    set: { flow.updateGoalText($0); assistant?.textChanged($0) }),
                axis: .vertical)
                .lineLimit(1...4)
                .font(.title3)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.done)
                .accessibilityLabel(Text("welcome.goal.prefix"))
        }
    }

    private var suggestionList: some View {
        VStack(alignment: .leading, spacing: 8) {
            let suggestions = flow.suggestions
            if suggestions.isEmpty {
                Text("welcome.goal.none")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(suggestions) { suggestion in
                    SuggestionRow(
                        text: suggestion.label[flow.language],
                        isSelected: flow.selectedSuggestionId == suggestion.id,
                        isComingSoon: suggestion.isComingSoon
                    ) {
                        flow.select(suggestion)
                        assistant?.textChanged(flow.goalText)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("welcome.goal.suggestions"))
        .accessibilityValue(Text("welcome.goal.count \(flow.suggestions.count)"))
    }
}

private struct SuggestionRow: View {
    let text: String
    let isSelected: Bool
    let isComingSoon: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(text)
                    .multilineTextAlignment(.leading)
                Spacer()
                if isComingSoon {
                    // Written, so the information is not carried by colour alone.
                    Text("welcome.goal.soon")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(DSColor.surfaceMuted))
                }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? DSColor.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous)
                    .fill(isSelected ? DSColor.accent.opacity(0.15) : DSColor.surfaceMuted)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isComingSoon ? Text("welcome.goal.soon.hint") : Text(""))
    }
}
