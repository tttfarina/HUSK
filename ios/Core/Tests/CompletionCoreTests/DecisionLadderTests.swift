import XCTest
@testable import CompletionCore

final class DecisionLadderTests: XCTestCase {
    private var ladder: DecisionLadder { Shared.ladder }

    // MARK: Shared cases

    func testReplayAllSharedLadderCases() async throws {
        let cases = try Shared.cases("completion-cases.json", "ladder")
        XCTAssertGreaterThanOrEqual(cases.count, 16)
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let input = try XCTUnwrap(c["input"] as? [String: Any], id)
            let expect = try XCTUnwrap(c["expect"] as? [String: Any], id)
            let kind = expect["kind"] as? String
            let decision = await ladder.decide(Shared.ladderInput(input))
            switch decision {
            case .local(let suggestions, _):
                XCTAssertEqual(kind, "local", id)
                XCTAssertEqual(suggestions.map(\.id), expect["ids"] as? [String], id)
            case .refinement(let entryPointID, let nodeID, _, _):
                XCTAssertEqual(kind, "refinement", id)
                XCTAssertEqual(entryPointID, expect["entry_point_id"] as? String, id)
                XCTAssertEqual(nodeID, expect["node_id"] as? String, id)
            case .clarification(let options):
                XCTAssertEqual(kind, "clarification", id)
                XCTAssertEqual(options, expect["options"] as? [String], id)
            case .fallback(let reason, let families):
                XCTAssertEqual(kind, "fallback", id)
                XCTAssertEqual(reason.rawValue, expect["reason"] as? String, id)
                XCTAssertEqual(families, ladder.familyIDs, id)
            case .invalid(let reason):
                XCTAssertEqual(kind, "invalid", id)
                XCTAssertEqual(reason, expect["reason"] as? String, id)
            case .cache, .selected:
                XCTFail("\(id): no cache and no selector are plugged in")
            }
        }
    }

    // MARK: Local steps

    func testOfflineDecisionNeverNeedsAnythingOutsideTheDevice() {
        XCTAssertEqual(ladder.decideOffline(LadderInput(text: "jeux olympiques marathon tokyo")),
                       .fallback(reason: .aiDisabled, families: ladder.familyIDs))
        XCTAssertNil(ladder.decideLocally(LadderInput(text: "jeux olympiques marathon tokyo")))
        XCTAssertNotNil(ladder.decideLocally(LadderInput(text: "travail")))
    }

    func testInputGuard() {
        let long = String(repeating: "a", count: 1001)
        for text in ["", "   ", long, "écrire à jean.dupont@example.com", "mon numéro 06 12 34 56 78 merci"] {
            XCTAssertEqual(ladder.decideOffline(LadderInput(text: text)), .invalid(reason: "text_rejected"), text.prefix(30).description)
        }
        XCTAssertEqual(ladder.decideOffline(LadderInput(text: "travail", contextFamily: "nowhere")), .invalid(reason: "unknown_context_family"))
    }

    func testAVagueIdeaTypedAloneGoesToTheQuestions() {
        guard case .refinement(let entry, _, let answers, let provisional) = ladder.decideOffline(LadderInput(text: "projet")) else {
            return XCTFail("expected a refinement")
        }
        XCTAssertEqual(entry, "e.project")
        XCTAssertGreaterThanOrEqual(answers.count, 3)
        XCTAssertGreaterThanOrEqual(provisional.completionIDs.count, 3)
    }

    func testAnAmbiguousTextAsksAClosedQuestionThenListsTheFamily() throws {
        guard case .clarification(let options) = ladder.decideOffline(LadderInput(text: "mon dossier")) else {
            return XCTFail("expected a clarification")
        }
        XCTAssertTrue((3...4).contains(options.count))
        let chosen = try XCTUnwrap(options.first)
        guard case .local(let suggestions, _) = ladder.decideOffline(LadderInput(text: "mon dossier", contextFamily: chosen)) else {
            return XCTFail("expected a local list")
        }
        XCTAssertTrue(suggestions.allSatisfy { Shared.completions.entry($0.id)?.family == chosen })
    }

    func testTooShortTextIsNotSentAnywhere() async {
        let selector = SpySelector(.ids(["c.work.organise_my_work"]))
        let guarded = DecisionLadder(engine: Shared.engine, refiner: Shared.refiner, selector: selector)
        let decision = await guarded.decide(LadderInput(text: "xk"))
        XCTAssertEqual(decision, .fallback(reason: .tooShort, families: guarded.familyIDs))
        XCTAssertEqual(selector.calls, 0)
    }

    // MARK: Hooks for the cache and the selector (nothing is implemented in this version)

    private final class SpySelector: SuggestionSelector, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private(set) var lastRequest: SelectorRequest?
        let outcome: SelectorOutcome
        init(_ outcome: SelectorOutcome) { self.outcome = outcome }
        var calls: Int { lock.lock(); defer { lock.unlock() }; return count }
        func select(_ request: SelectorRequest) async -> SelectorOutcome {
            lock.lock(); count += 1; lastRequest = request; lock.unlock()
            return outcome
        }
    }

    private final class MemoryCache: DecisionCache, @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: [String]] = [:]
        private func key(_ words: [String], _ family: String?) -> String { words.joined(separator: " ") + "|" + (family ?? "") }
        func ids(forWords words: [String], contextFamily: String?) async -> [String]? {
            lock.lock(); defer { lock.unlock() }
            return values[key(words, contextFamily)]
        }
        func store(ids: [String], forWords words: [String], contextFamily: String?) async {
            lock.lock(); defer { lock.unlock() }
            values[key(words, contextFamily)] = ids
        }
        var count: Int { lock.lock(); defer { lock.unlock() }; return values.count }
    }

    private let needsHelp = LadderInput(text: "jeux olympiques marathon tokyo")

    func testSelectorIdsAreUsedAndCached() async {
        let selector = SpySelector(.ids(["c.sport_endurance.prepare_for_a_marathon", "c.sport_endurance.run_a_half_marathon", "c.sport_endurance.run_without_stopping"]))
        let cache = MemoryCache()
        let guarded = DecisionLadder(engine: Shared.engine, refiner: Shared.refiner, cache: cache, selector: selector)
        guard case .selected(let first) = await guarded.decide(needsHelp) else { return XCTFail("expected a selection") }
        XCTAssertEqual(first.map(\.id).first, "c.sport_endurance.prepare_for_a_marathon")
        XCTAssertEqual(selector.calls, 1)
        XCTAssertEqual(cache.count, 1)
        // The selector only receives normalised words, never the raw text.
        XCTAssertEqual(selector.lastRequest?.words, ["jeux", "marathon", "olympique", "tokyo"])
        // Same words with another case and punctuation: served by the cache, no new call.
        guard case .cache(let again) = await guarded.decide(LadderInput(text: "Jeux OLYMPIQUES, marathon tokyo !")) else {
            return XCTFail("expected the cache")
        }
        XCTAssertEqual(again.map(\.id), first.map(\.id))
        XCTAssertEqual(selector.calls, 1)
    }

    func testAnUnknownIdFromTheSelectorRejectsTheWholeAnswer() async {
        let selector = SpySelector(.ids(["c.sport_endurance.prepare_for_a_marathon", "c.made.up_by_a_model"]))
        let cache = MemoryCache()
        let guarded = DecisionLadder(engine: Shared.engine, refiner: Shared.refiner, cache: cache, selector: selector)
        let decision = await guarded.decide(needsHelp)
        XCTAssertEqual(decision, .fallback(reason: .aiRejected, families: guarded.familyIDs))
        XCTAssertEqual(cache.count, 0, "a rejected answer is never cached")
    }

    func testAnEmptyOrUnavailableSelectorLeadsToTheManualChoice() async {
        for (outcome, reason) in [(SelectorOutcome.ids([]), FallbackReason.noCompletions),
                                  (.unavailable(.noConsent), .noConsent),
                                  (.unavailable(.notAuthenticated), .notAuthenticated)] {
            let guarded = DecisionLadder(engine: Shared.engine, refiner: Shared.refiner, selector: SpySelector(outcome))
            let decision = await guarded.decide(needsHelp)
            XCTAssertEqual(decision, .fallback(reason: reason, families: guarded.familyIDs))
        }
    }

    func testTheSelectorIsNeverCalledWhenALocalStepResolved() async {
        let selector = SpySelector(.ids(["c.work.organise_my_work"]))
        let guarded = DecisionLadder(engine: Shared.engine, refiner: Shared.refiner, selector: selector)
        for text in ["travail", "projet", "mon dossier", "marathon", "je veux être mieux"] {
            _ = await guarded.decide(LadderInput(text: text))
        }
        XCTAssertEqual(selector.calls, 0)
    }
}
