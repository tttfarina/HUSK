import XCTest
import PlannerCore
import TaskCore
@testable import AdaptationCore

final class ClassificationAndLoadTests: XCTestCase {
    private let today = day(0)

    // MARK: Commitment or flexible

    func testAFixedHourIsACommitment() {
        XCTAssertEqual(TaskClassifier.nature(of: snap("A", start: 14 * 60), on: today, calendar: testCalendar), .commitment)
    }

    func testADeadlineTodayOrBeforeIsACommitment() {
        XCTAssertEqual(TaskClassifier.nature(of: snap("A", due: today), on: today, calendar: testCalendar), .commitment)
        XCTAssertEqual(TaskClassifier.nature(of: snap("A", due: day(0).addingTimeInterval(18 * 3600)), on: today, calendar: testCalendar), .commitment)
        XCTAssertEqual(TaskClassifier.nature(of: snap("A", due: day(-1)), on: today, calendar: testCalendar), .commitment)
        XCTAssertEqual(TaskClassifier.nature(of: snap("A", due: day(1)), on: today, calendar: testCalendar), .flexible)
    }

    func testUrgentAndImportantIsACommitment() {
        XCTAssertEqual(TaskClassifier.nature(of: snap("A", quadrant: .now), on: today, calendar: testCalendar), .commitment)
    }

    func testEverythingElseIsFlexible() {
        for quadrant in [PriorityQuadrant.plan, .quick, .later, .unclassified] {
            XCTAssertEqual(
                TaskClassifier.nature(of: snap("A", quadrant: quadrant), on: today, calendar: testCalendar), .flexible,
                quadrant.rawValue)
        }
    }

    func testOnlyAFixedHourIsNotADeadlineCommitment() {
        XCTAssertFalse(TaskClassifier.isDeadlineCommitment(snap("A", start: 600), on: today, calendar: testCalendar))
        XCTAssertTrue(TaskClassifier.isDeadlineCommitment(snap("A", start: 600, due: today), on: today, calendar: testCalendar))
    }

    // MARK: Demanding

    func testDemandingByDurationBoxOrDomain() {
        XCTAssertTrue(TaskClassifier.isDemanding(snap("A", minutes: 45), rules: testRules))
        XCTAssertFalse(TaskClassifier.isDemanding(snap("A", minutes: 44), rules: testRules))
        XCTAssertTrue(TaskClassifier.isDemanding(snap("A", minutes: 10, quadrant: .plan), rules: testRules))
        XCTAssertTrue(TaskClassifier.isDemanding(snap("A", minutes: 10, quadrant: .now), rules: testRules))
        XCTAssertFalse(TaskClassifier.isDemanding(snap("A", minutes: 10, quadrant: .quick), rules: testRules))
        XCTAssertTrue(TaskClassifier.isDemanding(snap("A", minutes: 10, domain: .work), rules: testRules))
        XCTAssertFalse(TaskClassifier.isDemanding(snap("A", minutes: 10, domain: .shopping), rules: testRules))
    }

    // MARK: The gauge at its thresholds

    func testTheGaugeAtItsThresholds() {
        func level(_ planned: Int, available: Int = 100, demanding: Int = 0) -> DayLoadLevel {
            DayLoadGauge.level(plannedMinutes: planned, availableMinutes: available, demandingCount: demanding)
        }
        XCTAssertEqual(level(0), .light)
        XCTAssertEqual(level(1), .light)
        XCTAssertEqual(level(40), .light, "40 % is still light")
        XCTAssertEqual(level(41), .balanced)
        XCTAssertEqual(level(80), .balanced, "80 % is still balanced")
        XCTAssertEqual(level(81), .heavy)
        XCTAssertEqual(level(200), .heavy)
    }

    func testDemandingTasksRaiseTheLevelByOne() {
        func level(_ planned: Int, _ demanding: Int) -> DayLoadLevel {
            DayLoadGauge.level(plannedMinutes: planned, availableMinutes: 100, demandingCount: demanding)
        }
        XCTAssertEqual(level(30, 2), .light)
        XCTAssertEqual(level(30, 3), .balanced)
        XCTAssertEqual(level(60, 2), .balanced)
        XCTAssertEqual(level(60, 3), .heavy)
        XCTAssertEqual(level(90, 5), .heavy)
        XCTAssertEqual(level(0, 5), .light, "nothing planned is always light")
    }

    func testNoTimeLeftWithSomethingPlannedIsHeavyButNeverBlocking() {
        XCTAssertEqual(DayLoadGauge.level(plannedMinutes: 30, availableMinutes: 0, demandingCount: 0), .heavy)
        XCTAssertEqual(DayLoadGauge.level(plannedMinutes: 0, availableMinutes: 0, demandingCount: 0), .light)
    }

    func testAvailableTimeFollowsTheProfileHoursAndTheClock() {
        let range = TimelineRange.default // 07:00 to 22:00
        XCTAssertEqual(DayLoadGauge.availableMinutes(on: day(1), now: friday10, calendar: testCalendar, range: range), 900,
                       "another day: all the hours")
        XCTAssertEqual(DayLoadGauge.availableMinutes(on: day(0), now: friday10, calendar: testCalendar, range: range), 720,
                       "today at 10:00: until 22:00")
        XCTAssertEqual(DayLoadGauge.availableMinutes(on: day(0), now: friday10.addingTimeInterval(-5 * 3600),
                                                     calendar: testCalendar, range: range), 900, "before the day starts")
        XCTAssertEqual(DayLoadGauge.availableMinutes(on: day(0), now: friday(hoursAfter10: 13), calendar: testCalendar, range: range), 0)
    }

    func testTheGaugeCountsOnlyWhatIsStillToDo() {
        let tasks = [
            snap("Open", minutes: 60),
            snap("Done", minutes: 60, state: .done),
            snap("Aside", minutes: 60, replan: true),
            snap("Tomorrow", minutes: 60, dayOffset: 1),
            snap("Unplanned", minutes: 60, dayOffset: nil),
            snap("Past block", minutes: 60, start: 8 * 60),      // 08:00-09:00, over at 10:00
            snap("Next block", minutes: 60, start: 15 * 60)
        ]
        let load = DayLoadGauge.evaluate(
            tasks: tasks, day: day(0), now: friday10, calendar: testCalendar, range: .default, rules: testRules)
        XCTAssertEqual(load.plannedMinutes, 120)
        XCTAssertEqual(load.availableMinutes, 720)
        XCTAssertEqual(load.percent, 16)
        XCTAssertEqual(load.level, .light)
        XCTAssertFalse(load.isEmpty)
    }

    func testAHeavyDayIsReportedAsHeavy() {
        let tasks = (0..<5).map { snap("T\($0)", minutes: 120, domain: .work) }
        let load = DayLoadGauge.evaluate(
            tasks: tasks, day: day(0), now: friday10, calendar: testCalendar, range: .default, rules: testRules)
        XCTAssertEqual(load.plannedMinutes, 600)
        XCTAssertEqual(load.percent, 83)
        XCTAssertEqual(load.level, .heavy)
        XCTAssertEqual(load.demandingCount, 5)
        XCTAssertEqual(load.barPercent, 83)
    }

    func testTheGaugeIsAFunctionOfItsInputsOnly() {
        let tasks = [snap("A", minutes: 200), snap("B", minutes: 90, domain: .work)]
        let first = DayLoadGauge.evaluate(
            tasks: tasks, day: day(0), now: friday10, calendar: testCalendar, range: .default, rules: testRules)
        let second = DayLoadGauge.evaluate(
            tasks: tasks.reversed(), day: day(0), now: friday10, calendar: testCalendar, range: .default, rules: testRules)
        XCTAssertEqual(first, second)
    }

    // MARK: Planner never uses more than 80 %

    func testThePlanningBudgetStopsAtEightyPercent() {
        XCTAssertEqual(DayLoadGauge.planningCap(availableMinutes: 900), 720)
        XCTAssertEqual(DayLoadGauge.remainingBudget(availableMinutes: 900, plannedMinutes: 600), 120)
        XCTAssertEqual(DayLoadGauge.remainingBudget(availableMinutes: 900, plannedMinutes: 720), 0)
        XCTAssertEqual(DayLoadGauge.remainingBudget(availableMinutes: 900, plannedMinutes: 800), 0)
        XCTAssertEqual(DayLoadGauge.remainingBudget(availableMinutes: 0, plannedMinutes: 0), 0)
        let tasks = [snap("A", minutes: 100)]
        XCTAssertEqual(
            DayLoadGauge.remainingBudget(tasks: tasks, on: day(0), now: friday10, calendar: testCalendar, range: .default),
            720 * 80 / 100 - 100)
    }

    // MARK: A break after a demanding block

    func testABreakIsSuggestedAfterADemandingBlockFollowedTooClosely() {
        let tasks = [
            snap("Long", minutes: 60, start: 9 * 60),                 // 09:00-10:00, demanding
            snap("Next", minutes: 30, start: 10 * 60 + 10),           // 10:10: 10 minutes later
            snap("Light", minutes: 20, start: 12 * 60),               // 12:00-12:20, not demanding
            snap("After", minutes: 20, start: 12 * 60 + 25),
            snap("Spaced", minutes: 60, start: 14 * 60),              // demanding, next is far
            snap("Far", minutes: 20, start: 16 * 60)
        ]
        let ids = DayLoadGauge.blocksNeedingABreak(tasks, rules: testRules)
        XCTAssertEqual(ids, [stableID("Long")])
    }

    func testTheLastBlockNeedsNoBreak() {
        XCTAssertTrue(DayLoadGauge.blocksNeedingABreak([snap("Long", minutes: 90, start: 9 * 60)], rules: testRules).isEmpty)
    }
}
