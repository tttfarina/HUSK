import XCTest
@testable import ProgressCore

final class ProgressStateTests: XCTestCase {
    func testStartsEmptyOnTheSeed() {
        let value = ProgressState()
        XCTAssertEqual(value.energy, 0)
        XCTAssertEqual(value.activeDays, 0)
        XCTAssertEqual(value.stage, .seed)
        XCTAssertNil(value.lastActiveDay)
        XCTAssertTrue(value.isEnabled)
    }

    func testFirstActionMakesTheDayActive() {
        var value = ProgressState()
        let update = value.record(.taskCompleted, on: noon(0), calendar: testCalendar)
        XCTAssertTrue(update.becameActiveDay)
        XCTAssertEqual(value.activeDays, 1)
        XCTAssertEqual(value.energy, GrowthRules.energyPerActiveDay)
        XCTAssertEqual(value.tasksCompleted, 1)
        XCTAssertEqual(value.stage, .sprout)
        XCTAssertTrue(update.didAdvance)
    }

    func testSeveralActionsTheSameDayGiveEnergyOnce() {
        var value = ProgressState()
        value.record(.taskCompleted, on: noon(0), calendar: testCalendar)
        let second = value.record(.timerCompleted(minutes: 25), on: noon(0).addingTimeInterval(3600), calendar: testCalendar)
        value.record(.planningDone, on: noon(0).addingTimeInterval(7200), calendar: testCalendar)
        XCTAssertFalse(second.becameActiveDay)
        XCTAssertEqual(value.activeDays, 1)
        XCTAssertEqual(value.energy, GrowthRules.energyPerActiveDay)
        XCTAssertEqual(value.focusMinutes, 25)
    }

    func testEachNewDayAddsOneActiveDay() {
        let value = state(afterTasksOnDays: [0, 1, 2, 3])
        XCTAssertEqual(value.activeDays, 4)
        XCTAssertEqual(value.energy, 4 * GrowthRules.energyPerActiveDay)
        XCTAssertEqual(value.tasksCompleted, 4)
    }

    func testStagesAreReachedAtTheThresholdsInActiveDays() {
        // 10 energy per day: stages at 1, 3, 6, 10, 15, 21 and 30 active days.
        let expectedDays = [1, 3, 6, 10, 15, 21, 30]
        var value = ProgressState()
        var reached: [GrowthStage: Int] = [:]
        for day in 0..<40 {
            let update = value.record(.taskCompleted, on: noon(day), calendar: testCalendar)
            if update.didAdvance { reached[update.stage] = value.activeDays }
        }
        XCTAssertEqual(reached.count, 7)
        for (offset, days) in expectedDays.enumerated() {
            XCTAssertEqual(reached[GrowthStage(rawValue: offset + 1)!], days)
        }
        XCTAssertEqual(value.stage, .fullBloom)
    }

    // MARK: Forgiveness, never a regression

    func testLongGapsChangeNothingAndGrowthResumes() {
        var value = state(afterTasksOnDays: [0, 1, 2])
        let before = value
        // Nothing recorded for 60 days: there is no call, so nothing can change. Growth just continues afterwards.
        value.record(.taskCompleted, on: noon(63), calendar: testCalendar)
        XCTAssertEqual(value.activeDays, before.activeDays + 1)
        XCTAssertEqual(value.energy, before.energy + GrowthRules.energyPerActiveDay)
        XCTAssertGreaterThanOrEqual(value.stage, before.stage)
    }

    func testRestingIsAPoseOnly() {
        let value = state(afterTasksOnDays: [0, 1])
        XCTAssertEqual(value.pose(now: noon(1), calendar: testCalendar), .awake)
        XCTAssertEqual(value.pose(now: noon(2), calendar: testCalendar), .awake)
        XCTAssertEqual(value.pose(now: noon(3), calendar: testCalendar), .resting)
        XCTAssertEqual(value.pose(now: noon(400), calendar: testCalendar), .resting)
        // Asking for the pose changes nothing and the stage is the same while resting.
        XCTAssertEqual(value.stage, state(afterTasksOnDays: [0, 1]).stage)
        XCTAssertEqual(value.energy, 20)
    }

    func testANewElementIsNeverResting() {
        XCTAssertEqual(ProgressState().pose(now: noon(500), calendar: testCalendar), .awake)
    }

    func testPlantNeverRegressesWhateverTheHistory() {
        // 20 deterministic histories with random gaps, repeated actions and dates going back in time.
        for seed in 1...20 {
            var generator = SeededGenerator(UInt64(seed))
            var value = ProgressState()
            var previous = value
            var day = 0
            for _ in 0..<200 {
                switch generator.next(4) {
                case 0: day += generator.next(30) + 1 // a gap of up to a month
                case 1: day = max(0, day - generator.next(5)) // the clock moves back
                default: break
                }
                let activity: ProgressActivity
                switch generator.next(3) {
                case 0: activity = .taskCompleted
                case 1: activity = .timerCompleted(minutes: generator.next(90))
                default: activity = .planningDone
                }
                value.record(activity, on: noon(day), calendar: testCalendar)
                XCTAssertGreaterThanOrEqual(value.energy, previous.energy)
                XCTAssertGreaterThanOrEqual(value.stage, previous.stage)
                XCTAssertGreaterThanOrEqual(value.activeDays, previous.activeDays)
                XCTAssertGreaterThanOrEqual(value.tasksCompleted, previous.tasksCompleted)
                XCTAssertGreaterThanOrEqual(value.focusMinutes, previous.focusMinutes)
                XCTAssertGreaterThanOrEqual(value.highestStage, previous.highestStage)
                previous = value
            }
        }
    }

    func testADateBeforeTheLastActiveDayAddsNoEnergy() {
        var value = state(afterTasksOnDays: [5])
        let update = value.record(.taskCompleted, on: noon(2), calendar: testCalendar)
        XCTAssertFalse(update.becameActiveDay)
        XCTAssertEqual(value.activeDays, 1)
        XCTAssertEqual(value.energy, GrowthRules.energyPerActiveDay)
        XCTAssertEqual(value.tasksCompleted, 2, "the task still counts, only the day is not counted twice")
    }

    func testAStageAlreadyReachedSurvivesNewThresholds() {
        // A saved element that reached "shrub" keeps it even if its energy is below the threshold of today.
        let value = ProgressState(energy: 10, highestStage: .shrub)
        XCTAssertEqual(value.stage, .shrub)
    }

    func testAnActionNeverLowersTheStage() {
        var value = ProgressState(energy: 10, highestStage: .shrub)
        value.record(.taskCompleted, on: noon(0), calendar: testCalendar)
        XCTAssertEqual(value.stage, .shrub)
    }

    // MARK: Determinism

    func testSameActionsGiveTheSameState() {
        func run() -> ProgressState {
            var generator = SeededGenerator(42)
            var value = ProgressState()
            for index in 0..<100 {
                value.record(generator.next(2) == 0 ? .taskCompleted : .timerCompleted(minutes: 10),
                             on: noon(index * 2), calendar: testCalendar)
            }
            return value
        }
        XCTAssertEqual(run(), run())
    }

    // MARK: Counters

    func testFocusMinutesAreClampedPerRun() {
        var value = ProgressState()
        value.record(.timerCompleted(minutes: 100_000), on: noon(0), calendar: testCalendar)
        XCTAssertEqual(value.focusMinutes, GrowthRules.maxMinutesPerRun)
        value.record(.timerCompleted(minutes: -5), on: noon(0), calendar: testCalendar)
        XCTAssertEqual(value.focusMinutes, GrowthRules.maxMinutesPerRun)
    }

    func testInitSanitizesNegativeValues() {
        let value = ProgressState(energy: -3, activeDays: -1, tasksCompleted: -9, focusMinutes: -2)
        XCTAssertEqual(value.energy, 0)
        XCTAssertEqual(value.activeDays, 0)
        XCTAssertEqual(value.tasksCompleted, 0)
        XCTAssertEqual(value.focusMinutes, 0)
    }

    // MARK: Choices

    func testChoosingTheElementLaterKeepsTheEnergy() {
        var value = state(afterTasksOnDays: [0, 1, 2])
        XCTAssertNil(value.element)
        value.element = .tree
        XCTAssertEqual(value.element, .tree)
        XCTAssertEqual(value.energy, 30)
        XCTAssertEqual(value.stage, .shoot)
    }

    func testTurnedOffNothingIsRecordedAndNothingIsRemoved() {
        var value = state(afterTasksOnDays: [0])
        value.isEnabled = false
        let update = value.record(.taskCompleted, on: noon(1), calendar: testCalendar)
        XCTAssertFalse(update.becameActiveDay)
        XCTAssertEqual(value.energy, GrowthRules.energyPerActiveDay)
        XCTAssertEqual(value.tasksCompleted, 1)
        value.isEnabled = true
        value.record(.taskCompleted, on: noon(1), calendar: testCalendar)
        XCTAssertEqual(value.activeDays, 2)
    }

    func testCodableRoundTrip() throws {
        var value = state(afterTasksOnDays: [0, 3, 4])
        value.element = .garden
        value.animatesGrowth = false
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(ProgressState.self, from: data), value)
    }

    func testProgressMatchesTheState() {
        let value = state(afterTasksOnDays: [0, 1])
        XCTAssertEqual(value.progress.stage, .sprout)
        XCTAssertEqual(value.progress.fraction, 0.5, accuracy: 0.0001)
    }
}
