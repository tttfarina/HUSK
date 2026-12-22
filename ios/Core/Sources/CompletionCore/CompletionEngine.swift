import Foundation

/// What the engine may know about the person, as closed values only (same raw values as the API contract:
/// "work", "morning", "2"...). No name, no free text. `nil` = unknown, which is not the same as an empty list.
public struct CompletionProfile: Equatable, Sendable {
    public var situation: [String]?
    /// "0", "1", "2" or "3_plus".
    public var childrenCount: String?
    public var energyPeak: String?
    public var difficulties: [String]?

    public init(
        situation: [String]? = nil, childrenCount: String? = nil, energyPeak: String? = nil, difficulties: [String]? = nil
    ) {
        self.situation = situation
        self.childrenCount = childrenCount
        self.energyPeak = energyPeak
        self.difficulties = difficulties
    }
}

public struct CompletionQuery: Sendable {
    public var text: String
    public var profile: CompletionProfile?
    /// Ids of recently chosen completions (the first 20 are used).
    public var recentIDs: [String]
    /// Restricts the result to one family (after a clarification question).
    public var contextFamily: String?
    public var limit: Int?

    public init(
        text: String, profile: CompletionProfile? = nil, recentIDs: [String] = [],
        contextFamily: String? = nil, limit: Int? = nil
    ) {
        self.text = text
        self.profile = profile
        self.recentIDs = recentIDs
        self.contextFamily = contextFamily
        self.limit = limit
    }
}

public struct CompletionSuggestion: Equatable, Sendable {
    public let id: String
    /// Final score in thousandths (0...1000), after diversity.
    public let score: Int
    /// How well it matches the typed text, in thousandths.
    public let match: Int
}

public struct CompletionResult: Equatable, Sendable {
    public let tokens: [String]
    public let suggestions: [CompletionSuggestion]
    /// Best match among all candidates (0 when there is none).
    public let topMatch: Int
    /// Competing families (empty when the query is not ambiguous), in order.
    public let ambiguousFamilies: [String]
}

/// The completion engine: deterministic, offline, integers only. Same text, profile and recent choices
/// give the same suggestions in the same order (reference: backend/src/completion/engine.ts).
public struct CompletionEngine: Sendable {
    public let bank: CompletionBank
    private let index: [Indexed]

    private struct Term: Sendable {
        let bytes: [UInt8]
        let weight: Int
    }

    private struct Indexed: Sendable {
        let entry: CompletionEntry
        let weights: [String: Int]
        let terms: [Term]
    }

    struct Scored {
        let entry: CompletionEntry
        let match: Int
        let base: Int
    }

    public init(bank: CompletionBank) {
        self.bank = bank
        self.index = bank.entries.map { (entry: CompletionEntry) -> Indexed in
            var weights: [String: Int] = [:]
            func add(_ source: String, _ weight: Int) {
                for token in CompletionText.tokenize(source) where (weights[token] ?? 0) < weight { weights[token] = weight }
            }
            add(entry.text.fr, CompletionConstants.termTextWord)
            for k in entry.synonyms.fr { add(k, CompletionConstants.termSynonym) }
            for k in entry.keywords.fr { add(k, CompletionConstants.termKeyword) }
            add(entry.text.en, CompletionConstants.termTextWord)
            for k in entry.synonyms.en { add(k, CompletionConstants.termSynonym) }
            for k in entry.keywords.en { add(k, CompletionConstants.termKeyword) }
            return Indexed(
                entry: entry, weights: weights,
                terms: weights.map { Term(bytes: Array($0.key.utf8), weight: $0.value) })
        }
    }

    // MARK: Completion

    /// At most 5 suggestions. An empty query without a context family gives none.
    public func complete(_ query: CompletionQuery) -> CompletionResult {
        let tokens = CompletionText.queryTokens(query.text)
        if tokens.isEmpty, query.contextFamily == nil {
            return CompletionResult(tokens: tokens, suggestions: [], topMatch: 0, ambiguousFamilies: [])
        }
        let scored = score(query, tokens: tokens)
        let limit = max(0, min(query.limit ?? CompletionConstants.maxResults, CompletionConstants.maxResults))
        let suggestions = Self.selectDiverse(scored, limit: limit)
        let topMatch = scored.reduce(0) { max($0, $1.match) }
        return CompletionResult(
            tokens: tokens, suggestions: suggestions, topMatch: topMatch,
            ambiguousFamilies: tokens.isEmpty ? [] : ambiguity(scored, topMatch: topMatch))
    }

    /// Chooses among ids already retained (cache, future selector): same diversity, match fixed at 1000.
    /// Unknown ids are ignored. The first id is worth the most.
    public func pick(_ ids: [String], limit: Int = CompletionConstants.maxResults) -> [CompletionSuggestion] {
        var scored: [Scored] = []
        for (rank, id) in ids.enumerated() {
            guard let entry = bank.entry(id) else { continue }
            scored.append(Scored(entry: entry, match: 1000, base: 1000 - rank))
        }
        return Self.selectDiverse(scored, limit: limit)
    }

    // MARK: Scoring

    private func score(_ query: CompletionQuery, tokens: [String]) -> [Scored] {
        let C = CompletionConstants.self
        let recent = Set(query.recentIDs.prefix(C.recentIDsUsed))
        let queryBytes = tokens.map { Array($0.utf8) }
        var out: [Scored] = []
        for indexed in index {
            let entry = indexed.entry
            if let context = query.contextFamily, entry.family != context { continue }
            guard let fit = Self.profileFit(entry, query.profile) else { continue }
            var match = 1000
            if !tokens.isEmpty {
                var sum = 0
                var matched = 0
                for (i, q) in queryBytes.enumerated() {
                    let s = Self.tokenScore(q, token: tokens[i], isLast: i == tokens.count - 1, indexed: indexed)
                    if s > 0 {
                        sum += s
                        matched += 1
                    }
                }
                if matched == 0 { continue }
                let unmatched = tokens.count - matched
                match = (sum * C.unmatchedDen) / (matched * C.unmatchedDen + unmatched * C.unmatchedNum)
                if match < C.minMatch { continue }
            }
            let base = (C.weightMatch * match + C.weightPopularity * entry.popularity * 10 + C.weightProfile * fit
                        + C.weightRecent * (recent.contains(entry.id) ? 1000 : 0)) / 100
            out.append(Scored(entry: entry, match: match, base: base))
        }
        return out
    }

    /// Score of one query word against the terms of an entry (0 = no match).
    private static func tokenScore(_ q: [UInt8], token: String, isLast: Bool, indexed: Indexed) -> Int {
        let C = CompletionConstants.self
        var best = 0
        if let exact = indexed.weights[token] { best = (exact * C.matchExact) / 1000 }
        let allowed = CompletionText.maxTypos(q.count)
        for term in indexed.terms {
            let t = term.bytes
            if isLast, q.count >= C.minPrefixLength, t.count > q.count, t.starts(with: q) {
                best = max(best, (term.weight * C.matchPrefix) / 1000)
            }
            if allowed > 0, t != q {
                if CompletionText.editDistance(q, t, max: allowed) <= allowed {
                    best = max(best, (term.weight * C.matchFuzzy) / 1000)
                }
                if isLast, q.count >= C.minFuzzyPrefixLength, t.count > q.count,
                   CompletionText.editDistance(q, Array(t.prefix(q.count)), max: 1) <= 1 {
                    best = max(best, (term.weight * C.matchFuzzyPrefix) / 1000)
                }
            }
        }
        return best
    }

    /// Fit with the profile in thousandths, or nil when the entry must be left out
    /// (a "with children" suggestion for someone who has none). Parts are averaged; no condition = neutral.
    private static func profileFit(_ entry: CompletionEntry, _ profile: CompletionProfile?) -> Int? {
        let C = CompletionConstants.self
        guard let conditions = entry.conditions else { return C.fitNeutral }
        var parts: [Int] = []
        if let wanted = conditions.situation {
            if let situation = profile?.situation {
                parts.append(situation.contains(where: wanted.contains) ? C.fitYes : C.fitNo)
            } else {
                parts.append(C.fitNeutral)
            }
        }
        if conditions.hasChildren {
            if let count = profile?.childrenCount {
                if count == "0" { return nil }
                parts.append(C.fitYes)
            } else {
                parts.append(C.fitNeutral)
            }
        }
        if let wanted = conditions.energyPeak {
            if let energy = profile?.energyPeak {
                parts.append(wanted.contains(energy) ? C.fitYes : C.fitNo)
            } else {
                parts.append(C.fitNeutral)
            }
        }
        if parts.isEmpty { return C.fitNeutral }
        return parts.reduce(0, +) / parts.count
    }

    // MARK: Order and diversity

    /// (base descending, popularity descending, id ascending by bytes).
    private static func isBefore(_ a: Scored, _ b: Scored) -> Bool {
        if a.base != b.base { return a.base > b.base }
        if a.entry.popularity != b.entry.popularity { return a.entry.popularity > b.entry.popularity }
        return a.entry.id.utf8.lexicographicallyPrecedes(b.entry.id.utf8)
    }

    /// Greedy choice with diversity penalties. At equal adjusted score the first in sorted order wins.
    static func selectDiverse(_ candidates: [Scored], limit: Int) -> [CompletionSuggestion] {
        let C = CompletionConstants.self
        var pool = candidates.sorted(by: isBefore)
        var chosen: [CompletionSuggestion] = []
        var subthemeCount: [String: Int] = [:]
        var familyCount: [String: Int] = [:]
        while chosen.count < limit, !pool.isEmpty {
            var bestIndex = -1
            var bestScore = Int.min
            for (i, s) in pool.enumerated() {
                let adjusted = s.base
                    - C.diversitySameSubtheme * (subthemeCount["\(s.entry.family)/\(s.entry.subtheme)"] ?? 0)
                    - C.diversitySameFamily * (familyCount[s.entry.family] ?? 0)
                if adjusted > bestScore {
                    bestScore = adjusted
                    bestIndex = i
                }
            }
            let s = pool.remove(at: bestIndex)
            chosen.append(CompletionSuggestion(id: s.entry.id, score: max(0, bestScore), match: s.match))
            subthemeCount["\(s.entry.family)/\(s.entry.subtheme)", default: 0] += 1
            familyCount[s.entry.family, default: 0] += 1
        }
        return chosen
    }

    // MARK: Ambiguity

    /// At least 3 families with at least 2 entries each, all within 100 of the best match: the question is ambiguous.
    private func ambiguity(_ scored: [Scored], topMatch: Int) -> [String] {
        let C = CompletionConstants.self
        if topMatch < C.localThreshold { return [] }
        var perFamily: [String: (n: Int, sum: Int)] = [:]
        for s in scored where s.match >= C.localThreshold && s.match >= topMatch - C.ambiguityMargin {
            var current = perFamily[s.entry.family] ?? (0, 0)
            current.n += 1
            current.sum += s.match
            perFamily[s.entry.family] = current
        }
        let families = perFamily.filter { $0.value.n >= C.ambiguityMinEntriesPerFamily }
        if families.count < C.ambiguityMinFamilies { return [] }
        let ordered = families.sorted { a, b in
            if a.value.sum != b.value.sum { return a.value.sum > b.value.sum }
            return a.key.utf8.lexicographicallyPrecedes(b.key.utf8)
        }
        return ordered.prefix(C.maxClarificationOptions).map(\.key)
    }
}
