import XCTest
@testable import PlanCore

final class SelectorTests: XCTestCase {
    private let selector = LocalPlanSelector()

    // MARK: Family and proposals

    func testGoalsAreRecognisedByKeywords() async throws {
        let bank = try Fixtures.bank()
        let cases: [(String, String?)] = [
            ("faire un marathon", "sport_endurance"),
            ("I want to run a half marathon", "sport_endurance"),
            ("préparer mon examen de juin", "study_exam"),
            ("revise for the exam", "study_exam"),
            ("ranger la maison", "home_cleaning"),
            ("construire une routine du matin", "routine_morning"),
            ("mieux dormir", "routine_morning"),
            ("faire les courses plus vite", nil),   // "courses" is shopping, not a race
            ("m'organiser au quotidien", nil),
            ("", nil)
        ]
        for (goal, expected) in cases {
            let selection = await selector.selectProposals(ProposalRequest(goalText: goal), bank: bank)
            XCTAssertEqual(selection.familyID, expected, goal)
        }
    }

    func testAWelcomeSuggestionIdPointsStraightToItsFamily() async throws {
        let bank = try Fixtures.bank()
        let selection = await selector.selectProposals(
            ProposalRequest(goalText: "reprendre le sport", goalSuggestionID: "sport"), bank: bank)
        XCTAssertEqual(selection.familyID, "sport_endurance")
        let none = await selector.selectProposals(ProposalRequest(goalText: "xyz", goalSuggestionID: "organize_daily"), bank: bank)
        XCTAssertNil(none.familyID)
        XCTAssertTrue(none.proposalIDs.isEmpty)
    }

    func testAnUnknownGoalCanBeGivenADomainByHand() async throws {
        let bank = try Fixtures.bank()
        let selection = await selector.selectProposals(
            ProposalRequest(goalText: "xyz", forcedFamilyID: "study_exam"), bank: bank)
        XCTAssertEqual(selection.familyID, "study_exam")
        XCTAssertTrue((3...6).contains(selection.proposalIDs.count))
    }

    func testProposalsAreThreeToSixOfTheFamilyAndSameInSameOut() async throws {
        let bank = try Fixtures.bank()
        for goal in ["faire un marathon", "réviser mon examen", "ranger ma maison", "une routine du matin"] {
            let first = await selector.selectProposals(ProposalRequest(goalText: goal), bank: bank)
            let second = await selector.selectProposals(ProposalRequest(goalText: goal), bank: bank)
            XCTAssertEqual(first, second, goal)
            XCTAssertTrue((3...6).contains(first.proposalIDs.count), goal)
            XCTAssertEqual(Set(first.proposalIDs).count, first.proposalIDs.count)
            XCTAssertTrue(SelectionValidator.isValid(first, bank: bank), goal)
        }
    }

    func testMarathonShowsTrainingRestMealsAndPreparation() async throws {
        let bank = try Fixtures.bank()
        let ids = await selector.selectProposals(ProposalRequest(goalText: "faire un marathon"), bank: bank).proposalIDs
        XCTAssertTrue(ids.contains("p.sport.training"))
        XCTAssertTrue(ids.contains("p.sport.rest"))
        XCTAssertTrue(ids.contains("p.sport.meals"))
        XCTAssertTrue(ids.contains("p.sport.registration"), "an event goal puts the registration forward")
        XCTAssertTrue(ids.contains("p.sport.weekly_review"))
        // Shown in bank order.
        let order = try XCTUnwrap(bank.family("sport_endurance")).proposals.map(\.id)
        XCTAssertEqual(ids, order.filter { ids.contains($0) })
    }

    // MARK: Questions

    func testQuestionsFollowTheBankOrderWithAMaximumOfSix() async throws {
        let bank = try Fixtures.bank()
        let request = QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.training", answers: PlanAnswers(), today: Fixtures.today)
        let selection = await selector.selectQuestions(request, bank: bank)
        XCTAssertEqual(selection.choices.map(\.questionID), [
            "q.start_date", "q.target_date", "q.level", "q.sessions_per_week", "q.days", "q.session_minutes"
        ])
        XCTAssertTrue(selection.choices.allSatisfy { $0.suggestedDefault == nil })
        XCTAssertTrue(SelectionValidator.isValid(selection, request: request, bank: bank))
    }

    func testAnsweredSkippedAndKnownQuestionsAreNotAskedAgain() async throws {
        let bank = try Fixtures.bank()
        var answers = PlanAnswers(values: ["q.level": .number(3), "q.bedtime": .time(1350)], skipped: ["q.target_date"], known: ["q.bedtime"])
        answers.values["q.days"] = .multi(["mon"])
        let training = await selector.selectQuestions(
            QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.training", answers: answers, today: Fixtures.today), bank: bank)
        XCTAssertFalse(training.choices.map(\.questionID).contains("q.level"))
        XCTAssertFalse(training.choices.map(\.questionID).contains("q.target_date"))
        XCTAssertFalse(training.choices.map(\.questionID).contains("q.days"))
        let rest = await selector.selectQuestions(
            QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.rest", answers: answers, today: Fixtures.today), bank: bank)
        XCTAssertEqual(rest.choices.map(\.questionID), ["q.rest_days_per_week"])
    }

    func testAllSettledGivesNoQuestionAndUnknownProposalGivesNone() async throws {
        let bank = try Fixtures.bank()
        let answers = PlanAnswers(values: ["q.weekly_review_day": .choice("sun")], skipped: ["q.time_of_day"])
        let none = await selector.selectQuestions(
            QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.weekly_review", answers: answers, today: Fixtures.today), bank: bank)
        XCTAssertTrue(none.choices.isEmpty)
        let unknown = await selector.selectQuestions(
            QuestionRequest(familyID: "sport_endurance", proposalID: "p.nope.x", answers: PlanAnswers(), today: Fixtures.today), bank: bank)
        XCTAssertTrue(unknown.choices.isEmpty)
    }

    // MARK: Template

    func testTemplateFollowsLevelAndTargetDate() async throws {
        let bank = try Fixtures.bank()
        func template(_ values: [String: AnswerValue], family: String = "sport_endurance") async -> String? {
            await selector.selectTemplate(
                TemplateRequest(familyID: family, proposalIDs: [], answers: PlanAnswers(values: values), today: Fixtures.today), bank: bank)
        }
        let beginner = await template(["q.level": .number(1)])
        XCTAssertEqual(beginner, "t.sport.gentle_restart")
        let withDate = await template(["q.level": .number(4), "q.target_date": .day(Fixtures.nextMonday.adding(days: 90))])
        XCTAssertEqual(withDate, "t.sport.progressive_endurance")
        let withoutDate = await template(["q.level": .number(4)])
        XCTAssertEqual(withoutDate, "t.sport.simple_weekly")
        let study = await template([:], family: "study_exam")
        XCTAssertEqual(study, "t.study.steady_weekly")
        let home = await template([:], family: "home_cleaning")
        XCTAssertEqual(home, "t.home.room_cycle")
    }

    // MARK: Validation and fallback

    func testValidatorRejectsUnknownIdsCountsAndOutOfBoundsDefaults() throws {
        let bank = try Fixtures.bank()
        XCTAssertFalse(SelectionValidator.isValid(
            ProposalSelection(familyID: "sport_endurance", proposalIDs: ["p.sport.training", "p.invented.one", "p.sport.rest"]), bank: bank))
        XCTAssertFalse(SelectionValidator.isValid(
            ProposalSelection(familyID: "sport_endurance", proposalIDs: ["p.sport.training", "p.sport.rest"]), bank: bank))
        XCTAssertFalse(SelectionValidator.isValid(
            ProposalSelection(familyID: "sport_endurance", proposalIDs: ["p.sport.training", "p.sport.training", "p.sport.rest"]), bank: bank))
        XCTAssertFalse(SelectionValidator.isValid(ProposalSelection(familyID: "nope", proposalIDs: ["p.sport.training"]), bank: bank))
        XCTAssertTrue(SelectionValidator.isValid(ProposalSelection(familyID: nil, proposalIDs: []), bank: bank))

        let request = QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.training", answers: PlanAnswers(), today: Fixtures.today)
        // A question that is not part of the proposal.
        XCTAssertFalse(SelectionValidator.isValid(
            QuestionSelection(choices: [QuestionChoice(questionID: "q.bedtime")]), request: request, bank: bank))
        // A default outside the bounds, and a default on a question where an AI may not propose one.
        XCTAssertFalse(SelectionValidator.isValid(
            QuestionSelection(choices: [QuestionChoice(questionID: "q.sessions_per_week", suggestedDefault: .number(12))]), request: request, bank: bank))
        XCTAssertFalse(SelectionValidator.isValid(
            QuestionSelection(choices: [QuestionChoice(questionID: "q.level", suggestedDefault: .number(3))]), request: request, bank: bank))
        XCTAssertTrue(SelectionValidator.isValid(
            QuestionSelection(choices: [QuestionChoice(questionID: "q.sessions_per_week", suggestedDefault: .number(4))]), request: request, bank: bank))
        // More than six questions.
        let many = ["q.start_date", "q.target_date", "q.level", "q.sessions_per_week", "q.days", "q.session_minutes", "q.session_types"]
        XCTAssertFalse(SelectionValidator.isValid(
            QuestionSelection(choices: many.map { QuestionChoice(questionID: $0) }), request: request, bank: bank))
    }

    private struct InventingSelector: PlanSelector {
        func selectProposals(_ request: ProposalRequest, bank: Bank) async -> ProposalSelection {
            ProposalSelection(familyID: "sport_endurance", proposalIDs: ["p.sport.training", "p.made.up", "p.sport.rest"])
        }
        func selectQuestions(_ request: QuestionRequest, bank: Bank) async -> QuestionSelection {
            QuestionSelection(choices: [QuestionChoice(questionID: "q.invented")])
        }
        func selectTemplate(_ request: TemplateRequest, bank: Bank) async -> String? { "t.invented" }
    }

    private struct GoodSelector: PlanSelector {
        func selectProposals(_ request: ProposalRequest, bank: Bank) async -> ProposalSelection {
            ProposalSelection(familyID: "sport_endurance", proposalIDs: ["p.sport.rest", "p.sport.meals", "p.sport.gear"])
        }
        func selectQuestions(_ request: QuestionRequest, bank: Bank) async -> QuestionSelection {
            QuestionSelection(choices: [QuestionChoice(questionID: "q.sessions_per_week", suggestedDefault: .number(4))])
        }
        func selectTemplate(_ request: TemplateRequest, bank: Bank) async -> String? { "t.sport.simple_weekly" }
    }

    func testAnInvalidAnswerIsReplacedByTheLocalOneWithoutAnyError() async throws {
        let bank = try Fixtures.bank()
        let guarded = GuardedPlanSelector(primary: InventingSelector())
        let proposals = await guarded.selectProposals(ProposalRequest(goalText: "faire un marathon"), bank: bank)
        let local = await selector.selectProposals(ProposalRequest(goalText: "faire un marathon"), bank: bank)
        XCTAssertEqual(proposals, local)
        let request = QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.training", answers: PlanAnswers(), today: Fixtures.today)
        let questions = await guarded.selectQuestions(request, bank: bank)
        let localQuestions = await selector.selectQuestions(request, bank: bank)
        XCTAssertEqual(questions, localQuestions)
        let template = await guarded.selectTemplate(
            TemplateRequest(familyID: "sport_endurance", proposalIDs: [], answers: PlanAnswers(), today: Fixtures.today), bank: bank)
        XCTAssertNotEqual(template, "t.invented")
        XCTAssertNotNil(template)
    }

    func testAValidAnswerIsKept() async throws {
        let bank = try Fixtures.bank()
        let guarded = GuardedPlanSelector(primary: GoodSelector())
        let proposals = await guarded.selectProposals(ProposalRequest(goalText: "faire un marathon"), bank: bank)
        XCTAssertEqual(proposals.proposalIDs, ["p.sport.rest", "p.sport.meals", "p.sport.gear"])
        let request = QuestionRequest(familyID: "sport_endurance", proposalID: "p.sport.training", answers: PlanAnswers(), today: Fixtures.today)
        let questions = await guarded.selectQuestions(request, bank: bank)
        XCTAssertEqual(questions.choices.first?.suggestedDefault, .number(4))
    }
}
