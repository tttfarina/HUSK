import Foundation

enum TextTokens {
    /// Lowercase words without accents. Punctuation and emoji separate words.
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var result: [String] = []
        var current = ""
        for character in folded {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

/// Which family of goals a sentence belongs to, by keywords. The banks do not carry keywords yet,
/// so they live here, in both languages, keyed by family id. A family id that is not listed is simply
/// never recognised by words (the person can still choose it by hand).
enum FamilyRecognizer {
    static let keywords: [String: Set<String>] = [
        "sport_endurance": [
            "marathon", "semi", "trail", "course", "courir", "running", "run", "race", "sport", "sports",
            "entrainement", "entrainements", "entrainer", "training", "endurance", "velo", "cycling", "bike",
            "natation", "nager", "swim", "triathlon", "musculation", "fitness", "gym", "forme", "marche", "walk",
            "randonnee", "hike", "footing", "jogging", "jog", "exercice", "exercise", "workout", "bouger",
            "cardio", "5km", "10km", "5k", "10k"
        ],
        "study_exam": [
            "examen", "examens", "exam", "exams", "concours", "partiel", "partiels", "reviser", "revision",
            "revisions", "etudier", "etudes", "etude", "study", "studying", "bac", "diplome", "test", "controle",
            "memoire", "these", "thesis", "devoirs", "homework"
        ],
        "routine_morning": [
            "matin", "matinee", "morning", "reveil", "lever", "wake", "routine", "habitude", "habitudes", "habit",
            "habits", "dormir", "sommeil", "sleep", "coucher", "bedtime", "soir", "evening", "soiree"
        ],
        "home_cleaning": [
            "menage", "nettoyer", "nettoyage", "ranger", "rangement", "maison", "appartement", "desencombrer",
            "desencombrement", "trier", "tri", "clean", "cleaning", "tidy", "declutter", "housework", "house",
            "home", "lessive", "vaisselle", "corvees", "chores", "piece", "pieces", "garage", "cave"
        ]
    ]

    /// Welcome suggestions (OnboardingCore catalogue ids) that point straight to a family.
    static let suggestionFamily: [String: String] = [
        "sport": "sport_endurance",
        "exam_prep": "study_exam",
        "housework": "home_cleaning",
        "declutter": "home_cleaning",
        "morning_routine": "routine_morning",
        "evening_routine": "routine_morning",
        "sleep": "routine_morning",
        "habits": "routine_morning"
    ]

    static func family(suggestionID: String?, text: String, bank: Bank) -> String? {
        if let id = suggestionID, let familyID = suggestionFamily[id], bank.family(familyID) != nil { return familyID }
        let words = Set(TextTokens.words(text))
        guard !words.isEmpty else { return nil }
        var best: (id: String, score: Int)?
        for family in bank.families {   // bank order breaks ties
            let score = words.intersection(keywords[family.id] ?? []).count
            if score > 0, score > (best?.score ?? 0) { best = (family.id, score) }
        }
        return best?.id
    }
}

/// The selector that works without network and without AI. Same input, same output.
public struct LocalPlanSelector: PlanSelector {
    public init() {}

    /// Words of a goal that point to an event with a date: registration and a target date matter more.
    static let eventWords: Set<String> = [
        "marathon", "semi", "trail", "triathlon", "race", "course", "examen", "examens", "exam", "exams",
        "concours", "partiel", "bac", "competition", "evenement", "event"
    ]

    public func selectProposals(_ request: ProposalRequest, bank: Bank) async -> ProposalSelection {
        let familyID: String?
        if let forced = request.forcedFamilyID, bank.family(forced) != nil {
            familyID = forced
        } else {
            familyID = FamilyRecognizer.family(suggestionID: request.goalSuggestionID, text: request.goalText, bank: bank)
        }
        guard let familyID, let family = bank.family(familyID) else {
            return ProposalSelection(familyID: nil, proposalIDs: [])
        }
        return ProposalSelection(familyID: familyID, proposalIDs: Self.rankedProposals(goal: request.goalText, family: family))
    }

    /// Bank order, lifted by words of the goal found in a label (and by registration for an event),
    /// then varied: one proposal of each kind before a second of the same kind. 3 to 6 ids, in bank order.
    static func rankedProposals(goal: String, family: Family) -> [String] {
        let goalWords = TextTokens.words(goal).filter { $0.count >= 4 }
        let isEvent = !Set(TextTokens.words(goal)).isDisjoint(with: eventWords)
        struct Scored {
            let proposal: Proposal
            let index: Int
            let score: Double
        }
        let scored: [Scored] = family.proposals.enumerated().map { index, proposal in
            let labelWords = Set(TextTokens.words(proposal.label.fr + " " + proposal.label.en))
            var score = -Double(index)
            score += 3 * Double(goalWords.filter { labelWords.contains($0) }.count)
            if isEvent, proposal.questionIDs.contains("q.registration_status") { score += 10 }
            return Scored(proposal: proposal, index: index, score: score)
        }
        let ordered = scored.sorted { a, b in
            a.score != b.score ? a.score > b.score : a.index < b.index
        }

        var groupOrder = ProposalRecipes.groupPriority.filter { group in
            ordered.contains { ProposalRecipes.group(of: $0.proposal.id) == group }
        }
        for item in ordered {
            let group = ProposalRecipes.group(of: item.proposal.id)
            if !groupOrder.contains(group) { groupOrder.append(group) }
        }

        var picked: [Scored] = []
        for group in groupOrder where picked.count < PlanSelectionLimits.maxProposals {
            if let first = ordered.first(where: { ProposalRecipes.group(of: $0.proposal.id) == group }) {
                picked.append(first)
            }
        }
        for item in ordered where picked.count < PlanSelectionLimits.maxProposals {
            if !picked.contains(where: { $0.proposal.id == item.proposal.id }) { picked.append(item) }
        }
        return picked.sorted { $0.index < $1.index }.map(\.proposal.id)
    }

    public func selectQuestions(_ request: QuestionRequest, bank: Bank) async -> QuestionSelection {
        guard let proposal = bank.family(request.familyID)?.proposal(request.proposalID) else {
            return QuestionSelection(choices: [])
        }
        var ids: [String] = []
        for id in proposal.questionIDs {
            // Not asked again: already answered, skipped, or known from the profile.
            // Exception: for a gradual wake-up shift the wanted time is a new answer, whatever the profile says.
            let alwaysAsked = proposal.id == "p.routine.gradual" && id == "q.wake_time"
            if request.answers.isSettled(id) && !(alwaysAsked && request.answers.values[id] == nil) { continue }
            ids.append(id)
            if ids.count == PlanSelectionLimits.maxQuestionsPerProposal { break }
        }
        return QuestionSelection(choices: ids.map { QuestionChoice(questionID: $0) })
    }

    public func selectTemplate(_ request: TemplateRequest, bank: Bank) async -> String? {
        guard let family = bank.family(request.familyID), let first = family.templates.first else { return nil }
        let hasTarget: Bool
        if case .day? = request.answers.values["q.target_date"] { hasTarget = true } else { hasTarget = false }
        var wanted: String?
        switch request.familyID {
        case "sport_endurance":
            var level = 2
            if case .number(let value)? = request.answers.values["q.level"] { level = Int(value.rounded()) }
            wanted = level <= 2
                ? "t.sport.gentle_restart"
                : (hasTarget ? "t.sport.progressive_endurance" : "t.sport.simple_weekly")
        case "study_exam":
            wanted = hasTarget ? "t.study.revision_countdown" : "t.study.steady_weekly"
        default:
            wanted = nil
        }
        if let wanted, family.templates.contains(where: { $0.id == wanted }) { return wanted }
        return first.id
    }
}
