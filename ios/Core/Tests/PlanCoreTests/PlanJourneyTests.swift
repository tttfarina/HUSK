import XCTest
import SwiftData
import OnboardingCore
import PlannerCore
import TaskCore
@testable import PlanCore

@MainActor
final class PlanJourneyTests: XCTestCase {
    private var container: ModelContainer?
    private var bank: Bank!

    private struct Env {
        let taskStore: TaskStore
        let planStore: PlanStore
    }

    private func makeEnv() throws -> Env {
        bank = try Fixtures.bank()
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TaskItem.self, TaskStep.self, PlanRecord.self, configurations: config)
        self.container = container
        let now = Fixtures.paris.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 10))!
        let taskStore = TaskStore(context: container.mainContext, now: { now })
        let planStore = PlanStore(context: container.mainContext, taskStore: taskStore, calendar: Fixtures.paris, now: { now })
        return Env(taskStore: taskStore, planStore: planStore)
    }

    private func makeJourney(
        _ env: Env, goal: String = "faire un marathon", facts: [String: AnswerValue] = [:],
        selector: any PlanSelector = LocalPlanSelector()
    ) -> PlanJourneyModel {
        PlanJourneyModel(
            bank: bank, selector: selector, store: env.planStore, goalText: goal, profileFacts: facts, language: .fr)
    }

    // MARK: 1. Proposals

    func testProposalsAreShownWithNothingCheckedAndTheHealthNotice() async throws {
        let journey = makeJourney(try makeEnv())
        await journey.loadProposals()
        XCTAssertEqual(journey.familyID, "sport_endurance")
        XCTAssertTrue((3...6).contains(journey.offered.count))
        XCTAssertTrue(journey.selectedIDs.isEmpty)
        XCTAssertFalse(journey.canContinueFromProposals)
        XCTAssertTrue(journey.showsHealthNotice)
        XCTAssertEqual(journey.phase, .proposals)
    }

    func testNoHealthNoticeOutsideSport() async throws {
        let journey = makeJourney(try makeEnv(), goal: "ranger ma maison")
        await journey.loadProposals()
        XCTAssertEqual(journey.familyID, "home_cleaning")
        XCTAssertFalse(journey.showsHealthNotice)
    }

    func testAPreferredFamilyOpensItsProposalsEvenWhenTheWordsDoNotSayIt() async throws {
        let env = try makeEnv()
        let journey = PlanJourneyModel(
            bank: bank, selector: LocalPlanSelector(), store: env.planStore, goalText: "zzz qqq",
            preferredFamilyID: "home_cleaning", language: .fr)
        await journey.loadProposals()
        XCTAssertEqual(journey.familyID, "home_cleaning")
        XCTAssertFalse(journey.needsDomainChoice)
        XCTAssertTrue((3...6).contains(journey.offered.count))

        // A family that is not in the bank is ignored: the person is asked for a domain as before.
        let other = PlanJourneyModel(
            bank: bank, selector: LocalPlanSelector(), store: env.planStore, goalText: "zzz qqq",
            preferredFamilyID: "no_such_family", language: .fr)
        await other.loadProposals()
        XCTAssertTrue(other.needsDomainChoice)
    }

    func testAnUnknownGoalAsksForADomainThenOffersProposals() async throws {
        let journey = makeJourney(try makeEnv(), goal: "m'organiser au quotidien")
        await journey.loadProposals()
        XCTAssertTrue(journey.needsDomainChoice)
        XCTAssertTrue(journey.offered.isEmpty)
        await journey.chooseDomain("routine_morning")
        XCTAssertFalse(journey.needsDomainChoice)
        XCTAssertEqual(journey.familyID, "routine_morning")
        XCTAssertTrue((3...6).contains(journey.offered.count))
    }

    func testTogglingChecksAndUnchecksOnlyOfferedProposals() async throws {
        let journey = makeJourney(try makeEnv())
        await journey.loadProposals()
        let first = try XCTUnwrap(journey.offered.first).id
        journey.toggle(first)
        XCTAssertTrue(journey.isSelected(first))
        XCTAssertTrue(journey.canContinueFromProposals)
        journey.toggle(first)
        XCTAssertFalse(journey.isSelected(first))
        journey.toggle("p.invented.thing")
        XCTAssertTrue(journey.selectedIDs.isEmpty)
    }

    // MARK: 2. Questions

    private func startQuestions(_ journey: PlanJourneyModel, _ ids: [String]) async {
        await journey.loadProposals()
        for id in ids { journey.toggle(id) }
        await journey.confirmProposals()
    }

    func testQuestionsComeOneProposalAtATimeInBankOrder() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training", "p.sport.rest"])
        XCTAssertEqual(journey.phase, .questions)
        XCTAssertEqual(journey.currentProposal?.id, "p.sport.training")
        XCTAssertEqual(journey.currentPrompt?.id, "q.start_date")
        XCTAssertEqual(journey.prompts.count, 6)
    }

    func testTheShownDefaultIsKeptWhenContinuing() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training"])
        let prompt = try XCTUnwrap(journey.currentPrompt)
        XCTAssertEqual(journey.value(for: prompt), .day(Fixtures.nextMonday))
        await journey.advance()
        XCTAssertEqual(journey.answers.values["q.start_date"], .day(Fixtures.nextMonday))
    }

    func testDefaultsFollowEarlierAnswers() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training"])
        await journey.advance()                                   // start date
        await journey.skipCurrentQuestion()                       // target date
        journey.setAnswer(.number(5), for: "q.level")
        await journey.advance()                                   // level
        let sessions = try XCTUnwrap(journey.currentPrompt)
        XCTAssertEqual(sessions.id, "q.sessions_per_week")
        XCTAssertEqual(journey.value(for: sessions), .number(5))
    }

    func testSkippingAQuestionKeepsNoAnswerAndIsNotAskedAgain() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training", "p.sport.registration"])
        await journey.advance()                                   // start date
        await journey.skipCurrentQuestion()                       // target date: skipped
        XCTAssertNil(journey.answers.values["q.target_date"])
        XCTAssertTrue(journey.answers.skipped.contains("q.target_date"))
        // Finish the training questions: the registration proposal does not ask for the target date again.
        for _ in 0..<4 { await journey.advance() }
        XCTAssertEqual(journey.currentProposal?.id, "p.sport.registration")
        XCTAssertEqual(journey.prompts.map(\.id), ["q.registration_status"])
    }

    func testQuestionsAlreadyKnownFromTheProfileAreNotAsked() async throws {
        let journey = makeJourney(try makeEnv(), facts: ["q.bedtime": .time(22 * 60 + 45)])
        await startQuestions(journey, ["p.sport.rest"])
        XCTAssertFalse(journey.prompts.map(\.id).contains("q.bedtime"))
        XCTAssertEqual(journey.answers.values["q.bedtime"], .time(22 * 60 + 45))
    }

    func testAnAnswerOutOfBoundsIsRepairedAndAnInvalidOneIgnored() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training"])
        journey.setAnswer(.number(99), for: "q.sessions_per_week")
        XCTAssertEqual(journey.answers.values["q.sessions_per_week"], .number(6))
        journey.setAnswer(.choice("x"), for: "q.sessions_per_week")
        XCTAssertEqual(journey.answers.values["q.sessions_per_week"], .number(6))
        journey.setAnswer(.number(1), for: "q.invented")
        XCTAssertNil(journey.answers.values["q.invented"])
    }

    func testBackGoesToThePreviousQuestionThenToTheProposals() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training"])
        await journey.advance()
        XCTAssertEqual(journey.currentPrompt?.id, "q.target_date")
        await journey.goBack()
        XCTAssertEqual(journey.currentPrompt?.id, "q.start_date")
        await journey.goBack()
        XCTAssertEqual(journey.phase, .proposals)
        XCTAssertEqual(journey.selectedIDs, ["p.sport.training"], "the choice is kept")
    }

    func testBackAcrossProposalsShowsTheEarlierQuestionsAgain() async throws {
        let journey = makeJourney(try makeEnv())
        await startQuestions(journey, ["p.sport.training", "p.sport.registration"])
        for _ in 0..<6 { await journey.advance() }
        XCTAssertEqual(journey.currentProposal?.id, "p.sport.registration")
        await journey.goBack()
        XCTAssertEqual(journey.currentProposal?.id, "p.sport.training")
        XCTAssertEqual(journey.currentPrompt?.id, "q.session_minutes")
    }

    // MARK: 3. Preview and validation

    private func reachPreview(_ journey: PlanJourneyModel, _ ids: [String]) async {
        await startQuestions(journey, ids)
        var guardCount = 0
        while journey.phase == .questions && guardCount < 40 {
            await journey.advance()
            guardCount += 1
        }
    }

    func testReachingThePreviewWritesNothingToThePlanner() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        await reachPreview(journey, ["p.sport.training", "p.sport.weekly_review"])
        XCTAssertEqual(journey.phase, .preview)
        XCTAssertFalse(try XCTUnwrap(journey.preview).isEmpty)
        XCTAssertTrue(try env.taskStore.allTasks().isEmpty)
        XCTAssertTrue(try env.planStore.plans().isEmpty)
        XCTAssertNotNil(journey.templateID)
    }

    func testValidatingCreatesThePlanOnceOnly() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        await reachPreview(journey, ["p.sport.training"])
        let expected = try XCTUnwrap(journey.preview).program.occurrences.count
        let plan = try journey.validate()
        XCTAssertEqual(journey.phase, .finished)
        XCTAssertEqual(try env.taskStore.planTasks(planID: plan.id).count, expected)
        let again = try journey.validate()
        XCTAssertEqual(again.id, plan.id)
        XCTAssertEqual(try env.taskStore.allTasks().count, expected)
        XCTAssertEqual(try env.planStore.plans().count, 1)
    }

    func testEditsAndAdjustmentsChangeThePreviewOnly() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        await reachPreview(journey, ["p.sport.training"])
        let base = try XCTUnwrap(journey.preview)
        let first = try XCTUnwrap(base.program.occurrences.first)

        journey.removeOccurrence(key: first.key)
        XCTAssertEqual(try XCTUnwrap(journey.preview).program.occurrences.count, base.program.occurrences.count - 1)

        XCTAssertEqual(journey.moveOccurrence(key: "p.sport.training|w0s1", to: Fixtures.nextMonday.adding(days: 2)), .allowed)
        XCTAssertEqual(journey.moveOccurrence(key: "p.sport.training|w0s1", to: Fixtures.nextMonday.adding(days: -9)), .beforeStart)

        journey.addSessions()
        XCTAssertGreaterThan(try XCTUnwrap(journey.preview).program.occurrences.count, base.program.occurrences.count - 1)
        journey.makeLighter()
        XCTAssertEqual(journey.adjustments, PlanAdjustments(lighter: 1, extraSessions: 1))
        XCTAssertTrue(try env.taskStore.allTasks().isEmpty, "still nothing written")
    }

    func testAnAdjustmentLimitIsRespected() async throws {
        let journey = makeJourney(try makeEnv())
        await reachPreview(journey, ["p.sport.training"])
        for _ in 0..<10 { journey.makeLighter(); journey.addSessions() }
        XCTAssertEqual(journey.adjustments, PlanAdjustments(lighter: PlanAdjustments.maxLighter, extraSessions: PlanAdjustments.maxExtraSessions))
        XCTAssertFalse(journey.canMakeLighter)
        XCTAssertFalse(journey.canAddSessions)
    }

    func testABlockThatDoesNotFitCanTakeTheSuggestedDay() async throws {
        let env = try makeEnv()
        let busy = CalendarDay(year: 2026, month: 12, day: 29)
        // From 07:00 to 22:00, in two blocks (a block is at most 10 hours long).
        try env.taskStore.createBlock(
            title: "Matin", plannedDate: busy.startOfDay(calendar: Fixtures.paris), startMinute: 7 * 60, minutes: 600,
            iconRaw: nil, colorRaw: nil)
        try env.taskStore.createBlock(
            title: "Soir", plannedDate: busy.startOfDay(calendar: Fixtures.paris), startMinute: 17 * 60, minutes: 300,
            iconRaw: nil, colorRaw: nil)
        let journey = makeJourney(env)
        await reachPreview(journey, ["p.sport.training"])
        let unplaced = try XCTUnwrap(journey.preview).unplaced
        XCTAssertEqual(unplaced.count, 1)
        let key = try XCTUnwrap(unplaced.first).occurrence.key
        XCTAssertEqual(journey.acceptSuggestion(for: key), .allowed)
        XCTAssertTrue(try XCTUnwrap(journey.preview).unplaced.isEmpty)
    }

    func testBackFromThePreviewReturnsToTheLastQuestion() async throws {
        let journey = makeJourney(try makeEnv())
        await reachPreview(journey, ["p.sport.training"])
        await journey.goBack()
        XCTAssertEqual(journey.phase, .questions)
        XCTAssertEqual(journey.currentPrompt?.id, "q.session_minutes")
    }

    func testAProposalWithNothingToAskGoesStraightToThePreview() async throws {
        let journey = makeJourney(try makeEnv())
        await journey.loadProposals()
        journey.toggle("p.sport.weekly_review")
        // Everything this proposal could ask is already settled.
        journey.setAnswer(.choice("sun"), for: "q.weekly_review_day")
        journey.setAnswer(.choice("evening"), for: "q.time_of_day")
        await journey.confirmProposals()
        XCTAssertEqual(journey.phase, .preview)
    }

    // MARK: Other idea, resume, determinism

    func testAnotherIdeaIsKeptAsASimpleTask() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        let task = try journey.addOtherIdea("  Trouver   un   club  ")
        XCTAssertEqual(task.title, "Trouver un club")
        XCTAssertNil(task.plannedDate)
        XCTAssertThrowsError(try journey.addOtherIdea("   "))
    }

    func testAnInterruptedJourneyCanBeResumed() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        await startQuestions(journey, ["p.sport.training", "p.sport.rest"])
        journey.setAnswer(.number(4), for: "q.level")
        await journey.advance()
        await journey.advance()
        let saved = journey.snapshot
        let data = try JSONEncoder().encode(saved)
        let decoded = try JSONDecoder().decode(JourneySnapshot.self, from: data)

        let resumed = makeJourney(env)
        await resumed.restore(decoded)
        XCTAssertEqual(resumed.phase, .questions)
        XCTAssertEqual(resumed.selectedIDs, journey.selectedIDs)
        XCTAssertEqual(resumed.currentProposal?.id, journey.currentProposal?.id)
        XCTAssertEqual(resumed.currentPrompt?.id, journey.currentPrompt?.id)
        XCTAssertEqual(resumed.answers, journey.answers)
    }

    func testAResumedPreviewKeepsItsEdits() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        await reachPreview(journey, ["p.sport.training"])
        let key = try XCTUnwrap(journey.preview?.program.occurrences.first).key
        journey.removeOccurrence(key: key)
        journey.makeLighter()
        let resumed = makeJourney(env)
        await resumed.restore(journey.snapshot)
        XCTAssertEqual(resumed.phase, .preview)
        XCTAssertEqual(resumed.adjustments.lighter, 1)
        XCTAssertFalse(try XCTUnwrap(resumed.preview).program.occurrences.contains { $0.key == key })
    }

    func testASnapshotOfAnotherGoalIsIgnored() async throws {
        let env = try makeEnv()
        let journey = makeJourney(env)
        await startQuestions(journey, ["p.sport.training"])
        let other = makeJourney(env, goal: "réviser mon examen")
        await other.restore(journey.snapshot)
        XCTAssertEqual(other.phase, .proposals)
        XCTAssertNil(other.familyID)
    }

    func testTheSameChoicesGiveTheSamePreview() async throws {
        let env = try makeEnv()
        let first = makeJourney(env)
        let second = makeJourney(env)
        await reachPreview(first, ["p.sport.training", "p.sport.meals"])
        await reachPreview(second, ["p.sport.training", "p.sport.meals"])
        XCTAssertEqual(first.preview, second.preview)
    }

    func testAnInvalidAISelectorChangesNothingForThePerson() async throws {
        struct Inventing: PlanSelector {
            func selectProposals(_ request: ProposalRequest, bank: Bank) async -> ProposalSelection {
                ProposalSelection(familyID: "sport_endurance", proposalIDs: ["x.y", "x.z", "x.w"])
            }
            func selectQuestions(_ request: QuestionRequest, bank: Bank) async -> QuestionSelection {
                QuestionSelection(choices: [QuestionChoice(questionID: "q.made_up")])
            }
            func selectTemplate(_ request: TemplateRequest, bank: Bank) async -> String? { "t.made_up" }
        }
        let env = try makeEnv()
        let plain = makeJourney(env)
        let guarded = makeJourney(env, selector: GuardedPlanSelector(primary: Inventing()))
        await reachPreview(plain, ["p.sport.training"])
        await reachPreview(guarded, ["p.sport.training"])
        XCTAssertEqual(plain.offered, guarded.offered)
        XCTAssertEqual(plain.preview, guarded.preview)
    }
}
