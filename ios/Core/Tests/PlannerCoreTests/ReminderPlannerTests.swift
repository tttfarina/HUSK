import XCTest
@testable import PlannerCore

final class ReminderPlannerTests: XCTestCase {
    private let calendar = TestSupport.utc
    private let today = TestSupport.day(2024, 3, 15)
    private var now: Date { today.addingTimeInterval(9 * 3600) }

    private func task(_ title: String, _ start: Int?, day: Int = 0, done: Bool = false) -> ReminderTask {
        ReminderTask(
            id: UUID(), title: title, day: calendar.date(byAdding: .day, value: day, to: today)!, startMinute: start,
            isDone: done)
    }

    private func plan(_ tasks: [ReminderTask], lead: Int = 0) -> [String] {
        ReminderPlanner.reminders(for: tasks, minutesBefore: lead, now: now, calendar: calendar).map {
            "\($0.title) \($0.moment.day!) \($0.moment.hour!):\($0.moment.minute!) -\($0.minutesBefore)"
        }
    }

    func testOnlyTasksToComeWithATime() {
        let tasks = [
            task("Demain", 480, day: 1), task("Midi", 720), task("Passée", 500), task("Sans heure", nil),
            task("Faite", 800, done: true), task("Maintenant", 540)
        ]
        XCTAssertEqual(plan(tasks), ["Midi 15 12:0 -0", "Demain 16 8:0 -0"])
    }

    func testBeforeTheStart() {
        XCTAssertEqual(plan([task("A", 720)], lead: 10), ["A 15 11:50 -10"])
        XCTAssertEqual(plan([task("Nuit", 5, day: 1)], lead: 15), ["Nuit 15 23:50 -15"])
    }

    func testTooLateToSayItBeforeIsSaidAtTheStart() {
        XCTAssertEqual(plan([task("A", 545)], lead: 10), ["A 15 9:5 -0"])
    }

    func testNeverMoreThanThePhoneKeeps() {
        let tasks = (1...100).map { task("T", 600, day: 101 - $0) }
        let reminders = ReminderPlanner.reminders(for: tasks, minutesBefore: 0, now: now, calendar: calendar)
        XCTAssertEqual(reminders.count, ReminderPlanner.maxWaiting)
        XCTAssertEqual(reminders.first?.taskID, tasks.last?.id, "the nearest first")
    }

    func testTheClockChangeKeepsTheHourOfTheTask() {
        // 31 March 2024 in Paris: 2:00 becomes 3:00.
        let paris = TestSupport.paris
        let day = TestSupport.date(2024, 3, 31, 0, 0, calendar: paris)
        let one = ReminderTask(id: UUID(), title: "A", day: day, startMinute: 540, isDone: false)
        let found = ReminderPlanner.reminders(for: [one], minutesBefore: 0, now: now, calendar: paris)
        XCTAssertEqual(found.first?.moment.hour, 9)
    }
}
