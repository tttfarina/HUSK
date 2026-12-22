import XCTest
@testable import CompletionCore

final class RefinementTests: XCTestCase {
    private var refiner: Refiner { Shared.refiner }
    private var bank: CompletionBank { Shared.completions }

    private func signals(_ c: [String: Any]) -> RefinementSignals {
        RefinementSignals(
            profile: Shared.profile(c["profile"]),
            hour: c["hour"] as? Int,
            recentFamilyIDs: c["recent_family_ids"] as? [String] ?? [])
    }

    /// A precise result: at most 3 questions, 3 to 5 propositions of the right sub-theme, plan proposals when the
    /// family has a plan bank.
    private func assertPrecise(_ result: RefinementResult, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThanOrEqual(result.questionsAnswered, 3, label, file: file, line: line)
        let leaf = result.provisional
        XCTAssertGreaterThanOrEqual(leaf.completionIDs.count, 3, "\(label): fewer than 3 propositions", file: file, line: line)
        for id in leaf.completionIDs {
            let entry = bank.entry(id)
            XCTAssertEqual(entry?.family, leaf.family, "\(label) \(id)", file: file, line: line)
            XCTAssertEqual(entry?.subtheme, leaf.subtheme, "\(label) \(id)", file: file, line: line)
        }
        if leaf.planFamilyID != nil {
            XCTAssertGreaterThanOrEqual(leaf.planProposalIDs.count, 3, "\(label): fewer than 3 plan proposals", file: file, line: line)
        } else {
            XCTAssertEqual(leaf.planProposalIDs, [], label, file: file, line: line)
        }
    }

    // MARK: Shared vague phrases

    func testEveryVaguePhraseReachesItsFamilyWithAtLeastThreePropositionsInThreeQuestions() throws {
        let cases = try Shared.cases("vague-cases.json", "cases")
        XCTAssertGreaterThanOrEqual(cases.count, 30)
        XCTAssertGreaterThanOrEqual(cases.filter { $0["lang"] as? String == "fr" }.count, 30)
        XCTAssertGreaterThanOrEqual(cases.filter { $0["lang"] as? String == "en" }.count, 3)
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let text = try XCTUnwrap(c["text"] as? String, id)
            let expect = try XCTUnwrap(c["expect"] as? [String: Any], id)
            let input = Shared.ladderInput(c)
            let sig = signals(c)

            // The ladder sends the phrase to the refinement, with a provisional result from 0 answers.
            guard case .refinement(let entryPointID, _, _, let provisional) = Shared.ladder.decideOffline(input) else {
                XCTFail("\(id) (\(text)): not a refinement"); continue
            }
            XCTAssertEqual(entryPointID, expect["entry_point_id"] as? String, id)
            XCTAssertEqual(provisional.family, expect["family"] as? String, "\(id) provisional family")
            XCTAssertEqual(provisional.subtheme, expect["subtheme"] as? String, "\(id) provisional sub-theme")

            // "I don't know" at every question.
            let unknown = try XCTUnwrap(refiner.refine(
                entryPointID: entryPointID, answers: Array(repeating: unknownAnswerID, count: 3), signals: sig), id)
            XCTAssertTrue(unknown.isComplete, id)
            XCTAssertEqual(unknown.provisional.family, expect["family"] as? String, id)
            XCTAssertEqual(unknown.provisional.subtheme, expect["subtheme"] as? String, id)
            assertPrecise(unknown, "\(id) (I don't know)")

            // Skipped questions (no answer at all): same result. Invalid ids count as "I don't know".
            let skipped = try XCTUnwrap(refiner.refine(entryPointID: entryPointID, answers: [], signals: sig), id)
            XCTAssertEqual(skipped.provisional, unknown.provisional, id)
            let junk = try XCTUnwrap(refiner.refine(entryPointID: entryPointID, answers: ["zzz", "__proto__", ""], signals: sig), id)
            XCTAssertEqual(junk.provisional, unknown.provisional, id)
        }
    }

    // MARK: Every path of the tree

    func testEveryPathEndsPreciselyInAtMostThreeQuestions() throws {
        var complete = 0
        func explore(_ entry: String, _ answers: [String]) throws {
            let result = try XCTUnwrap(refiner.refine(entryPointID: entry, answers: answers), "\(entry) \(answers)")
            assertPrecise(result, "\(entry) \(answers.joined(separator: ">"))")
            XCTAssertNotNil(bank.family(result.provisional.family))
            if result.isComplete {
                complete += 1
                return
            }
            XCTAssertLessThan(answers.count, 3, "no fourth question")
            let next = try XCTUnwrap(result.nextQuestion)
            for answer in next.answerIDs + [unknownAnswerID] { try explore(entry, answers + [answer]) }
        }
        for entry in Shared.refinement.entryPoints { try explore(entry.id, []) }
        XCTAssertGreaterThan(complete, 100)
    }

    func testTheProvisionalResultSharpensWithEachAnswer() throws {
        let r0 = try XCTUnwrap(refiner.refine(entryPointID: "e.better", answers: []))
        XCTAssertEqual(r0.provisional.family, "work")
        XCTAssertFalse(r0.isComplete)
        let r1 = try XCTUnwrap(refiner.refine(entryPointID: "e.better", answers: ["study"]))
        XCTAssertEqual(r1.provisional.family, "studies")
        XCTAssertEqual(r1.questionsAnswered, 1)
        XCTAssertFalse(r1.isComplete)
        XCTAssertEqual(r1.nextQuestion?.nodeID, "r.study")
        let r3 = try XCTUnwrap(refiner.refine(entryPointID: "e.better", answers: ["other", "money", "bills"]))
        XCTAssertTrue(r3.isComplete)
        XCTAssertEqual(r3.provisional.subtheme, "bills_deadlines")
        XCTAssertEqual(r3.questionsAnswered, 3)
    }

    func testAnswersAfterALeafAreIgnored() throws {
        let r = try XCTUnwrap(refiner.refine(entryPointID: "e.project", answers: ["creative", "work", "work"]))
        XCTAssertEqual(r.questionsAnswered, 1)
        XCTAssertEqual(r.provisional.family, "creative")
    }

    func testUnknownEntryPointGivesNothing() {
        XCTAssertNil(refiner.refine(entryPointID: "e.nowhere", answers: []))
    }

    func testDeterministic() throws {
        let s = RefinementSignals(situation: ["work"], difficulties: ["feeling_overwhelmed"], hour: 9)
        let a = try XCTUnwrap(refiner.refine(entryPointID: "e.overwhelmed", answers: [], signals: s))
        for _ in 0..<5 { XCTAssertEqual(refiner.refine(entryPointID: "e.overwhelmed", answers: [], signals: s), a) }
    }

    // MARK: Default answer

    private func defaultAnswer(_ s: RefinementSignals) throws -> String {
        let node = try XCTUnwrap(Shared.refinement.nodes["r.domain"])
        return node.answers[refiner.defaultAnswerIndex(node: node, signals: s)].id
    }

    func testDefaultAnswerFollowsProfileTimeAndRecentChoices() throws {
        XCTAssertEqual(try defaultAnswer(RefinementSignals()), "work")
        XCTAssertEqual(try defaultAnswer(RefinementSignals(situation: ["studies"])), "study")
        XCTAssertEqual(try defaultAnswer(RefinementSignals(situation: ["home"])), "home")
        XCTAssertEqual(try defaultAnswer(RefinementSignals(difficulties: ["managing_energy"])), "health")
        XCTAssertEqual(try defaultAnswer(RefinementSignals(hour: 20)), "home")
        XCTAssertEqual(try defaultAnswer(RefinementSignals(hour: 9)), "work")
        // A recent choice beats a plain priority but not a signal from the profile.
        XCTAssertEqual(try defaultAnswer(RefinementSignals(recentFamilyIDs: ["sport_endurance"])), "health")
        XCTAssertEqual(try defaultAnswer(RefinementSignals(situation: ["studies"], recentFamilyIDs: ["sport_endurance"])), "study")
    }

    func testTimeBuckets() {
        XCTAssertEqual([4, 5, 10, 11, 17, 18, 22, 23, 0].map { Refiner.timeBucket($0) },
                       ["night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night", "night"])
        XCTAssertNil(Refiner.timeBucket(24))
        XCTAssertNil(Refiner.timeBucket(-1))
        XCTAssertNil(Refiner.timeBucket(nil))
    }

    // MARK: Entry points

    private func entry(_ text: String) -> String? {
        refiner.matchEntryPoint(CompletionText.queryTokens(text))?.entryPoint.id
    }

    func testVagueWordsInBothLanguagesAndColloquialForms() {
        XCTAssertEqual(entry("mieux"), "e.better")
        XCTAssertEqual(entry("j'suis débordé"), "e.overwhelmed")
        XCTAssertEqual(entry("overwhelmed"), "e.overwhelmed")
        XCTAssertEqual(entry("je suis paumé"), "e.lost")
    }

    func testOneTypoOnLongWordsIsTolerated() {
        XCTAssertEqual(entry("organisr"), "e.organize")
        XCTAssertEqual(entry("je procrastine"), "e.motivation")
    }

    func testTooManyExtraWordsIsNotVague() {
        XCTAssertNil(entry("mieux gérer la répartition des tâches ménagères dans ma famille nombreuse"))
    }

    func testTheLongestPhraseWins() {
        XCTAssertEqual(entry("mieux m'organiser"), "e.organize")
    }

    func testNothingVague() {
        XCTAssertNil(entry("marathon"))
        XCTAssertNil(entry(""))
    }
}
