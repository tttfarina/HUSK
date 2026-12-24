import Foundation
import Observation
import ProfileCore
import TaskCore

/// State of the short welcome: introduction, assistant name, goal, first action.
/// Works directly on the profile so an interruption loses nothing. No UI code, no network.
@MainActor
@Observable
public final class OnboardingFlow {
    /// A goal longer than this is not accepted (never cut silently).
    public static let goalMaxLength = 300

    public let profile: Profile
    public let language: OnboardingLanguage
    public private(set) var step: OnboardingStep
    /// What follows "I'd like to...". Use `updateGoalText` to change it.
    public private(set) var goalText: String
    /// Set only while the text is still exactly the chosen suggestion.
    public private(set) var selectedSuggestionId: String?
    /// The first action task, once created (kept so a retry never creates two).
    public private(set) var createdTask: TaskItem?

    @ObservationIgnored private let store: ProfileStore
    @ObservationIgnored private let taskStore: TaskStore
    @ObservationIgnored private let matcher: GoalMatcher
    @ObservationIgnored private let now: () -> Date

    /// Resumes on the screen where the person stopped, with what they had typed.
    public init(
        profile: Profile,
        store: ProfileStore,
        taskStore: TaskStore,
        language: OnboardingLanguage,
        now: @escaping () -> Date = Date.init
    ) {
        self.profile = profile
        self.store = store
        self.taskStore = taskStore
        self.language = language
        self.now = now
        self.matcher = GoalMatcher(language: language)

        let saved = profile.welcomeStepRaw.flatMap(OnboardingStep.init(rawValue:)) ?? .introduction
        // Without a valid name the later screens make no sense.
        self.step = ProfileValidator.nameIssue(profile.displayName) == nil ? saved : .introduction
        self.goalText = profile.welcomeGoalText ?? ""
        if let id = profile.welcomeGoalSuggestionId,
           let suggestion = GoalCatalog.suggestion(withId: id),
           SearchText.sameWords(profile.welcomeGoalText ?? "", suggestion.label[language]) {
            self.selectedSuggestionId = id
        } else {
            self.selectedSuggestionId = nil
        }
    }

    /// The welcome is shown only to someone whose profile is not completed yet.
    /// A profile completed with the old questionnaire (or the new welcome) never sees it again.
    public static func isNeeded(for profile: Profile) -> Bool {
        !profile.isOnboarded
    }

    // MARK: Read

    public var isNameValid: Bool { ProfileValidator.nameIssue(profile.displayName) == nil }

    public var isGoalTooLong: Bool { goalText.count > Self.goalMaxLength }

    public var hasGoal: Bool {
        !goalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The assistant name field may stay empty (the default name is used); a filled one must follow the rules.
    public var isAssistantNameAcceptable: Bool {
        let typed = profile.assistantName ?? ""
        return typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || AssistantName.problem(typed) == nil
    }

    /// Why the typed assistant name is refused, if it is.
    public var assistantNameProblem: AssistantName.Problem? {
        let typed = profile.assistantName ?? ""
        return typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : AssistantName.problem(typed)
    }

    /// Suggestions for the current text (popular ones when it is empty).
    public var suggestions: [GoalSuggestion] { matcher.suggestions(for: goalText) }

    /// True when "Continue" can be pressed on the current screen.
    public var canContinue: Bool {
        switch step {
        case .introduction: return isNameValid
        case .assistantName: return isAssistantNameAcceptable
        case .goal: return hasGoal && !isGoalTooLong
        case .firstAction: return true
        }
    }

    /// The action proposed on the last screen.
    public var firstAction: FirstAction {
        FirstActionSelector.action(selectedSuggestionId: selectedSuggestionId, text: goalText, matcher: matcher)
    }

    // MARK: Goal editing

    /// Typing. Editing the text of a chosen suggestion makes it free text again.
    public func updateGoalText(_ text: String) {
        goalText = text
        if let id = selectedSuggestionId,
           let suggestion = GoalCatalog.suggestion(withId: id),
           SearchText.sameWords(text, suggestion.label[language]) {
            return
        }
        selectedSuggestionId = nil
    }

    /// Tapping a suggestion fills the field; the text stays editable.
    public func select(_ suggestion: GoalSuggestion) {
        goalText = suggestion.label[language]
        selectedSuggestionId = suggestion.id
    }

    // MARK: Moves

    /// "Continue". Throws `ProfileError.nameRequired` / `.invalid` and stays put on a refused answer.
    public func advance() throws {
        switch step {
        case .introduction:
            if let issue = ProfileValidator.nameIssue(profile.displayName) {
                throw issue == .nameMissing ? ProfileError.nameRequired : ProfileError.invalid([issue])
            }
            profile.displayName = ProfileValidator.normalizedName(profile.displayName)
            // Already named when the spirit was met.
            try move(to: profile.spiritMetAt == nil ? .assistantName : .goal)
        case .assistantName:
            guard isAssistantNameAcceptable else { return }
            profile.assistantName = AssistantName.clean(profile.assistantName)
            try move(to: .goal)
        case .goal:
            guard hasGoal, !isGoalTooLong else { return }
            applyGoalToProfile(confirmed: true)
            try move(to: .firstAction)
        case .firstAction:
            break
        }
    }

    /// "Skip" on the assistant name screen: the default name is kept (nothing stored).
    public func skipAssistantName() throws {
        profile.assistantName = nil
        try move(to: .goal)
    }

    /// Picks one of the suggested names.
    public func selectAssistantName(_ name: String) {
        profile.assistantName = name
    }

    /// "Skip, I'll see later" on the goal screen: no goal kept, default first action.
    public func skipGoal() throws {
        goalText = ""
        selectedSuggestionId = nil
        profile.clearWelcomeGoal()
        try move(to: .firstAction)
    }

    public func back() throws {
        guard var previous = step.previous else { return }
        if previous == .assistantName, profile.spiritMetAt != nil { previous = .introduction }
        if step == .firstAction { applyGoalToProfile(confirmed: false) }
        try move(to: previous)
    }

    /// Saves what was typed (call when the app goes to the background).
    public func saveProgress() throws {
        applyGoalToProfile(confirmed: false)
        profile.welcomeStepRaw = step.rawValue
        try store.save(profile)
    }

    /// Ends the welcome. With `addTask`, the first action is added as a task, not planned for a day
    /// (it shows in "Today" under the unplanned tasks). Returns that task.
    /// If saving fails, the welcome stays open and the call can be repeated without a duplicate task.
    @discardableResult
    public func finish(addTask: Bool) throws -> TaskItem? {
        if addTask, createdTask == nil {
            let action = firstAction
            createdTask = try taskStore.create(
                title: action.title[language], estimatedMinutes: action.minutes, plannedDate: nil)
        }
        applyGoalToProfile(confirmed: false)
        profile.displayName = ProfileValidator.normalizedName(profile.displayName)
        profile.welcomeStepRaw = nil
        profile.currentQuestionRaw = nil
        profile.completedAt = now()
        do {
            try store.save(profile)
        } catch {
            profile.completedAt = nil
            profile.welcomeStepRaw = step.rawValue
            throw error
        }
        return addTask ? createdTask : nil
    }

    // MARK: Private

    private func move(to newStep: OnboardingStep) throws {
        let previous = step
        step = newStep
        profile.welcomeStepRaw = newStep.rawValue
        do {
            try store.save(profile)
        } catch {
            step = previous
            profile.welcomeStepRaw = previous.rawValue
            throw error
        }
    }

    /// Copies the goal into the profile. The date is set when the goal is confirmed.
    private func applyGoalToProfile(confirmed: Bool) {
        let text = goalText.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        guard !text.isEmpty, !isGoalTooLong else {
            profile.clearWelcomeGoal()
            return
        }
        profile.welcomeGoalText = text
        profile.welcomeGoalSuggestionId = selectedSuggestionId
        if confirmed { profile.welcomeGoalDate = now() }
    }
}
