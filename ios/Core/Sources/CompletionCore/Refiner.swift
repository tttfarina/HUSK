import Foundation

/// What the choice of a default answer may rely on. Closed values only.
public struct RefinementSignals: Equatable, Sendable {
    public var situation: [String]?
    public var difficulties: [String]?
    public var energyPeak: String?
    public var childrenCount: String?
    /// Local hour, 0...23.
    public var hour: Int?
    /// Families of recently chosen completions.
    public var recentFamilyIDs: [String]

    public init(
        situation: [String]? = nil, difficulties: [String]? = nil, energyPeak: String? = nil,
        childrenCount: String? = nil, hour: Int? = nil, recentFamilyIDs: [String] = []
    ) {
        self.situation = situation
        self.difficulties = difficulties
        self.energyPeak = energyPeak
        self.childrenCount = childrenCount
        self.hour = hour
        self.recentFamilyIDs = recentFamilyIDs
    }

    public init(profile: CompletionProfile?, hour: Int?, recentFamilyIDs: [String] = []) {
        self.init(
            situation: profile?.situation, difficulties: profile?.difficulties, energyPeak: profile?.energyPeak,
            childrenCount: profile?.childrenCount, hour: hour, recentFamilyIDs: recentFamilyIDs)
    }
}

/// A precise result: a family and a sub-theme, with the propositions (the completions) it leads to.
public struct RefinementLeafResult: Equatable, Sendable {
    public let family: String
    public let subtheme: String
    /// 3 to 5 completions of the sub-theme, most popular first.
    public let completionIDs: [String]
    /// Proposals of the plan bank, in order of appearance (empty when the family has no plan bank).
    public let planProposalIDs: [String]
    public let planFamilyID: String?
}

public struct RefinementStep: Equatable, Sendable {
    public let nodeID: String
    /// The answer actually followed.
    public let answerID: String
    /// True for "I don't know", a skipped question or an invalid id.
    public let defaulted: Bool
}

public struct RefinementQuestion: Equatable, Sendable {
    public let nodeID: String
    public let answerIDs: [String]
}

public struct RefinementResult: Equatable, Sendable {
    public let entryPointID: String
    public let steps: [RefinementStep]
    /// Questions answered so far (at most 3).
    public let questionsAnswered: Int
    /// The next question, or nil when the result is precise.
    public let nextQuestion: RefinementQuestion?
    /// Always present, from 0 answers: follows the default answers down to a leaf. Sharper after each answer.
    public let provisional: RefinementLeafResult
    public let isComplete: Bool
}

public struct EntryPointMatch: Equatable, Sendable {
    public let entryPoint: RefinementEntryPoint
    /// Words of the matched phrase.
    public let size: Int
    /// Words of the query that are not part of the phrase.
    public let extra: Int
}

/// Closed refinement: from a vague word to a precise result in at most 3 questions, never a dead end.
/// Reference: backend/src/completion/refine.ts.
public struct Refiner: Sendable {
    public let bank: RefinementBank
    public let completions: CompletionBank

    public init(bank: RefinementBank, completions: CompletionBank) {
        self.bank = bank
        self.completions = completions
    }

    // MARK: Entry point

    /// The vague phrase found in the query: every word of one of its phrases must be in the query (equal, or one typo
    /// for words of 5+ letters), with at most 3 extra words. Longest phrase wins, then fewest extra words, then file order.
    public func matchEntryPoint(_ queryTokens: [String]) -> EntryPointMatch? {
        let C = CompletionConstants.self
        if queryTokens.isEmpty { return nil }
        var best: EntryPointMatch?
        for entryPoint in bank.entryPoints {
            for phrase in entryPoint.phraseTokens {
                let allFound = phrase.allSatisfy { p in
                    queryTokens.contains { q in
                        q == p || (p.utf8.count >= C.fuzzyMinLength && q.utf8.count >= C.fuzzyMinLength
                                   && CompletionText.editDistance(q, p, max: 1) <= 1)
                    }
                }
                if !allFound { continue }
                let extra = queryTokens.count - phrase.count
                if extra > C.maxExtraTokens { continue }
                let candidate = EntryPointMatch(entryPoint: entryPoint, size: phrase.count, extra: extra)
                if let current = best {
                    if candidate.size > current.size || (candidate.size == current.size && candidate.extra < current.extra) {
                        best = candidate
                    }
                } else {
                    best = candidate
                }
            }
        }
        return best
    }

    // MARK: Default answer

    /// morning 5-10, afternoon 11-17, evening 18-22, night 23-4. An invalid hour gives no bucket.
    static func timeBucket(_ hour: Int?) -> String? {
        guard let hour, (0...23).contains(hour) else { return nil }
        switch hour {
        case 5...10: return "morning"
        case 11...17: return "afternoon"
        case 18...22: return "evening"
        default: return "night"
        }
    }

    private func affinityPoints(_ affinity: RefinementAffinity?, _ signals: RefinementSignals) -> Int {
        guard let a = affinity else { return 0 }
        let points = CompletionConstants.signalPoints
        var total = 0
        if let wanted = a.situation, let have = signals.situation, have.contains(where: wanted.contains) { total += points }
        if let wanted = a.difficulties, let have = signals.difficulties, have.contains(where: wanted.contains) { total += points }
        if let wanted = a.energyPeak, let energy = signals.energyPeak, wanted.contains(energy) { total += points }
        if let wanted = a.timeBucket, let bucket = Self.timeBucket(signals.hour), wanted.contains(bucket) { total += points }
        if a.hasChildren, let count = signals.childrenCount, count != "0" { total += points }
        return total
    }

    /// Index of the default answer: 1000 per matching profile field + 10 x prior + 500 when the answer leads to a
    /// recently chosen family. Ties: the first answer of the file.
    public func defaultAnswerIndex(node: RefinementNode, signals: RefinementSignals) -> Int {
        let C = CompletionConstants.self
        let recent = Set(signals.recentFamilyIDs)
        var best = -1
        var bestScore = -1
        for (i, answer) in node.answers.enumerated() {
            var score = affinityPoints(answer.affinity, signals) + answer.prior * C.priorFactor
            if let families = bank.reachable["\(node.id)/\(answer.id)"], !families.isDisjoint(with: recent) {
                score += C.recentFamilyPoints
            }
            if score > bestScore {
                bestScore = score
                best = i
            }
        }
        return best
    }

    // MARK: Result

    /// The 5 most popular completions of a sub-theme and the plan proposals they imply.
    public func resolveLeaf(family: String, subtheme: String) -> RefinementLeafResult {
        let entries = completions.entries
            .filter { $0.family == family && $0.subtheme == subtheme }
            .sorted { a, b in
                if a.popularity != b.popularity { return a.popularity > b.popularity }
                return a.id.utf8.lexicographicallyPrecedes(b.id.utf8)
            }
        let top = Array(entries.prefix(CompletionConstants.maxResults))
        var plans: [String] = []
        for entry in top { for id in entry.planProposalIDs where !plans.contains(id) { plans.append(id) } }
        return RefinementLeafResult(
            family: family, subtheme: subtheme, completionIDs: top.map(\.id),
            planProposalIDs: Array(plans.prefix(CompletionConstants.maxPlanProposals)),
            planFamilyID: completions.family(family)?.planFamilyID)
    }

    /// Follows the tree from an entry point. `answers`: answer ids in order, or `unknownAnswerID` ("I don't know" or a
    /// skipped question). Any unknown id counts as "I don't know"; answers given after a leaf are ignored.
    /// Returns nil only for an unknown entry point.
    public func refine(entryPointID: String, answers: [String], signals: RefinementSignals = RefinementSignals())
        -> RefinementResult? {
        guard let entryPoint = bank.entryPoint(entryPointID) else { return nil }
        var steps: [RefinementStep] = []
        var node = bank.nodes[entryPoint.node]
        var leaf: RefinementLeaf?

        func take(_ n: RefinementNode, requested: String?) -> (answer: RefinementAnswer, step: RefinementStep) {
            var index = requested.flatMap { id in n.answers.firstIndex { $0.id == id } } ?? -1
            let defaulted = index < 0
            if defaulted { index = defaultAnswerIndex(node: n, signals: signals) }
            let answer = n.answers[index]
            return (answer, RefinementStep(nodeID: n.id, answerID: answer.id, defaulted: defaulted))
        }

        for given in answers {
            guard let current = node else { break }
            let taken = take(current, requested: given == unknownAnswerID ? nil : given)
            steps.append(taken.step)
            if let reached = taken.answer.leaf {
                leaf = reached
                node = nil
            } else {
                node = taken.answer.next.flatMap { bank.nodes[$0] }
            }
        }
        let next = node.map { RefinementQuestion(nodeID: $0.id, answerIDs: $0.answers.map(\.id)) }
        // Provisional result: complete with the default answers down to a leaf.
        var cursor = node
        while leaf == nil, let current = cursor {
            let taken = take(current, requested: nil)
            if let reached = taken.answer.leaf {
                leaf = reached
            } else {
                cursor = taken.answer.next.flatMap { bank.nodes[$0] }
            }
        }
        guard let found = leaf else { return nil }
        return RefinementResult(
            entryPointID: entryPoint.id, steps: steps, questionsAnswered: steps.count, nextQuestion: next,
            provisional: resolveLeaf(family: found.family, subtheme: found.subtheme), isComplete: next == nil)
    }
}
