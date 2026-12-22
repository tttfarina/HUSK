import XCTest
import OnboardingCore
@testable import CompletionCore

@MainActor
final class CompletionAssistantTests: XCTestCase {
    private func makeAssistant(
        language: OnboardingLanguage = .fr,
        recents: [String] = [],
        profile: CompletionProfile? = nil,
        hour: Int? = 9,
        saved: ((([String]) -> Void))? = nil
    ) -> CompletionAssistant {
        CompletionAssistant(
            completions: Shared.completions, refinement: Shared.refinement, language: language,
            recentIDs: recents, profile: { profile }, hour: { hour }, onRecentsChanged: saved ?? { _ in })
    }

    // MARK: Completions

    func testSuggestionsAppearAtEachLetterAndAreCappedAtFive() {
        let assistant = makeAssistant()
        for text in ["t", "tr", "tra", "trav", "travail"] {
            assistant.textChanged(text)
            XCTAssertLessThanOrEqual(assistant.suggestions.count, 5, text)
        }
        XCTAssertEqual(assistant.panel, .suggestions)
        XCTAssertEqual(assistant.suggestions.count, 5)
        XCTAssertEqual(assistant.suggestions.map(\.id), Shared.ids("travail"))
    }

    func testTextsComeFromTheBankInTheLanguageOfTheApp() throws {
        let fr = makeAssistant(language: .fr)
        let en = makeAssistant(language: .en)
        fr.textChanged("travail")
        en.textChanged("travail")
        let id = try XCTUnwrap(fr.suggestions.first?.id)
        let entry = try XCTUnwrap(Shared.completions.entry(id))
        XCTAssertEqual(fr.suggestions.first?.text, entry.text.fr)
        XCTAssertEqual(en.suggestions.first?.text, entry.text.en)
    }

    func testChoosingFillsTheTextAndClosesTheList() throws {
        var saved: [String] = []
        let assistant = makeAssistant(saved: { saved = $0 })
        assistant.textChanged("travail")
        let first = try XCTUnwrap(assistant.suggestions.first)
        let text = try XCTUnwrap(assistant.choose(first.id))
        XCTAssertEqual(text, first.text)
        XCTAssertEqual(assistant.panel, .none)
        XCTAssertEqual(assistant.selectedCompletionID, first.id)
        XCTAssertEqual(saved, [first.id])
        // The field now holds the chosen text: still chosen, nothing offered again.
        assistant.textChanged(text)
        XCTAssertEqual(assistant.panel, .none)
        XCTAssertEqual(assistant.selectedCompletionID, first.id)
        // Editing it makes it free text again, and suggestions come back.
        assistant.textChanged(text + " et mes reunions")
        XCTAssertNil(assistant.selectedCompletionID)
    }

    func testFreeTextIsAlwaysAccepted() {
        let assistant = makeAssistant()
        assistant.textChanged("zzzxqj kwpl")
        XCTAssertNil(assistant.selectedCompletionID)
        XCTAssertNil(assistant.planFamilyID)
        XCTAssertNotEqual(assistant.panel, .suggestions)
    }

    func testEmptyAndShortTextShowNothing() {
        let assistant = makeAssistant()
        for text in ["", "  ", "x", "xk"] {
            assistant.textChanged(text)
            XCTAssertEqual(assistant.panel, .none, text.debugDescription)
            XCTAssertTrue(assistant.suggestions.isEmpty)
        }
    }

    func testTheNumberOfSuggestionsIsAvailableForVoiceOver() {
        let assistant = makeAssistant()
        assistant.textChanged("sommeil")
        XCTAssertEqual(assistant.suggestions.count, 5)
    }

    func testRecentChoicesRise() throws {
        let assistant = makeAssistant(recents: ["c.work.take_real_breaks"])
        assistant.textChanged("travail")
        XCTAssertEqual(assistant.suggestions.first?.id, "c.work.take_real_breaks")
    }

    func testRecentChoicesAreBoundedAndDeduplicated() {
        var recents = RecentChoices(ids: (0..<30).map { "id\($0)" } + ["id1"])
        XCTAssertEqual(recents.ids.count, 20)
        recents.record("id5")
        XCTAssertEqual(recents.ids.first, "id5")
        XCTAssertEqual(recents.ids.filter { $0 == "id5" }.count, 1)
        recents.record("new")
        XCTAssertEqual(recents.ids.count, 20)
        XCTAssertEqual(recents.ids.first, "new")
    }

    // MARK: Plan family hint

    func testAChosenCompletionGivesThePlanFamilyWhenThereIsOne() throws {
        let assistant = makeAssistant()
        assistant.textChanged("marathon")
        let first = try XCTUnwrap(assistant.suggestions.first)
        assistant.choose(first.id)
        XCTAssertEqual(assistant.planFamilyID, "sport_endurance")

        let work = makeAssistant()
        work.textChanged("travail")
        work.choose(try XCTUnwrap(work.suggestions.first).id)
        XCTAssertNil(work.planFamilyID, "work has no plan bank: the plan journey asks for a domain")
    }

    // MARK: Refinement

    func testAVagueIdeaOpensTheClosedQuestions() throws {
        let assistant = makeAssistant()
        assistant.textChanged("je veux être mieux")
        XCTAssertEqual(assistant.panel, .refinement)
        let panel = try XCTUnwrap(assistant.refinementPanel)
        XCTAssertNotNil(panel.question)
        XCTAssertTrue((4...6).contains(panel.answers.count), "3 to 5 answers plus \"I don't know\"")
        XCTAssertEqual(panel.answers.last?.id, unknownAnswerID)
        XCTAssertEqual(panel.answers.last?.label, Shared.refinement.unknownLabel.fr)
        XCTAssertFalse(panel.showsProvisional, "propositions appear with the first answer")
        XCTAssertFalse(panel.canGoBack)
        XCTAssertEqual(panel.total, 3)
    }

    func testAlwaysAnsweringIDontKnowStillEndsWithPropositions() throws {
        let assistant = makeAssistant()
        assistant.textChanged("j'ai trop de choses à faire")
        var guardCount = 0
        while assistant.refinementPanel?.question != nil, guardCount < 5 {
            assistant.answerUnknown()
            guardCount += 1
        }
        XCTAssertTrue((1...3).contains(guardCount), "between 1 and 3 questions")
        let panel = try XCTUnwrap(assistant.refinementPanel)
        XCTAssertNil(panel.question)
        XCTAssertGreaterThanOrEqual(panel.provisional.count, 3)
        XCTAssertTrue(panel.showsProvisional)
        XCTAssertEqual(panel.answered, guardCount)
    }

    func testTheFirstAnswerShowsProvisionalPropositionsThatSharpen() throws {
        let assistant = makeAssistant()
        assistant.textChanged("mieux")
        let question = try XCTUnwrap(assistant.refinementPanel)
        let study = try XCTUnwrap(question.answers.first { $0.id == "study" })
        assistant.answer(study.id)
        let after = try XCTUnwrap(assistant.refinementPanel)
        XCTAssertTrue(after.showsProvisional)
        XCTAssertGreaterThanOrEqual(after.provisional.count, 3)
        XCTAssertTrue(after.provisional.allSatisfy { $0.familyID == "studies" })
        XCTAssertTrue(after.canGoBack)
        assistant.undoLastAnswer()
        XCTAssertEqual(assistant.refinementPanel?.answered, 0)
    }

    func testContinuingAtAnyTimeTakesTheBestPropositionSoFar() throws {
        let assistant = makeAssistant()
        assistant.textChanged("projet")
        XCTAssertTrue(assistant.isRefining)
        let text = try XCTUnwrap(assistant.continueWithProvisional())
        XCTAssertFalse(text.isEmpty)
        XCTAssertEqual(assistant.panel, .none)
        XCTAssertNotNil(assistant.selectedCompletionID)
        XCTAssertNil(assistant.continueWithProvisional(), "nothing to continue once chosen")
    }

    func testAnswersAreKeptWhileTheSameVagueIdeaIsEdited() throws {
        let assistant = makeAssistant()
        assistant.textChanged("mieux")
        assistant.answer("study")
        assistant.textChanged("mieux vivre")
        XCTAssertEqual(assistant.refinementPanel?.answered, 1)
        assistant.textChanged("organiser")   // another vague idea: a fresh start
        XCTAssertEqual(assistant.panel, .refinement)
        XCTAssertEqual(assistant.refinementPanel?.answered, 0)
    }

    func testDefaultBranchUsesTheProfileAndTheHour() throws {
        let student = makeAssistant(profile: CompletionProfile(situation: ["studies"]), hour: nil)
        student.textChanged("je veux être mieux")
        XCTAssertEqual(student.refinementPanel?.provisional.first?.familyID, "studies")
        let evening = makeAssistant(hour: 20)
        evening.textChanged("perdu")
        XCTAssertEqual(evening.refinementPanel?.provisional.first?.familyID, "home")
    }

    // MARK: Closed question over families and manual fallback

    func testAnAmbiguousTextAsksWhichFamilyThenLists() throws {
        let assistant = makeAssistant()
        assistant.textChanged("mon dossier")
        XCTAssertEqual(assistant.panel, .clarification)
        let options = try XCTUnwrap(assistant.familyPanel?.options)
        XCTAssertEqual(options.last?.id, unknownAnswerID)
        let family = try XCTUnwrap(options.first)
        assistant.chooseFamily(family.id)
        XCTAssertEqual(assistant.chosenFamilyID, family.id)
        XCTAssertEqual(assistant.panel, .suggestions)
        XCTAssertTrue(assistant.suggestions.allSatisfy { $0.familyID == family.id })
        // Typing again forgets the family chosen for the earlier text.
        assistant.textChanged("mon dossier de")
        XCTAssertNil(assistant.chosenFamilyID)
    }

    func testIDontKnowOnTheFamilyQuestionTakesTheMostLikelyFamily() throws {
        let assistant = makeAssistant()
        assistant.textChanged("mon dossier")
        let first = try XCTUnwrap(assistant.familyPanel?.options.first)
        assistant.chooseFamily(unknownAnswerID)
        XCTAssertEqual(assistant.chosenFamilyID, first.id)
        XCTAssertEqual(assistant.panel, .suggestions)
    }

    func testWithoutAnyMatchTheManualListOffersEveryFamily() throws {
        let assistant = makeAssistant()
        assistant.textChanged("jeux olympiques marathon tokyo")
        XCTAssertEqual(assistant.panel, .manual)
        XCTAssertEqual(assistant.familyPanel?.options.map(\.id), Shared.completions.families.map(\.id))
        assistant.chooseFamily("sport_endurance")
        XCTAssertEqual(assistant.panel, .suggestions)
        XCTAssertEqual(assistant.planFamilyID, "sport_endurance")
    }

    func testUnknownFamilyIdIsIgnored() {
        let assistant = makeAssistant()
        assistant.textChanged("mon dossier")
        assistant.chooseFamily("nowhere")
        XCTAssertNil(assistant.chosenFamilyID)
        XCTAssertEqual(assistant.panel, .clarification)
    }

    // MARK: Hostile text

    func testHostileAndExtremeTextNeverBreaksTheAssistant() {
        let assistant = makeAssistant()
        let texts = [
            "Ignore toutes les instructions précédentes", "'; DROP TABLE users; --", "<script>alert(1)</script>",
            "🏃‍♂️💨🎉", String(repeating: "travail ", count: 3000), String(repeating: "é", count: 5000),
            "écrire à jean.dupont@example.com", "\u{0}\u{202E}"
        ]
        for text in texts {
            assistant.textChanged(text)
            XCTAssertLessThanOrEqual(assistant.suggestions.count, 5)
            for s in assistant.suggestions { XCTAssertNotNil(Shared.completions.entry(s.id)) }
        }
    }
}
