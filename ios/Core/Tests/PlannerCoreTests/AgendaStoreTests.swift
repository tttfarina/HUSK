import XCTest
import SwiftData
import TaskCore
@testable import PlannerCore

@MainActor
final class AgendaStoreTests: XCTestCase {
    private var container: ModelContainer?
    private let calendar = TestSupport.utc
    /// Friday 15 March 2024.
    private let today = TestSupport.day(2024, 3, 15)
    private var hour = 8

    private func makeAgenda(hour: Int = 8) throws -> AgendaStore {
        let container = try ModelContainer(
            for: TaskItem.self, TaskStep.self, RepeatSeries.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        self.hour = hour
        let now = { self.today.addingTimeInterval(TimeInterval(self.hour * 3600)) }
        return AgendaStore(
            store: TaskStore(context: container.mainContext, now: now), context: container.mainContext, now: now,
            calendar: calendar)
    }

    @discardableResult
    private func add(
        _ agenda: AgendaStore, _ title: String, _ period: DayPeriod = .morning, minutes: Int = 30, day: Int = 0,
        rule: RepeatRule? = nil
    ) throws -> TaskItem {
        var draft = TaskDraft(period: period, day: self.day(day))
        draft.title = title
        draft.minutes = minutes
        draft.frequency = rule?.frequency
        draft.weekdays = rule?.weekdays ?? []
        return try agenda.add(draft)
    }

    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

    private func plan(_ agenda: AgendaStore, day offset: Int = 0) throws -> [String] {
        try agenda.tasks(on: day(offset)).map { "\($0.title) \($0.startMinuteOfDay.map(String.init) ?? "-")" }
    }

    // MARK: Adding

    func testAddFindsAFreePlace() throws {
        let agenda = try makeAgenda()
        try add(agenda, "A", minutes: 60)
        try add(agenda, "B")
        try add(agenda, "C", .evening)
        try add(agenda, "D", .anytime)
        XCTAssertEqual(try plan(agenda), ["A 540", "B 600", "C 1140", "D -"])
    }

    func testNothingIsPutInThePast() throws {
        let agenda = try makeAgenda(hour: 15)
        try add(agenda, "A", .afternoon)
        XCTAssertEqual(try plan(agenda), ["A 900"])
    }

    // MARK: What comes next

    func testNextIsTheFirstTaskStillToStart() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A", minutes: 60)
        try add(agenda, "B")
        try add(agenda, "D", .anytime)
        let tasks = try agenda.tasks(on: today)
        func next(_ minute: Int) -> String? {
            TimeGauge.next(tasks: tasks, at: today.addingTimeInterval(TimeInterval(minute * 60)), calendar: calendar)?.title
        }
        XCTAssertEqual(next(500), "A")
        // A starts at 540: it is no longer "next".
        XCTAssertEqual(next(540), "B")
        XCTAssertNil(next(600))
        a.state = .done
        XCTAssertEqual(next(500), "B")
    }

    // MARK: Carrying

    func testCarryBeforeAnotherPushesTheNextOnes() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A", minutes: 60)
        try add(agenda, "B")
        let c = try add(agenda, "C", .evening, minutes: 45)
        // Between A and B: starts when A ends, B is pushed.
        let b = try agenda.tasks(on: today)[1]
        XCTAssertEqual(try agenda.move(c, to: .morning, on: today, before: b), 1)
        XCTAssertEqual(try plan(agenda), ["A 540", "C 600", "B 645"])
        // First of the morning: ends when A starts.
        XCTAssertEqual(try agenda.move(c, to: .morning, on: today, before: a), 0)
        XCTAssertEqual(try plan(agenda), ["C 495", "A 540", "B 645"])
    }

    func testCarryToAnotherDayAndToAnytime() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A")
        try agenda.move(a, to: .afternoon, on: day(2))
        XCTAssertEqual(try plan(agenda, day: 2), ["A 840"])
        try agenda.move(a, toDay: day(3))
        XCTAssertEqual(try plan(agenda, day: 3), ["A 840"])
        try agenda.move(a, to: .anytime, on: today)
        XCTAssertEqual(try plan(agenda), ["A -"])
    }

    func testDoneTasksAreNeverPushed() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A")
        let b = try add(agenda, "B")
        try agenda.store.setState(b, .done)
        XCTAssertEqual(try agenda.setMinutes(a, 90), 0)
        XCTAssertEqual(b.startMinuteOfDay, 570)
    }

    func testLongerTaskPushesUntilThereIsRoom() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A")
        try add(agenda, "B")
        try add(agenda, "C", .afternoon)
        XCTAssertEqual(try agenda.setMinutes(a, 60), 1)
        XCTAssertEqual(try plan(agenda), ["A 540", "B 600", "C 840"])
    }

    func testStaysInsideTheDay() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A", .evening, minutes: 300)
        for title in ["B", "C", "D"] { try add(agenda, title, .evening, minutes: 300) }
        try agenda.setMinutes(a, 480)
        for task in try agenda.tasks(on: today) { XCTAssertLessThan(task.startMinuteOfDay ?? 0, 1440) }
    }

    // MARK: Repeating

    func testRepeatedTaskIsWrittenAhead() throws {
        let agenda = try makeAgenda()
        try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: [0, 2])) // Monday, Wednesday: starts Monday 18
        XCTAssertTrue(try agenda.tasks(on: today).isEmpty)
        XCTAssertEqual(try plan(agenda, day: 3), ["Yoga 540"])
        XCTAssertEqual(try plan(agenda, day: 5), ["Yoga 540"])
        XCTAssertEqual(try agenda.store.allTasks().count, 17)
        try agenda.refreshSeries()
        XCTAssertEqual(try agenda.store.allTasks().count, 17)
        try agenda.refreshSeries(through: day(67))
        XCTAssertEqual(try agenda.store.allTasks().count, 19)
    }

    func testAChangeIsForThatDayUntilItIsAppliedToTheNextOnes() throws {
        let agenda = try makeAgenda()
        let first = try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: Set(0...6)))
        let second = try agenda.tasks(on: day(1))[0]
        try agenda.setMinutes(second, 45)
        try agenda.rename(second, "Étirements")
        let series = try XCTUnwrap(try agenda.allSeries()[try XCTUnwrap(second.seriesID)])
        XCTAssertEqual(try agenda.tasks(on: day(4))[0].title, "Yoga")
        XCTAssertTrue(series.differs(from: second))
        XCTAssertFalse(series.differs(from: first))
        try agenda.applyToFollowing(second)
        XCTAssertFalse(series.differs(from: second))
        XCTAssertEqual(first.title, "Yoga")
        XCTAssertEqual(first.estimatedMinutes, 30)
        XCTAssertEqual(try agenda.tasks(on: day(4))[0].title, "Étirements")
        XCTAssertEqual(try agenda.tasks(on: day(4))[0].estimatedMinutes, 45)
    }

    func testDeletedDayDoesNotComeBack() throws {
        let agenda = try makeAgenda()
        try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: Set(0...6)))
        try agenda.store.delete(try agenda.tasks(on: day(1))[0])
        try agenda.refreshSeries()
        XCTAssertTrue(try agenda.tasks(on: day(1)).isEmpty)
        XCTAssertEqual(try agenda.tasks(on: day(2)).count, 1)
    }

    func testStopRepeatingKeepsThePresentAndThePast() throws {
        let agenda = try makeAgenda()
        try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: Set(0...6)))
        let third = try agenda.tasks(on: day(2))[0]
        try agenda.setRule(third, nil)
        XCTAssertEqual(try agenda.store.allTasks().count, 3)
        XCTAssertTrue(try agenda.store.allTasks().allSatisfy { $0.seriesID == nil })
        XCTAssertTrue(try agenda.rules().isEmpty)
    }

    func testChangeTheRule() throws {
        let agenda = try makeAgenda()
        let task = try add(agenda, "Loyer")
        try agenda.setRule(task, RepeatRule(.monthly))
        XCTAssertEqual(try agenda.store.allTasks().count, 2)
        XCTAssertEqual(try agenda.rules()[try XCTUnwrap(task.seriesID)], RepeatRule(.monthly))
    }

    func testChangingTheDaysKeepsAChangeMadeForOneDayOutOfTheOthers() throws {
        let agenda = try makeAgenda()
        let first = try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: Set(0...6)))
        try agenda.setMinutes(first, 47)
        try agenda.setRule(first, RepeatRule(.weekly, weekdays: Set(0...5)))
        XCTAssertEqual(first.estimatedMinutes, 47)
        XCTAssertEqual(try agenda.tasks(on: day(1))[0].estimatedMinutes, 30)
    }

    func testStopAfterADeletedDay() throws {
        let agenda = try makeAgenda()
        try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: Set(0...6)))
        let third = try agenda.tasks(on: day(2))[0]
        let id = try XCTUnwrap(third.seriesID)
        try agenda.store.delete(third)
        try agenda.stopSeries(id, after: day(2))
        try agenda.refreshSeries()
        XCTAssertEqual(try agenda.store.allTasks().count, 2)
        XCTAssertTrue(try agenda.allSeries().isEmpty)
    }

    // MARK: Being late

    func testDelayMovesTheTaskOfTheMomentAndTheNextOnes() throws {
        let agenda = try makeAgenda()
        try add(agenda, "Finie") // 9:00
        let done = try add(agenda, "Faite") // 9:30
        try agenda.store.setState(done, .done)
        try add(agenda, "En cours", minutes: 60) // 9:30, the place of the task done is free
        try add(agenda, "Suite", .afternoon)
        try add(agenda, "Sans heure", .anytime)
        hour = 10
        let before = try agenda.tasks(on: today).map(\.startMinuteOfDay)
        XCTAssertEqual(try agenda.delayRest(by: 10), 2)
        for (task, old) in zip(try agenda.tasks(on: today), before) {
            let moves = ["En cours", "Suite"].contains(task.title)
            XCTAssertEqual(task.startMinuteOfDay, moves ? old.map { $0 + 10 } : old, task.title)
        }
    }

    func testDelayStaysInsideTheDay() throws {
        let agenda = try makeAgenda()
        let late = try add(agenda, "A", .evening)
        for _ in 0..<12 { try agenda.delayRest(by: 60) }
        XCTAssertEqual(late.startMinuteOfDay, 1435)
    }

    func testTheRestGoesToTomorrowButNotTheRepeatedTasks() throws {
        let agenda = try makeAgenda()
        try add(agenda, "A")
        try add(agenda, "B", .anytime)
        let done = try add(agenda, "C", .evening)
        try agenda.store.setState(done, .done)
        try add(agenda, "Yoga", .afternoon, rule: RepeatRule(.weekly, weekdays: Set(0...6)))
        XCTAssertEqual(try agenda.moveRestToTomorrow(), 2)
        XCTAssertEqual(try agenda.tasks(on: today).map(\.title), ["Yoga", "C"])
        XCTAssertEqual(try agenda.tasks(on: day(1)).map(\.title), ["A", "Yoga", "B"])
    }

    // MARK: Undo

    func testUndoPutsEverythingBack() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A", minutes: 60)
        let b = try add(agenda, "B")
        let before = try agenda.store.backup()
        try agenda.setMinutes(a, 120)
        try agenda.store.delete(b)
        try add(agenda, "Yoga", rule: RepeatRule(.weekly, weekdays: [1]))
        try agenda.store.restore(before)
        XCTAssertEqual(try plan(agenda), ["A 540", "B 600"])
        XCTAssertEqual(try agenda.store.allTasks().count, 2)
        XCTAssertTrue(try agenda.rules().isEmpty)
        XCTAssertEqual(try agenda.tasks(on: today)[1].id, b.id)
    }

    // MARK: Gauge

    func testReadingKeepsCurrentAndNextTogetherAcrossPauseAndCompletion() throws {
        let agenda = try makeAgenda()
        let first = try add(agenda, "A")
        let second = try add(agenda, "B")
        try add(agenda, "Unscheduled", .anytime)
        let tasks = try agenda.tasks(on: today)
        var gauge = TimeGauge()
        let start = today.addingTimeInterval(9 * 3600)
        let reading = gauge.reading(tasks: tasks, at: start, calendar: calendar)
        XCTAssertEqual(reading.currentTitle, "A")
        XCTAssertEqual(reading.nextTitle, "B")
        gauge.pause(at: start)
        XCTAssertEqual(gauge.reading(tasks: tasks, at: start.addingTimeInterval(30), calendar: calendar), reading)
        try agenda.store.setState(first, .done)
        let free = gauge.reading(tasks: tasks, at: start, calendar: calendar)
        XCTAssertNil(free.currentTitle)
        XCTAssertEqual(free.nextTitle, "B")
        XCTAssertFalse(gauge.isPaused)
        let last = gauge.reading(tasks: tasks, at: start.addingTimeInterval(1800), calendar: calendar)
        XCTAssertEqual(last.currentTitle, "B")
        XCTAssertNil(last.nextTitle)
        try agenda.store.setState(second, .done)
        XCTAssertNil(gauge.reading(tasks: tasks, at: start, calendar: calendar).nextTitle)
    }

    func testReadingUsesOnlyTheSelectedDaysTasks() throws {
        let agenda = try makeAgenda()
        try add(agenda, "Today")
        try add(agenda, "Tomorrow", day: 1)
        var gauge = TimeGauge()
        for offset in 0...1 {
            let date = day(offset)
            let tasks = try agenda.tasks(on: date)
            let reading = gauge.reading(tasks: tasks, at: date.addingTimeInterval(9 * 3600), calendar: calendar)
            XCTAssertEqual(reading.currentTitle, offset == 0 ? "Today" : "Tomorrow")
            XCTAssertNil(reading.nextTitle)
        }
    }

    func testGauge() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A", minutes: 60) // 9:00 - 10:00
        try add(agenda, "B", .afternoon)
        let tasks = try agenda.tasks(on: today)
        func at(_ h: Int, _ m: Int, _ s: Int = 0) -> Date { today.addingTimeInterval(TimeInterval(h * 3600 + m * 60 + s)) }
        var gauge = TimeGauge()
        XCTAssertEqual(gauge.state(tasks: tasks, at: at(8, 30), calendar: calendar), .free(left: 1800, share: 0.5))
        XCTAssertEqual(gauge.state(tasks: tasks, at: at(9, 15), calendar: calendar), .task(a.id, left: 2700, share: 0.75))
        gauge.pause(at: at(9, 15))
        XCTAssertEqual(gauge.state(tasks: tasks, at: at(9, 20), calendar: calendar), .task(a.id, left: 2700, share: 0.75))
        XCTAssertEqual(gauge.resume(at: at(9, 20, 30)), 5)
        XCTAssertFalse(gauge.isPaused)
        try agenda.setMinutes(a, 65)
        guard case .task(_, let left, _) = gauge.state(tasks: tasks, at: at(9, 20, 30), calendar: calendar) else {
            return XCTFail("no task at 9:20")
        }
        XCTAssertEqual(left, 2700, accuracy: 0.01)
        XCTAssertEqual(gauge.state(tasks: tasks, at: at(23, 0), calendar: calendar), .free(left: nil, share: 1))
        XCTAssertEqual(TimeGauge.clock(125), "2:05")
        XCTAssertEqual(TimeGauge.clock(3729), "1:02:09")
        XCTAssertEqual(TimeGauge.clock(-4), "0:00")
    }

    func testGaugeFollowsTheClockOnADayWithAClockChange() throws {
        let agenda = try makeAgenda()
        let a = try add(agenda, "A", minutes: 60) // 9:00 - 10:00
        let tasks = try agenda.tasks(on: today)
        var gauge = TimeGauge()
        // Sunday 31 March 2024: 2:00 becomes 3:00. Sunday 27 October 2024: 3:00 becomes 2:00.
        for (month, day) in [(3, 31), (10, 27)] {
            let date = TestSupport.date(2024, month, day, 9, 15, calendar: TestSupport.paris)
            XCTAssertEqual(
                gauge.state(tasks: tasks, at: date, calendar: TestSupport.paris), .task(a.id, left: 2700, share: 0.75))
        }
    }
}
