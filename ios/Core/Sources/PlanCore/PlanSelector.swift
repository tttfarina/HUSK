import Foundation

// The selector chooses, it never invents. Inputs and outputs are bank identifiers only.
// The local selector below works by rules. Later, an AI selector can implement the same protocol
// (same inputs, same outputs); `GuardedPlanSelector` then rejects any answer that does not validate
// and falls back to the local rules, so the journey is identical with or without AI.

public enum PlanSelectionLimits {
    public static let minProposals = 3
    public static let maxProposals = 6
    public static let maxQuestionsPerProposal = 6
}

public struct ProposalRequest: Sendable {
    public var goalText: String
    /// Id of the suggestion picked in the welcome (OnboardingCore catalogue), when there is one.
    public var goalSuggestionID: String?
    /// The family chosen by the person when the goal was not recognised.
    public var forcedFamilyID: String?

    public init(goalText: String, goalSuggestionID: String? = nil, forcedFamilyID: String? = nil) {
        self.goalText = goalText
        self.goalSuggestionID = goalSuggestionID
        self.forcedFamilyID = forcedFamilyID
    }
}

public struct ProposalSelection: Equatable, Sendable {
    /// Nil = goal not recognised: no proposal, the person chooses a domain.
    public var familyID: String?
    /// Ranked, 3 to 6 ids of the family.
    public var proposalIDs: [String]

    public init(familyID: String?, proposalIDs: [String]) {
        self.familyID = familyID
        self.proposalIDs = proposalIDs
    }
}

public struct QuestionRequest: Sendable {
    public var familyID: String
    public var proposalID: String
    public var answers: PlanAnswers
    public var today: CalendarDay

    public init(familyID: String, proposalID: String, answers: PlanAnswers, today: CalendarDay) {
        self.familyID = familyID
        self.proposalID = proposalID
        self.answers = answers
        self.today = today
    }
}

public struct QuestionChoice: Equatable, Sendable {
    public var questionID: String
    /// A default proposed by the selector, inside the bounds of the question. Nil = use the local default.
    public var suggestedDefault: AnswerValue?

    public init(questionID: String, suggestedDefault: AnswerValue? = nil) {
        self.questionID = questionID
        self.suggestedDefault = suggestedDefault
    }
}

public struct QuestionSelection: Equatable, Sendable {
    /// In the order to ask, 6 at most.
    public var choices: [QuestionChoice]

    public init(choices: [QuestionChoice]) {
        self.choices = choices
    }
}

public struct TemplateRequest: Sendable {
    public var familyID: String
    public var proposalIDs: [String]
    public var answers: PlanAnswers
    public var today: CalendarDay

    public init(familyID: String, proposalIDs: [String], answers: PlanAnswers, today: CalendarDay) {
        self.familyID = familyID
        self.proposalIDs = proposalIDs
        self.answers = answers
        self.today = today
    }
}

public protocol PlanSelector: Sendable {
    func selectProposals(_ request: ProposalRequest, bank: Bank) async -> ProposalSelection
    func selectQuestions(_ request: QuestionRequest, bank: Bank) async -> QuestionSelection
    /// An id of `family.templates`, or nil to let the app decide.
    func selectTemplate(_ request: TemplateRequest, bank: Bank) async -> String?
}

// MARK: - Validation

/// Checks what a selector returned. Anything that is not an existing id, or is out of bounds,
/// makes the whole answer invalid.
public enum SelectionValidator {
    public static func isValid(_ selection: ProposalSelection, bank: Bank) -> Bool {
        guard let familyID = selection.familyID else { return selection.proposalIDs.isEmpty }
        guard let family = bank.family(familyID) else { return false }
        let ids = selection.proposalIDs
        guard (PlanSelectionLimits.minProposals...PlanSelectionLimits.maxProposals).contains(ids.count),
              Set(ids).count == ids.count else { return false }
        return ids.allSatisfy { family.proposal($0) != nil }
    }

    public static func isValid(_ selection: QuestionSelection, request: QuestionRequest, bank: Bank) -> Bool {
        guard let proposal = bank.family(request.familyID)?.proposal(request.proposalID) else { return false }
        let ids = selection.choices.map(\.questionID)
        guard ids.count <= PlanSelectionLimits.maxQuestionsPerProposal, Set(ids).count == ids.count else { return false }
        for choice in selection.choices {
            guard proposal.questionIDs.contains(choice.questionID), let question = bank.question(choice.questionID) else {
                return false
            }
            if let value = choice.suggestedDefault {
                guard question.aiDefaultAllowed, question.accepts(value) else { return false }
            }
        }
        return true
    }

    public static func isValid(template id: String?, request: TemplateRequest, bank: Bank) -> Bool {
        guard let id else { return true }
        return bank.family(request.familyID)?.templates.contains { $0.id == id } ?? false
    }
}

/// Asks `primary` (an AI, later) and falls back to `fallback` (the local rules) for any invalid answer.
/// Never throws, never shows an error: the person sees the same journey.
public struct GuardedPlanSelector: PlanSelector {
    private let primary: any PlanSelector
    private let fallback: any PlanSelector

    public init(primary: any PlanSelector, fallback: any PlanSelector = LocalPlanSelector()) {
        self.primary = primary
        self.fallback = fallback
    }

    public func selectProposals(_ request: ProposalRequest, bank: Bank) async -> ProposalSelection {
        let answer = await primary.selectProposals(request, bank: bank)
        if SelectionValidator.isValid(answer, bank: bank) { return answer }
        return await fallback.selectProposals(request, bank: bank)
    }

    public func selectQuestions(_ request: QuestionRequest, bank: Bank) async -> QuestionSelection {
        let answer = await primary.selectQuestions(request, bank: bank)
        if SelectionValidator.isValid(answer, request: request, bank: bank) { return answer }
        return await fallback.selectQuestions(request, bank: bank)
    }

    public func selectTemplate(_ request: TemplateRequest, bank: Bank) async -> String? {
        let answer = await primary.selectTemplate(request, bank: bank)
        if SelectionValidator.isValid(template: answer, request: request, bank: bank) { return answer }
        return await fallback.selectTemplate(request, bank: bank)
    }
}
