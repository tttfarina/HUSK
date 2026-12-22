import Foundation
import Observation
import OnboardingCore

/// A sentence ending offered to the person (a "suggestion" or "proposition" in the interface).
public struct CompletionChoice: Identifiable, Equatable, Sendable {
    public let id: String
    /// The end of the sentence, in the language of the app.
    public let text: String
    public let familyID: String
    public let familyLabel: String
}

/// A closed answer to a question (a family or an answer of the refinement tree).
public struct AnswerChoice: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
}

/// The refinement as the view shows it.
public struct RefinementPanel: Equatable, Sendable {
    /// The question to ask now, nil when the result is precise.
    public let question: String?
    /// The answers, "I don't know" last (its id is `unknownAnswerID`). Empty when there is no question.
    public let answers: [AnswerChoice]
    /// Questions answered so far, and the most the tree can ask.
    public let answered: Int
    public let total: Int
    /// The propositions found so far (up to 5), sharper after each answer.
    public let provisional: [CompletionChoice]
    /// Provisional results are shown from the first answer on.
    public var showsProvisional: Bool { answered >= 1 || question == nil }
    public let canGoBack: Bool
}

/// The closed question over families, or the manual list when nothing matched.
public struct FamilyPanel: Equatable, Sendable {
    public let options: [AnswerChoice]
}

/// Remembers the last choices so they rise slightly in the ranking, without locking the person in.
public struct RecentChoices: Equatable, Sendable {
    public static let capacity = CompletionConstants.recentIDsUsed
    public private(set) var ids: [String]

    public init(ids: [String] = []) {
        var seen = Set<String>()
        self.ids = Array(ids.filter { seen.insert($0).inserted }.prefix(Self.capacity))
    }

    /// Most recent first, no duplicate, at most 20.
    public mutating func record(_ id: String) {
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
        if ids.count > Self.capacity { ids.removeLast(ids.count - Self.capacity) }
    }
}

/// The state of the "I'd like to..." field helper: completions at each letter, the closed refinement of a vague idea,
/// the question over families, the manual choice. No UI, no network, no AI. Free text is always accepted: nothing here
/// blocks the person. All texts come from the banks.
@MainActor
@Observable
public final class CompletionAssistant {
    public enum Panel: Equatable, Sendable {
        /// Nothing to show (empty field, text already chosen, or nothing to propose yet).
        case none
        /// Up to 5 endings of the sentence.
        case suggestions
        /// "Is it rather about...": a closed question over families.
        case clarification
        /// A vague idea: closed questions with propositions that sharpen.
        case refinement
        /// Nothing matched: the list of families to pick from by hand.
        case manual
    }

    public let language: OnboardingLanguage
    public private(set) var panel: Panel = .none
    public private(set) var suggestions: [CompletionChoice] = []
    public private(set) var familyPanel: FamilyPanel?
    public private(set) var refinementPanel: RefinementPanel?
    /// The completion the person chose, while the text is still exactly that completion.
    public private(set) var selectedCompletionID: String?
    /// The family chosen by hand (clarification or manual list), until the text changes.
    public private(set) var chosenFamilyID: String?

    @ObservationIgnored private let bank: CompletionBank
    @ObservationIgnored private let ladder: DecisionLadder
    @ObservationIgnored private let refiner: Refiner
    @ObservationIgnored private var recents: RecentChoices
    @ObservationIgnored private let profile: () -> CompletionProfile?
    @ObservationIgnored private let hour: () -> Int?
    @ObservationIgnored private let onRecentsChanged: ([String]) -> Void
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var entryPointID: String?
    @ObservationIgnored private var answers: [String] = []
    @ObservationIgnored private var clarificationFamilies: [String] = []

    public init(
        completions: CompletionBank,
        refinement: RefinementBank,
        language: OnboardingLanguage,
        recentIDs: [String] = [],
        profile: @escaping () -> CompletionProfile? = { nil },
        hour: @escaping () -> Int? = { Calendar.current.component(.hour, from: Date()) },
        onRecentsChanged: @escaping ([String]) -> Void = { _ in }
    ) {
        let refiner = Refiner(bank: refinement, completions: completions)
        self.bank = completions
        self.refiner = refiner
        self.ladder = DecisionLadder(engine: CompletionEngine(bank: completions), refiner: refiner)
        self.language = language
        self.recents = RecentChoices(ids: recentIDs)
        self.profile = profile
        self.hour = hour
        self.onRecentsChanged = onRecentsChanged
    }

    // MARK: Read

    /// The family of the plan bank (PlanCore) that matches what the person chose, if any.
    /// Used to open the proposals of the plan journey directly.
    public var planFamilyID: String? {
        if let id = selectedCompletionID, let entry = bank.entry(id) { return bank.family(entry.family)?.planFamilyID }
        return chosenFamilyID.flatMap { bank.family($0)?.planFamilyID }
    }

    /// True while the closed refinement is on screen: "Continue" then uses the provisional result.
    public var isRefining: Bool { panel == .refinement }

    // MARK: Typing

    /// Call at each change of the field. Cheap: a few milliseconds on the whole bank.
    public func textChanged(_ newText: String) {
        let unchanged = CompletionText.fold(newText) == CompletionText.fold(text)
        text = newText
        // A chosen completion stays chosen while the text is still exactly that completion.
        if let id = selectedCompletionID, let entry = bank.entry(id) {
            if CompletionText.fold(newText) == CompletionText.fold(entry.text[language]) {
                clearPanels()
                return
            }
            selectedCompletionID = nil
        }
        // A family chosen by hand only holds for the text it was chosen for.
        if !unchanged { chosenFamilyID = nil }
        recompute()
    }

    /// Taps a proposition: returns the text to put in the field (still editable).
    @discardableResult
    public func choose(_ completionID: String) -> String? {
        guard let entry = bank.entry(completionID) else { return nil }
        selectedCompletionID = completionID
        chosenFamilyID = nil
        recents.record(completionID)
        onRecentsChanged(recents.ids)
        text = entry.text[language]
        clearPanels()
        return text
    }

    /// Taps a family in the closed question or in the manual list; the text is unchanged.
    /// "I don't know" (`unknownAnswerID`) takes the most likely family, the first option: no dead end.
    public func chooseFamily(_ familyID: String) {
        let id = familyID == unknownAnswerID ? clarificationFamilies.first : familyID
        guard let id, bank.family(id) != nil else { return }
        chosenFamilyID = id
        recompute()
    }

    // MARK: Refinement

    /// Answers the current question. An unknown id counts as "I don't know".
    public func answer(_ answerID: String) {
        guard panel == .refinement, let current = refinementPanel, current.question != nil else { return }
        answers.append(answerID)
        refreshRefinement()
    }

    public func answerUnknown() { answer(unknownAnswerID) }

    /// Goes back one question.
    public func undoLastAnswer() {
        guard panel == .refinement, !answers.isEmpty else { return }
        answers.removeLast()
        refreshRefinement()
    }

    /// "Continue" while the refinement is open, at any moment: takes the best proposition found so far
    /// (default answers for the questions not answered) and returns its text for the field.
    @discardableResult
    public func continueWithProvisional() -> String? {
        guard panel == .refinement, let first = refinementPanel?.provisional.first else { return nil }
        return choose(first.id)
    }

    // MARK: Private

    private func clearPanels() {
        panel = .none
        suggestions = []
        familyPanel = nil
        refinementPanel = nil
        entryPointID = nil
        answers = []
        clarificationFamilies = []
    }

    private func signals() -> RefinementSignals {
        RefinementSignals(profile: profile(), hour: hour(), recentFamilyIDs: recentFamilyIDs())
    }

    private func recentFamilyIDs() -> [String] {
        var seen = Set<String>()
        return recents.ids.compactMap { bank.entry($0)?.family }.filter { seen.insert($0).inserted }
    }

    private func recompute() {
        let input = LadderInput(
            text: text, profile: profile(), contextFamily: chosenFamilyID,
            recentIDs: recents.ids, recentFamilyIDs: recentFamilyIDs(), hour: hour())
        let decision = ladder.decideOffline(input)

        // The refinement is kept only for the same vague idea (more words typed do not lose the answers).
        var keepsRefinement = false
        defer {
            if !keepsRefinement {
                entryPointID = nil
                answers = []
                refinementPanel = nil
            }
        }
        suggestions = []
        familyPanel = nil
        clarificationFamilies = []

        switch decision {
        case .local(let found, _), .cache(let found), .selected(let found):
            suggestions = found.compactMap(choice(for:))
            panel = suggestions.isEmpty ? .none : .suggestions
        case .refinement(let id, _, _, _):
            if entryPointID != id {
                entryPointID = id
                answers = []
            }
            keepsRefinement = true
            panel = .refinement
            refreshRefinement()
        case .clarification(let families):
            clarificationFamilies = families
            familyPanel = FamilyPanel(options: families.compactMap(familyChoice(_:)) + [unknownChoice])
            panel = .clarification
        case .fallback(let reason, let families):
            if reason == .tooShort {
                panel = .none
            } else {
                familyPanel = FamilyPanel(options: families.compactMap(familyChoice(_:)))
                panel = .manual
            }
        case .invalid:
            panel = .none
        }
    }

    private func refreshRefinement() {
        guard let id = entryPointID,
              let result = refiner.refine(entryPointID: id, answers: answers, signals: signals()) else {
            refinementPanel = nil
            panel = .none
            return
        }
        // The answers kept are the ones actually followed (nothing after a leaf).
        answers = Array(answers.prefix(result.questionsAnswered))
        let question = result.nextQuestion.flatMap { refiner.bank.nodes[$0.nodeID] }
        var choices: [AnswerChoice] = []
        if let question {
            choices = question.answers.map { AnswerChoice(id: $0.id, label: $0.label[language]) }
            choices.append(unknownChoice)
        }
        refinementPanel = RefinementPanel(
            question: question?.question[language],
            answers: choices,
            answered: result.questionsAnswered,
            total: CompletionConstants.maxQuestions,
            provisional: result.provisional.completionIDs.compactMap { bank.entry($0) }.map(makeChoice),
            canGoBack: !answers.isEmpty)
        panel = .refinement
    }

    private var unknownChoice: AnswerChoice {
        AnswerChoice(id: unknownAnswerID, label: refiner.bank.unknownLabel[language])
    }

    private func familyChoice(_ id: String) -> AnswerChoice? {
        bank.family(id).map { AnswerChoice(id: $0.id, label: $0.label[language]) }
    }

    private func choice(for suggestion: CompletionSuggestion) -> CompletionChoice? {
        bank.entry(suggestion.id).map(makeChoice)
    }

    private func makeChoice(_ entry: CompletionEntry) -> CompletionChoice {
        CompletionChoice(
            id: entry.id, text: entry.text[language], familyID: entry.family,
            familyLabel: bank.family(entry.family)?.label[language] ?? "")
    }
}
