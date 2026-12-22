import Foundation
import Observation
import OnboardingCore
import PlannerCore
import ProfileCore
import TaskCore

/// What the profile already tells the plan: wake-up time and bedtime. Such questions are not asked.
public enum ProfileFacts {
    public static func answers(from profile: Profile) -> [String: AnswerValue] {
        var result: [String: AnswerValue] = [:]
        if let wake = profile.wake { result["q.wake_time"] = .time(wake.hour * 60 + wake.minute) }
        if let sleep = profile.sleep { result["q.bedtime"] = .time(sleep.hour * 60 + sleep.minute) }
        return result
    }
}

public struct QuestionPrompt: Identifiable, Equatable, Sendable {
    public let question: Question
    /// A default proposed by the selector (never by the local one). Nil = the local default.
    public let suggestedDefault: AnswerValue?

    public var id: String { question.id }
}

/// Everything needed to come back to the journey after an interruption. Stays on the device.
public struct JourneySnapshot: Codable, Equatable, Sendable {
    public var goalText: String
    public var goalSuggestionID: String?
    public var familyID: String?
    public var offeredProposalIDs: [String]
    public var selectedProposalIDs: [String]
    public var answers: PlanAnswers
    public var phase: PlanJourneyModel.Phase
    public var queue: [String]
    public var queueIndex: Int
    public var promptIndex: Int
    /// Questions of the current proposal, so they come back the same even though some are answered now.
    public var promptQuestionIDs: [String]
    public var adjustments: PlanAdjustments
    public var edits: ProgramEdits
}

/// The journey from a goal to a plan: proposals, then questions one proposal at a time, then the preview.
/// No UI code, no network. Chosen content comes from the bank through the selector; nothing is written
/// to the planner until `validate()`.
@MainActor
@Observable
public final class PlanJourneyModel {
    public enum Phase: String, Codable, Sendable {
        case proposals
        case questions
        case preview
        case finished
    }

    // MARK: State read by the views

    public let goalText: String
    public private(set) var phase: Phase = .proposals
    public private(set) var familyID: String?
    /// The proposals shown, ranked (3 to 6). Empty while loading or when the goal was not recognised.
    public private(set) var offered: [Proposal] = []
    public private(set) var selectedIDs: [String] = []
    public private(set) var isLoading = false
    public private(set) var hasLoadedProposals = false
    public private(set) var answers: PlanAnswers
    public private(set) var prompts: [QuestionPrompt] = []
    public private(set) var promptIndex = 0
    public private(set) var queue: [String] = []
    public private(set) var queueIndex = 0
    public private(set) var adjustments = PlanAdjustments.none
    public private(set) var preview: PlanPreview?
    public private(set) var templateID: String?
    public private(set) var createdPlan: PlanRecord?
    public var saveFailed = false

    public let bank: Bank
    public let language: OnboardingLanguage
    public let goalSuggestionID: String?
    /// A plan family already found before the journey (for example by the completion of the goal sentence).
    /// Used when the proposals are first loaded; ignored if it is not in the bank. The person can still change domain.
    public let preferredFamilyID: String?

    @ObservationIgnored private let selector: any PlanSelector
    @ObservationIgnored private let store: PlanStore
    @ObservationIgnored private var draft: PlanDraft?
    @ObservationIgnored private let profileFacts: [String: AnswerValue]
    /// Questions already chosen for a proposal, kept so "Back" shows them again (answered ones included).
    @ObservationIgnored private var promptCache: [String: [QuestionPrompt]] = [:]

    public init(
        bank: Bank,
        selector: any PlanSelector,
        store: PlanStore,
        goalText: String,
        goalSuggestionID: String? = nil,
        preferredFamilyID: String? = nil,
        profileFacts: [String: AnswerValue] = [:],
        language: OnboardingLanguage
    ) {
        self.bank = bank
        self.selector = selector
        self.store = store
        self.goalText = goalText
        self.goalSuggestionID = goalSuggestionID
        self.language = language
        self.preferredFamilyID = preferredFamilyID
        var known: [String: AnswerValue] = [:]
        for (id, value) in profileFacts {
            if let question = bank.question(id), let valid = question.normalized(value) { known[id] = valid }
        }
        self.profileFacts = known
        self.answers = PlanAnswers(values: known, skipped: [], known: Set(known.keys))
    }

    // MARK: Derived

    public var today: CalendarDay { store.today }
    public var family: Family? { familyID.flatMap(bank.family) }
    /// True when the goal was not recognised and the person has to pick a domain.
    public var needsDomainChoice: Bool { hasLoadedProposals && familyID == nil }
    public var showsHealthNotice: Bool { family?.healthNotice ?? false }
    public var canContinueFromProposals: Bool { !selectedIDs.isEmpty }

    public var currentProposal: Proposal? {
        guard queue.indices.contains(queueIndex) else { return nil }
        return family?.proposal(queue[queueIndex])
    }

    public var currentPrompt: QuestionPrompt? {
        prompts.indices.contains(promptIndex) ? prompts[promptIndex] : nil
    }

    /// Position among all the questions of the chosen proposals asked so far, for a discreet "2 / 5".
    public var proposalStep: (current: Int, total: Int) { (min(queueIndex + 1, max(queue.count, 1)), max(queue.count, 1)) }

    public var canMakeLighter: Bool { adjustments.lighter < PlanAdjustments.maxLighter }
    public var canAddSessions: Bool { adjustments.extraSessions < PlanAdjustments.maxExtraSessions }
    public var canValidate: Bool { !(preview?.isEmpty ?? true) }

    // MARK: 1. Proposals

    /// Asks the selector for proposals. Safe to call again (for example after choosing a domain).
    public func loadProposals(forcedFamilyID: String? = nil) async {
        isLoading = true
        let selection = await selector.selectProposals(
            ProposalRequest(
                goalText: goalText, goalSuggestionID: goalSuggestionID,
                forcedFamilyID: forcedFamilyID ?? preferredFamilyID),
            bank: bank)
        familyID = selection.familyID
        let family = selection.familyID.flatMap(bank.family)
        offered = selection.proposalIDs.compactMap { family?.proposal($0) }
        selectedIDs = selectedIDs.filter { id in offered.contains { $0.id == id } }
        hasLoadedProposals = true
        isLoading = false
    }

    public func chooseDomain(_ familyID: String) async {
        promptCache = [:]
        await loadProposals(forcedFamilyID: familyID)
    }

    public func isSelected(_ id: String) -> Bool { selectedIDs.contains(id) }

    /// Nothing is checked at the start.
    public func toggle(_ id: String) {
        guard offered.contains(where: { $0.id == id }) else { return }
        if let index = selectedIDs.firstIndex(of: id) { selectedIDs.remove(at: index) } else { selectedIDs.append(id) }
    }

    /// "Continue" on the proposals: details are asked one proposal at a time, in the order of the bank.
    public func confirmProposals() async {
        guard !selectedIDs.isEmpty else { return }
        queue = offered.map(\.id).filter { selectedIDs.contains($0) }
        queueIndex = 0
        phase = .questions
        await loadPrompts()
        await skipEmptyProposals()
    }

    // MARK: 2. Questions

    /// The value shown for a question: what was answered, else the selector's default, else the local default.
    public func value(for prompt: QuestionPrompt) -> AnswerValue? {
        if let answered = answers.values[prompt.question.id] { return answered }
        if let suggested = prompt.suggestedDefault { return suggested }
        return LocalDefaults.value(
            for: prompt.question, familyID: familyID ?? "", answers: normalizedAnswers(), today: today)
    }

    public func setAnswer(_ value: AnswerValue, for questionID: String) {
        guard let question = bank.question(questionID), let valid = question.normalized(value) else { return }
        answers.values[questionID] = valid
        answers.skipped.remove(questionID)
    }

    /// Clears an optional answer (for example "no target date").
    public func clearAnswer(for questionID: String) {
        answers.values[questionID] = nil
    }

    /// "Continue": keeps the value shown, then goes to the next question, proposal, or the preview.
    public func advance() async {
        if let prompt = currentPrompt, answers.values[prompt.id] == nil, let shown = value(for: prompt) {
            answers.values[prompt.id] = shown
        }
        await next()
    }

    /// "Skip this question": the default is used and the question is not asked again.
    public func skipCurrentQuestion() async {
        if let prompt = currentPrompt {
            answers.values[prompt.id] = nil
            answers.skipped.insert(prompt.id)
        }
        await next()
    }

    public func goBack() async {
        switch phase {
        case .proposals, .finished:
            return
        case .questions:
            if promptIndex > 0 {
                promptIndex -= 1
            } else if !(await showLastPrompt(startingAt: queueIndex - 1)) {
                phase = .proposals
            }
        case .preview:
            phase = .questions
            if !(await showLastPrompt(startingAt: queue.count - 1)) { phase = .proposals }
        }
    }

    /// Shows the last question of the closest proposal, from `index` backwards, that has one.
    private func showLastPrompt(startingAt index: Int) async -> Bool {
        var current = index
        while current >= 0 {
            queueIndex = current
            await loadPrompts()
            if !prompts.isEmpty {
                promptIndex = prompts.count - 1
                return true
            }
            current -= 1
        }
        return false
    }

    private func next() async {
        if promptIndex + 1 < prompts.count {
            promptIndex += 1
            return
        }
        queueIndex += 1
        if queueIndex < queue.count {
            await loadPrompts()
            await skipEmptyProposals()
        } else {
            queueIndex = max(queue.count - 1, 0)
            await buildPreview()
        }
    }

    /// A proposal whose questions are all settled already has nothing to ask.
    private func skipEmptyProposals() async {
        while prompts.isEmpty && phase == .questions {
            queueIndex += 1
            if queueIndex < queue.count {
                await loadPrompts()
            } else {
                queueIndex = max(queue.count - 1, 0)
                await buildPreview()
            }
        }
    }

    private func loadPrompts() async {
        promptIndex = 0
        guard let familyID, queue.indices.contains(queueIndex) else {
            prompts = []
            return
        }
        let proposalID = queue[queueIndex]
        if let cached = promptCache[proposalID] {
            prompts = cached
            return
        }
        let selection = await selector.selectQuestions(
            QuestionRequest(familyID: familyID, proposalID: proposalID, answers: answers, today: today),
            bank: bank)
        prompts = selection.choices.compactMap { choice in
            bank.question(choice.questionID).map { QuestionPrompt(question: $0, suggestedDefault: choice.suggestedDefault) }
        }
        promptCache[proposalID] = prompts
    }

    private func normalizedAnswers() -> [String: AnswerValue] {
        var result: [String: AnswerValue] = [:]
        for (id, value) in answers.values {
            if let question = bank.question(id), let valid = question.normalized(value) { result[id] = valid }
        }
        return result
    }

    // MARK: 3. Preview

    /// Generates the program and places it. Nothing is written to the planner.
    public func buildPreview() async {
        guard let familyID else {
            phase = .proposals
            return
        }
        templateID = await selector.selectTemplate(
            TemplateRequest(familyID: familyID, proposalIDs: orderedSelection(), answers: answers, today: today),
            bank: bank)
        draft = PlanDraft(input: input(familyID: familyID))
        phase = .preview
        refreshPreview()
    }

    private func orderedSelection() -> [String] {
        (family?.proposals.map(\.id) ?? []).filter { selectedIDs.contains($0) }
    }

    private func input(familyID: String) -> ProgramInput {
        ProgramInput(
            bank: bank, familyID: familyID, proposalIDs: orderedSelection(), answers: answers,
            today: today, templateID: templateID, adjustments: adjustments)
    }

    private func refreshPreview() {
        guard var current = draft else { return }
        if let familyID { current.input = input(familyID: familyID) }
        draft = current
        let startDay = current.editedProgram().startDay
        let span = ProgramGenerator.maxWeeks * 7 + 14
        let existing = (try? store.existingBlocks(from: startDay, days: span)) ?? [:]
        preview = current.preview(existing: existing, dayBounds: dayBounds())
    }

    private func dayBounds() -> ClockWindow {
        var lower = TimelineRange.default.startMinute
        var upper = TimelineRange.default.endMinute
        if case .time(let wake)? = profileFacts["q.wake_time"] { lower = wake }
        if case .time(let bed)? = profileFacts["q.bedtime"], bed >= lower + 120 { upper = bed }
        return ClockWindow(start: lower, end: upper)
    }

    public func makeLighter() {
        guard canMakeLighter else { return }
        adjustments = PlanAdjustments(lighter: adjustments.lighter + 1, extraSessions: adjustments.extraSessions)
        refreshPreview()
    }

    public func addSessions() {
        guard canAddSessions else { return }
        adjustments = PlanAdjustments(lighter: adjustments.lighter, extraSessions: adjustments.extraSessions + 1)
        refreshPreview()
    }

    public func removeOccurrence(key: String) {
        draft?.remove(key: key)
        refreshPreview()
    }

    @discardableResult
    public func moveOccurrence(key: String, to day: CalendarDay) -> MoveCheck {
        guard draft != nil else { return .unknownOccurrence }
        let result = draft?.move(key: key, to: day) ?? .unknownOccurrence
        if result == .allowed { refreshPreview() }
        return result
    }

    /// Takes the suggested other date for a block that did not fit.
    @discardableResult
    public func acceptSuggestion(for key: String) -> MoveCheck {
        guard let item = preview?.unplaced.first(where: { $0.occurrence.key == key }), let day = item.suggestedDay else {
            return .unknownOccurrence
        }
        return moveOccurrence(key: key, to: day)
    }

    // MARK: 4. Validation

    /// Creates the plan and its blocks in the planner. Sets `saveFailed` and rethrows if saving fails:
    /// the journey stays on the preview and can be validated again.
    @discardableResult
    public func validate() throws -> PlanRecord {
        if let createdPlan { return createdPlan }   // never two plans from one journey
        guard let familyID, let preview else { throw PlanError.nothingToPlan }
        do {
            let record = try store.commit(
                goalText: goalText, familyID: familyID, proposalIDs: orderedSelection(), answers: answers,
                templateID: templateID, bankVersion: bank.version, preview: preview, language: language)
            createdPlan = record
            phase = .finished
            return record
        } catch {
            saveFailed = true
            throw error
        }
    }

    /// "Another idea": a free text kept as a simple task, not planned.
    @discardableResult
    public func addOtherIdea(_ text: String) throws -> TaskItem {
        try store.taskStore.create(title: TaskValidation.collapsingWhitespace(text), plannedDate: nil)
    }

    // MARK: Resume

    public var snapshot: JourneySnapshot {
        JourneySnapshot(
            goalText: goalText, goalSuggestionID: goalSuggestionID, familyID: familyID,
            offeredProposalIDs: offered.map(\.id), selectedProposalIDs: selectedIDs, answers: answers,
            phase: phase, queue: queue, queueIndex: queueIndex, promptIndex: promptIndex,
            promptQuestionIDs: prompts.map(\.id), adjustments: adjustments, edits: draft?.edits ?? ProgramEdits())
    }

    /// Puts a saved journey back. The questions of the current proposal are asked again to the selector
    /// (a local answer is the same as before). A snapshot that does not match the bank is ignored.
    public func restore(_ saved: JourneySnapshot) async {
        guard saved.goalText == goalText, let id = saved.familyID, let family = bank.family(id) else { return }
        let offeredProposals = saved.offeredProposalIDs.compactMap { family.proposal($0) }
        guard offeredProposals.count == saved.offeredProposalIDs.count else { return }
        familyID = id
        offered = offeredProposals
        selectedIDs = saved.selectedProposalIDs.filter { selected in offeredProposals.contains { $0.id == selected } }
        hasLoadedProposals = true
        answers = saved.answers
        adjustments = saved.adjustments
        queue = saved.queue.filter { family.proposal($0) != nil }
        queueIndex = min(saved.queueIndex, max(queue.count - 1, 0))
        switch saved.phase {
        case .proposals, .finished:
            phase = .proposals
        case .questions:
            phase = .questions
            if queue.indices.contains(queueIndex) {
                let restored = saved.promptQuestionIDs.compactMap { id in
                    bank.question(id).map { QuestionPrompt(question: $0, suggestedDefault: nil) }
                }
                promptCache[queue[queueIndex]] = restored
            }
            await loadPrompts()
            promptIndex = min(saved.promptIndex, max(prompts.count - 1, 0))
        case .preview:
            await buildPreview()
            if var current = draft {
                current.edits = saved.edits
                draft = current
                refreshPreview()
            }
        }
    }
}
