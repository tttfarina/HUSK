import XCTest
import SwiftData
import OnboardingCore
import PlannerCore
import TaskCore
@testable import PlanCore

@MainActor
final class PlanStoreTests: XCTestCase {
    private var container: ModelContainer?
    private var bank: Bank!
    private let calendar = Fixtures.paris

    private final class Clock {
        var current: Date
        init(_ date: Date) { current = date }
    }

    private struct Env {
        let taskStore: TaskStore
        let planStore: PlanStore
        let clock: Clock
    }

    private func paris(_ month: Int, _ day: Int, _ hour: Int = 10, year: Int = 2026) -> Date {
        Fixtures.paris.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func makeEnv(now: Date? = nil) throws -> Env {
        bank = try Fixtures.bank()
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TaskItem.self, TaskStep.self, PlanRecord.self, configurations: config)
        self.container = container   // keep alive: the context does not retain it
        let clock = Clock(now ?? paris(12, 22))
        let taskStore = TaskStore(context: container.mainContext, now: { clock.current })
        let planStore = PlanStore(context: container.mainContext, taskStore: taskStore, calendar: calendar, now: { clock.current })
        return Env(taskStore: taskStore, planStore: planStore, clock: clock)
    }

    private func preview(_ env: Env, proposals: [String] = ["p.sport.training", "p.sport.weekly_review"], answers: [String: AnswerValue] = [:]) throws -> PlanPreview {
        let draft = PlanDraft(input: Fixtures.input(bank, proposals: proposals, answers: answers))
        let existing = try env.planStore.existingBlocks(from: Fixtures.nextMonday, days: 120)
        return draft.preview(existing: existing)
    }

    @discardableResult
    private func commit(_ env: Env, _ preview: PlanPreview, proposals: [String] = ["p.sport.training", "p.sport.weekly_review"]) throws -> PlanRecord {
        try env.planStore.commit(
            goalText: "faire un marathon", familyID: "sport_endurance", proposalIDs: proposals, answers: PlanAnswers(),
            templateID: nil, bankVersion: bank.version, preview: preview, language: .fr)
    }

    // MARK: Create

    func testCommitCreatesOneTaskPerOccurrenceLinkedToThePlan() throws {
        let env = try makeEnv()
        let preview = try preview(env)
        let plan = try commit(env, preview)
        let tasks = try env.taskStore.planTasks(planID: plan.id)
        XCTAssertEqual(tasks.count, preview.program.occurrences.count)
        XCTAssertTrue(tasks.allSatisfy { $0.planID == plan.id && $0.planOccurrenceKey != nil })
        XCTAssertEqual(Set(tasks.compactMap(\.planOccurrenceKey)), Set(preview.program.occurrences.map(\.key)))
        XCTAssertEqual(plan.state, .active)
        XCTAssertEqual(plan.startDay, Fixtures.nextMonday)
        XCTAssertEqual(plan.familyID, "sport_endurance")
        XCTAssertEqual(plan.proposalIDs, ["p.sport.training", "p.sport.weekly_review"])
        XCTAssertEqual(plan.program, preview.program)
        XCTAssertEqual(try env.planStore.plans().map(\.id), [plan.id])
    }

    func testBlocksAreRealPlannerBlocksOnTheRightDayAndTime() throws {
        let env = try makeEnv()
        let plan = try commit(env, try preview(env))
        let tasks = try env.taskStore.planTasks(planID: plan.id)
        let training = try XCTUnwrap(tasks.first { $0.title == "Endurance" })
        XCTAssertTrue(training.isPlannerBlock)
        XCTAssertEqual(training.blockIcon, .sport)
        let day = CalendarDay(date: try XCTUnwrap(training.plannedDate), calendar: calendar)
        XCTAssertEqual(day.weekday, .tue)
        XCTAssertEqual(training.plannedDate, day.startOfDay(calendar: calendar))
        XCTAssertEqual(training.startMinuteOfDay, 17 * 60)
        XCTAssertNotNil(training.plannerBlock)
    }

    func testTitlesFollowTheLanguage() throws {
        let env = try makeEnv()
        let plan = try env.planStore.commit(
            goalText: "run", familyID: "sport_endurance", proposalIDs: ["p.sport.training"], answers: PlanAnswers(),
            templateID: nil, bankVersion: 1, preview: try preview(env, proposals: ["p.sport.training"]), language: .en)
        let titles = Set(try env.taskStore.planTasks(planID: plan.id).map(\.title))
        XCTAssertTrue(titles.contains("Endurance"))
        XCTAssertTrue(titles.contains("Long session"))
    }

    func testPlainTasksHaveNoStartTime() throws {
        let env = try makeEnv()
        let preview = try preview(env, proposals: ["p.sport.registration"])
        let plan = try commit(env, preview, proposals: ["p.sport.registration"])
        let task = try XCTUnwrap(try env.taskStore.planTasks(planID: plan.id).first)
        XCTAssertNil(task.startMinuteOfDay)
        XCTAssertFalse(task.isPlannerBlock)
        XCTAssertNotNil(task.plannedDate)
    }

    func testNothingIsWrittenBeforeCommit() throws {
        let env = try makeEnv()
        _ = try preview(env)
        XCTAssertTrue(try env.taskStore.allTasks().isEmpty)
        XCTAssertTrue(try env.planStore.plans().isEmpty)
    }

    func testAnEmptyPlanIsRefusedAndWritesNothing() throws {
        let env = try makeEnv()
        let empty = try preview(env, proposals: [])
        XCTAssertThrowsError(try commit(env, empty)) { XCTAssertEqual($0 as? PlanError, .nothingToPlan) }
        XCTAssertTrue(try env.planStore.plans().isEmpty)
    }

    func testARefusedTaskLeavesNoPlanBehind() throws {
        let env = try makeEnv()
        var broken = try preview(env, proposals: ["p.sport.training"])
        var program = broken.program
        program.occurrences[0].durationMinutes = 0   // refused by the task store
        broken = PlanPreview(program: program, weeks: [], unplaced: [], guardrailsAdjusted: false)
        XCTAssertThrowsError(try commit(env, broken, proposals: ["p.sport.training"]))
        XCTAssertTrue(try env.taskStore.allTasks().isEmpty)
        XCTAssertTrue(try env.planStore.plans().isEmpty)
    }

    func testANewPlanNeverOverlapsAnExistingBlock() throws {
        let env = try makeEnv()
        let tuesday = CalendarDay(year: 2026, month: 12, day: 29)
        try env.taskStore.createBlock(
            title: "Dentiste", plannedDate: tuesday.startOfDay(calendar: calendar), startMinute: 17 * 60, minutes: 90,
            iconRaw: nil, colorRaw: nil)
        let preview = try preview(env, proposals: ["p.sport.training"])
        let first = try XCTUnwrap(preview.program.occurrences.first { $0.day == tuesday })
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(first.startMinute), 17 * 60 + 90)
    }

    func testTwoPlansDoNotOverlapEachOther() throws {
        let env = try makeEnv()
        try commit(env, try preview(env, proposals: ["p.sport.training"]), proposals: ["p.sport.training"])
        let second = try preview(env, proposals: ["p.sport.strength"])
        let blocks = try env.planStore.existingBlocks(from: Fixtures.nextMonday, days: 120)
        for item in second.program.occurrences {
            guard let start = item.startMinute else { continue }
            let probe = PlannerBlock(title: "", startMinute: start, durationMinutes: item.durationMinutes)
            XCTAssertFalse(blocks[item.day, default: []].contains { $0.overlaps(probe) }, item.key)
        }
    }

    // MARK: Delete

    func testDeletingAPlanRemovesFutureBlocksAndKeepsHistory() throws {
        let env = try makeEnv()
        let plan = try commit(env, try preview(env))
        let all = try env.taskStore.planTasks(planID: plan.id)
        // Two weeks into the plan: one past session was done, one past session was not, and one future one is done early.
        env.clock.current = paris(1, 12, year: 2027)
        let today = CalendarDay(year: 2027, month: 1, day: 12)
        let past = all.filter { CalendarDay(date: $0.plannedDate!, calendar: calendar) < today }
        let future = all.filter { CalendarDay(date: $0.plannedDate!, calendar: calendar) >= today }
        XCTAssertFalse(past.isEmpty)
        XCTAssertFalse(future.isEmpty)
        try env.taskStore.setState(past[0], .done)
        let doneEarly = future[0]
        try env.taskStore.setState(doneEarly, .done)
        let startedID = future[1].id
        try env.taskStore.setState(future[1], .inProgress)

        let removed = try env.planStore.removePlan(plan)
        XCTAssertEqual(removed, future.count - 2)
        let left = try env.taskStore.planTasks(planID: plan.id)
        XCTAssertEqual(left.count, past.count + 2)
        XCTAssertTrue(left.contains { $0.id == doneEarly.id })
        XCTAssertTrue(left.contains { $0.id == startedID })
        XCTAssertTrue(past.allSatisfy { task in left.contains { $0.id == task.id } }, "the past is history: kept")
        XCTAssertEqual(plan.state, .removed)
        XCTAssertTrue(try env.planStore.plans().isEmpty)
    }

    func testDeletingAPlanLeavesOtherTasksAlone() throws {
        let env = try makeEnv()
        let other = try env.taskStore.create(title: "Appeler Marie", plannedDate: nil)
        let block = try env.taskStore.createBlock(
            title: "RDV", plannedDate: CalendarDay(year: 2027, month: 1, day: 5).startOfDay(calendar: calendar),
            startMinute: 600, minutes: 30, iconRaw: nil, colorRaw: nil)
        let plan = try commit(env, try preview(env))
        try env.planStore.removePlan(plan)
        let ids = Set(try env.taskStore.allTasks().map(\.id))
        XCTAssertEqual(ids, [other.id, block.id])
    }

    // MARK: Pause and resume

    func testPauseTakesFutureBlocksOutAndResumeShiftsThem() throws {
        let env = try makeEnv()
        let plan = try commit(env, try preview(env))
        let total = try env.taskStore.planTasks(planID: plan.id).count
        env.clock.current = paris(1, 12, year: 2027)
        let pausedDay = CalendarDay(year: 2027, month: 1, day: 12)
        let before = try env.taskStore.planTasks(planID: plan.id)
        let futureBefore = before.filter { CalendarDay(date: $0.plannedDate!, calendar: calendar) >= pausedDay }
        let firstFuture = try XCTUnwrap(futureBefore.compactMap { CalendarDay(date: $0.plannedDate!, calendar: calendar) }.min())

        try env.planStore.pause(plan)
        XCTAssertEqual(plan.state, .paused)
        XCTAssertEqual(try env.taskStore.planTasks(planID: plan.id).count, total - futureBefore.count)
        XCTAssertEqual(plan.pausedKeys.count, futureBefore.count)
        XCTAssertThrowsError(try env.planStore.pause(plan)) { XCTAssertEqual($0 as? PlanError, .notActive) }

        env.clock.current = paris(1, 26, year: 2027)   // two weeks later
        let unplaced = try env.planStore.resume(plan)
        XCTAssertTrue(unplaced.isEmpty)
        XCTAssertEqual(plan.state, .active)
        XCTAssertTrue(plan.pausedKeys.isEmpty)
        let after = try env.taskStore.planTasks(planID: plan.id)
        XCTAssertEqual(after.count, total)
        let firstAfter = try XCTUnwrap(after.compactMap { CalendarDay(date: $0.plannedDate!, calendar: calendar) }.filter { $0 >= pausedDay }.min())
        XCTAssertEqual(firstAfter, firstFuture.adding(days: 14))
        XCTAssertThrowsError(try env.planStore.resume(plan)) { XCTAssertEqual($0 as? PlanError, .notPaused) }
    }

    func testAPausedPlanCanBeDeleted() throws {
        let env = try makeEnv()
        let plan = try commit(env, try preview(env))
        env.clock.current = paris(1, 12, year: 2027)
        try env.planStore.pause(plan)
        try env.planStore.removePlan(plan)
        XCTAssertEqual(plan.state, .removed)
        XCTAssertTrue(plan.pausedKeys.isEmpty)
    }
}
