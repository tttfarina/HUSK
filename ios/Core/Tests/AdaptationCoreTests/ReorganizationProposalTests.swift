import XCTest
import IntentCore
import TaskCore
@testable import AdaptationCore

/// The reorganisation as a card to approve: nothing is applied without approval, "leave out" and "cancel" change
/// nothing, and the last approved action can be undone. The writes are those of the existing assistant engine.
@MainActor
final class ReorganizationProposalTests: XCTestCase {
    private struct Setup {
        let stores: Stores
        let engine: AssistantEngine
        let proposal: ReorganizationProposal
        let rapport: TaskItem
        let dossier: TaskItem
        let originalDay: Date
    }

    private func makeSetup() throws -> Setup {
        let stores = try Stores()
        let today = friday10
        let rapport = try stores.tasks.createOrganized(
            title: "Rapport", domain: .other, quadrant: .plan, estimatedMinutes: 90, plannedDate: today)
        let dossier = try stores.tasks.createOrganized(
            title: "Dossier", domain: .work, estimatedMinutes: 120, plannedDate: today)
        _ = try stores.tasks.createOrganized(
            title: "Courses", domain: .shopping, quadrant: .quick, estimatedMinutes: 20, plannedDate: today)
        let engine = try stores.engine()
        let result = ReorganizationPlanner.plan(
            for: .tired, tasks: try stores.snapshots(),
            context: ReorganizationContext(
                now: friday10, calendar: testCalendar, day: day(0), range: .default, rules: testRules))
        let plan = try expectPlan(result)
        return Setup(
            stores: stores, engine: engine, proposal: ReorganizationProposal(plan: plan), rapport: rapport,
            dossier: dossier, originalDay: today)
    }

    func testTheProposalIsPendingAndWritesNothing() throws {
        let setup = try makeSetup()
        XCTAssertEqual(setup.proposal.proposal.state, .pending)
        XCTAssertEqual(setup.proposal.proposal.cards.count, 2)
        XCTAssertEqual(setup.proposal.proposal.introKey, AdaptationMessage.proposalTired)
        XCTAssertTrue(setup.proposal.proposal.cards.allSatisfy { $0.kind == .planTask && $0.day == .tomorrow })
        XCTAssertEqual(setup.proposal.proposal.approveCount, 2)
        XCTAssertEqual(setup.rapport.plannedDate, setup.originalDay, "building the card moves nothing")
        XCTAssertEqual(setup.dossier.plannedDate, setup.originalDay)
        XCTAssertFalse(setup.engine.canUndoLast)
    }

    func testEveryCardHasAReasonOfTheBank() throws {
        let setup = try makeSetup()
        let bank = try loadAdaptationBank()
        for card in setup.proposal.proposal.cards {
            let reason = try XCTUnwrap(setup.proposal.reasonID(of: card))
            XCTAssertFalse(bank.text(reason, language: .fr).isEmpty)
            XCTAssertFalse(bank.text(reason, language: .en).isEmpty)
        }
    }

    func testApprovingMovesTheTasksToTomorrowAndKeepsTheOthers() throws {
        let setup = try makeSetup()
        let result = setup.engine.approve(setup.proposal.proposal)
        XCTAssertEqual(result.applied, 2)
        let tomorrow = day(1)
        XCTAssertTrue(testCalendar.isDate(try XCTUnwrap(setup.rapport.plannedDate), inSameDayAs: tomorrow))
        XCTAssertTrue(testCalendar.isDate(try XCTUnwrap(setup.dossier.plannedDate), inSameDayAs: tomorrow))
        let courses = try setup.stores.task("Courses")
        XCTAssertEqual(courses.plannedDate, setup.originalDay, "what was not proposed is not touched")
        XCTAssertEqual(setup.rapport.state, .todo, "a moved task is not done, not deleted")
    }

    func testCancelLeavesNoTrace() throws {
        let setup = try makeSetup()
        setup.engine.cancel(setup.proposal.proposal)
        XCTAssertEqual(setup.proposal.proposal.state, .cancelled)
        XCTAssertEqual(setup.rapport.plannedDate, setup.originalDay)
        XCTAssertEqual(setup.dossier.plannedDate, setup.originalDay)
        XCTAssertFalse(setup.engine.canUndoLast)
        // A cancelled proposal cannot be approved afterwards.
        XCTAssertEqual(setup.engine.approve(setup.proposal.proposal).applied, 0)
        XCTAssertEqual(setup.rapport.plannedDate, setup.originalDay)
    }

    func testALeftOutCardKeepsItsTaskAndItsPlace() throws {
        let setup = try makeSetup()
        let first = try XCTUnwrap(setup.proposal.proposal.cards.first { $0.title == "Rapport" })
        setup.proposal.proposal.setIncluded(first.id, false)
        XCTAssertEqual(setup.proposal.proposal.approveCount, 1)
        XCTAssertEqual(setup.proposal.preview().moved.map(\.title), ["Dossier"])
        XCTAssertTrue(setup.proposal.preview().stays.contains { $0.title == "Rapport" })
        setup.engine.approve(setup.proposal.proposal)
        XCTAssertEqual(setup.rapport.plannedDate, setup.originalDay)
        XCTAssertTrue(testCalendar.isDate(try XCTUnwrap(setup.dossier.plannedDate), inSameDayAs: day(1)))
    }

    func testTheDayOfACardCanBeChangedBeforeApproving() throws {
        let setup = try makeSetup()
        let card = try XCTUnwrap(setup.proposal.proposal.cards.first { $0.title == "Dossier" })
        setup.proposal.proposal.edit(card.id) { $0.day = .dayAfterTomorrow }
        setup.engine.approve(setup.proposal.proposal)
        XCTAssertTrue(testCalendar.isDate(try XCTUnwrap(setup.dossier.plannedDate), inSameDayAs: day(2)))
    }

    func testTheLastApprovalCanBeUndone() throws {
        let setup = try makeSetup()
        setup.engine.approve(setup.proposal.proposal)
        XCTAssertTrue(setup.engine.canUndo(setup.proposal.proposal))
        XCTAssertTrue(setup.engine.undoLast())
        XCTAssertEqual(setup.proposal.proposal.state, .undone)
        XCTAssertEqual(setup.rapport.plannedDate, setup.originalDay)
        XCTAssertEqual(setup.dossier.plannedDate, setup.originalDay)
    }

    func testApprovingTwiceDoesNotApplyTwice() throws {
        let setup = try makeSetup()
        setup.engine.approve(setup.proposal.proposal)
        let moved = setup.rapport.plannedDate
        setup.engine.approve(setup.proposal.proposal)
        XCTAssertEqual(setup.rapport.plannedDate, moved)
    }

    // MARK: The planner budget of the assistant

    func testPlanMyDayNeverFillsTheDay() throws {
        let stores = try Stores()
        // Tomorrow: 720 minutes allowed (80 % of 900). Five tasks of 200 minutes: only three fit.
        for index in 1...5 {
            try stores.tasks.createOrganized(title: "T\(index)", domain: .other, estimatedMinutes: 200)
        }
        let engine = try stores.engine()
        engine.planDayBudget = { target in
            DayLoadGauge.remainingBudget(
                tasks: (try? stores.snapshots()) ?? [], on: target, now: friday10, calendar: testCalendar, range: .default)
        }
        guard case .proposal(let proposal) = engine.handle("Prépare demain") else { return XCTFail("a proposal") }
        XCTAssertEqual(proposal.cards.count, 3)
    }

    func testPlanMyDayWithoutABudgetIsUnchanged() throws {
        let stores = try Stores()
        for index in 1...5 {
            try stores.tasks.createOrganized(title: "T\(index)", domain: .other, estimatedMinutes: 200)
        }
        let engine = try stores.engine()
        guard case .proposal(let proposal) = engine.handle("Prépare demain") else { return XCTFail("a proposal") }
        XCTAssertEqual(proposal.cards.count, 5)
    }

    func testPlanMyDayOnAFullDayExplainsInsteadOfOverfilling() throws {
        let stores = try Stores()
        try stores.tasks.createOrganized(title: "Huge", domain: .other, estimatedMinutes: 600)
        let engine = try stores.engine()
        engine.planDayBudget = { _ in 100 }
        guard case .info(let key) = engine.handle("Prépare demain") else { return XCTFail("an info") }
        XCTAssertEqual(key, "assistant.info.planDay.full")
    }
}
