import XCTest
import SwiftData
import TaskCore
@testable import ShoppingCore

@MainActor
final class CourseStoreTests: XCTestCase {
    private var container: ModelContainer?
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    /// Friday 15 March 2024, 10:00 UTC.
    private let today = Date(timeIntervalSince1970: 1_710_496_800)

    private func makeStore() throws -> (CourseStore, TaskStore) {
        let container = try ModelContainer(
            for: ShoppingItem.self, ShoppingTrip.self, ReadyList.self, TaskItem.self, TaskStep.self, RepeatSeries.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let tasks = TaskStore(context: container.mainContext, now: { self.today })
        let store = CourseStore(context: container.mainContext, taskStore: tasks, now: { self.today }, calendar: calendar)
        return (store, tasks)
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))!
    }

    private func texts(_ store: CourseStore, _ trip: ShoppingTrip? = nil) throws -> [String] {
        try store.items(of: trip).map { "\($0.name) \($0.quantityText(french: true))" }
    }

    private func dish(_ store: CourseStore, _ name: String, _ lines: [(String, Double, ShoppingUnit)]) throws -> ReadyList {
        try store.createList(
            name: name, isDish: true, lines: lines.map { ReadyLine(name: $0.0, amount: ShoppingAmount($0.1, $0.2)) })
    }

    // MARK: Products

    func testAddReadsQuantityAndType() throws {
        let (store, _) = try makeStore()
        let item = try store.add("2 kg de tomates cerises")
        XCTAssertEqual(item.name, "Tomates")
        XCTAssertEqual(item.kind, "cerises")
        XCTAssertEqual(item.quantityText(french: true), "2 kg")
    }

    func testEveryProductHasAQuantity() throws {
        let (store, _) = try makeStore()
        for name in ["Lait", "Tomates", "Truc inconnu"] {
            XCTAssertFalse(try store.add(name).quantityText(french: true).isEmpty, name)
        }
    }

    func testSameProductAddsUp() throws {
        let (store, _) = try makeStore()
        try store.add("500 g de farine")
        try store.add("250 g de farine")
        XCTAssertEqual(try texts(store), ["Farine 750 g"])
    }

    func testBlankIsRefused() throws {
        let (store, _) = try makeStore()
        XCTAssertThrowsError(try store.add("   "))
    }

    // MARK: Dishes

    func testDishesAddUpAndCanBeTakenBack() throws {
        let (store, _) = try makeStore()
        try store.add("200 g de riz")
        let curry = try dish(store, "Curry", [("Riz", 300, .gram), ("Oignons", 2, .piece)])
        let salad = try dish(store, "Salade", [("Riz", 100, .gram)])
        try store.put(curry)
        try store.put(salad)
        XCTAssertEqual(try texts(store), ["Riz 600 g", "Oignons 2"])
        XCTAssertTrue(try store.isIn(curry))
        try store.pull(curry)
        XCTAssertEqual(try texts(store), ["Riz 300 g"])
        try store.pull(salad)
        XCTAssertEqual(try texts(store), ["Riz 200 g"])
        XCTAssertFalse(try store.isIn(curry))
    }

    func testADishAddsToAQuantitySetByHand() throws {
        let (store, _) = try makeStore()
        try store.add("2 oignons")
        let curry = try dish(store, "Curry", [("Oignons", 3, .piece)])
        let soup = try dish(store, "Soupe", [("Oignons", 1, .piece)])
        try store.put(curry)
        try store.setAmount(try store.items(of: nil)[0], ShoppingAmount(6))
        try store.put(soup)
        XCTAssertEqual(try texts(store), ["Oignons 7"])
        try store.pull(curry)
        XCTAssertEqual(try texts(store), ["Oignons 4"])
    }

    func testADishAddsToAnotherDishSetByHand() throws {
        let (store, _) = try makeStore()
        let curry = try dish(store, "Curry", [("Oignons", 3, .piece)])
        let soup = try dish(store, "Soupe", [("Oignons", 4, .piece)])
        try store.put(curry)
        try store.setAmount(try store.items(of: nil)[0], ShoppingAmount(5))
        try store.put(soup)
        XCTAssertEqual(try texts(store), ["Oignons 7"])
    }

    func testPortionsFollowInTheList() throws {
        let (store, _) = try makeStore()
        let curry = try dish(store, "Curry", [("Riz", 200, .gram)])
        try store.put(curry)
        try store.edit(curry) { $0.servings = 6 }
        XCTAssertEqual(try texts(store), ["Riz 600 g"])
        try store.edit(curry) { $0.servings = 99 }
        XCTAssertEqual(curry.servings, 12)
    }

    func testProductAtHomeIsNotBought() throws {
        let (store, _) = try makeStore()
        let list = try store.createList(name: "Ménage", isDish: false, lines: [
            ReadyLine(name: "Éponges", amount: ShoppingAmount(2)),
            ReadyLine(name: "Lessive", amount: ShoppingAmount(1), isAtHome: true)
        ])
        try store.put(list)
        XCTAssertEqual(try texts(store), ["Éponges 2"])
    }

    func testKeepThePreparedListAsAReadyList() throws {
        let (store, _) = try makeStore()
        try store.add("3 savons")
        let list = try store.createList(name: "  hygiène ", isDish: false, lines: try store.linesOfPreparedList())
        XCTAssertEqual(list.name, "Hygiène")
        XCTAssertEqual(list.lines.map(\.name), ["Savons"])
        XCTAssertEqual(list.lines[0].amount.value, 3)
    }

    // MARK: Trips

    func testValidatedListLeavesAndIsPlanned() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        let trip = try XCTUnwrap(try store.validate(on: day(1), title: "Faire les courses"))
        XCTAssertTrue(try store.items(of: nil).isEmpty)
        XCTAssertEqual(try store.items(of: trip).count, 1)
        XCTAssertEqual(try store.plannedTrips().map(\.id), [trip.id])
        let task = try XCTUnwrap(try tasks.allTasks().first)
        XCTAssertEqual(task.title, "Faire les courses")
        XCTAssertEqual(task.plannedDate, day(1))
    }

    func testEmptyListIsNotValidated() throws {
        let (store, tasks) = try makeStore()
        XCTAssertNil(try store.validate(on: day(1), title: "Courses"))
        XCTAssertTrue(try tasks.allTasks().isEmpty)
    }

    func testValidateWithoutDayMakesNoTask() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        XCTAssertNil(try store.validate(on: nil, title: "Courses")?.day)
        XCTAssertTrue(try tasks.allTasks().isEmpty)
    }

    func testSecondListOfTheDayJoinsTheFirst() throws {
        let (store, tasks) = try makeStore()
        try store.add("500 g de riz")
        let first = try store.validate(on: day(1), title: "Courses")
        try store.add("250 g de riz")
        try store.add("Pain")
        let second = try store.validate(on: day(1), title: "Courses")
        XCTAssertEqual(first?.id, second?.id)
        XCTAssertEqual(try store.items(of: first).count, 2)
        XCTAssertEqual(try texts(store, first).first, "Riz 750 g")
        XCTAssertEqual(try tasks.allTasks().count, 1)
    }

    func testMoveATripMovesItsTaskAndMergesOnATakenDay() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        let trip = try XCTUnwrap(try store.validate(on: day(1), title: "Courses"))
        XCTAssertEqual(try store.move(trip, to: day(3), title: "Courses").id, trip.id)
        XCTAssertEqual(try tasks.allTasks().map(\.plannedDate), [day(3)])
        try store.add("Pain")
        let other = try XCTUnwrap(try store.validate(on: day(5), title: "Courses"))
        XCTAssertEqual(try store.move(trip, to: day(5), title: "Courses").id, other.id)
        XCTAssertEqual(try store.plannedTrips().count, 1)
        XCTAssertEqual(try store.items(of: other).count, 2)
        XCTAssertEqual(try tasks.allTasks().count, 1)
    }

    func testFinishKeepsWhatWasNotFound() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        try store.add("Pain")
        let trip = try XCTUnwrap(try store.validate(on: day(0), title: "Courses"))
        try store.toggle(try store.items(of: trip)[0])
        XCTAssertEqual(try store.finish(trip), 1)
        XCTAssertEqual(try store.pastTrips().map(\.id), [trip.id])
        XCTAssertTrue(try store.plannedTrips().isEmpty)
        XCTAssertEqual(try store.items(of: trip).map(\.name), ["Lait"])
        XCTAssertEqual(try store.items(of: nil).map(\.name), ["Pain"])
        XCTAssertEqual(try tasks.allTasks().map(\.state), [.done])
    }

    func testCopyLeavesTheTripAsItIs() throws {
        let (store, _) = try makeStore()
        try store.add("2 kg de tomates cerises")
        let trip = try XCTUnwrap(try store.validate(on: day(1), title: "Courses"))
        XCTAssertEqual(try store.copy(trip), 1)
        XCTAssertEqual(try texts(store), ["Tomates 2 kg"])
        XCTAssertEqual(try store.items(of: nil).first?.kind, "cerises")
        XCTAssertEqual(try store.items(of: trip).count, 1)
    }

    func testDeleteATripDeletesItsTask() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        let trip = try XCTUnwrap(try store.validate(on: day(1), title: "Courses"))
        try store.delete(trip)
        XCTAssertTrue(try store.plannedTrips().isEmpty)
        XCTAssertTrue(try tasks.allTasks().isEmpty)
    }

    func testUndoPutsEverythingBack() throws {
        let (store, tasks) = try makeStore()
        let curry = try dish(store, "Curry", [("Riz", 200, .gram)])
        try store.put(curry)
        try store.add("Pain")
        let before = try store.backup()
        try store.validate(on: day(1), title: "Courses")
        try store.deleteList(curry)
        try store.add("Lait")
        try store.restore(before)
        XCTAssertEqual(try texts(store), ["Riz 200 g", "Pain 1"])
        XCTAssertEqual(try store.readyLists().map(\.name), ["Curry"])
        XCTAssertEqual(try store.readyLists()[0].lines.count, 1)
        XCTAssertTrue(try store.plannedTrips().isEmpty)
        XCTAssertTrue(try tasks.allTasks().isEmpty)
    }

    func testSamplesAreOfferedOnceAndAreComplete() throws {
        for french in [true, false] {
            let (store, _) = try makeStore()
            try store.seedIfNeeded(french: french)
            let lists = try store.readyLists()
            XCTAssertEqual(lists.count, 11)
            XCTAssertEqual(lists.filter(\.isDish).count, 7)
            for list in lists {
                XCTAssertFalse(list.needed.isEmpty, list.name)
                XCTAssertTrue(list.lines.allSatisfy { $0.amount.value > 0 }, list.name)
            }
            try store.seedIfNeeded(french: french)
            XCTAssertEqual(try store.readyLists().count, 11)
        }
    }

    // MARK: Proposed day

    func testProposedDayFollowsTheHabit() {
        func date(_ offset: Int) -> Date { day(offset) }
        // Nothing known: tomorrow.
        XCTAssertEqual(CourseDay.suggested(past: [], taken: [], today: today, calendar: calendar), date(1))
        // Usually on Saturday (tomorrow), then the week after when it is taken.
        let past = [date(-6), date(-13), date(-3)]
        XCTAssertEqual(CourseDay.suggested(past: past, taken: [], today: today, calendar: calendar), date(1))
        XCTAssertEqual(CourseDay.suggested(past: past, taken: [date(1)], today: today, calendar: calendar), date(8))
        XCTAssertNil(CourseDay.suggested(past: past, taken: [date(1), date(8)], today: today, calendar: calendar))
    }

    func testATripFollowsItsTaskInTheCalendar() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        let trip = try XCTUnwrap(try store.validate(on: day(1), title: "Courses"))
        let task = try XCTUnwrap(try tasks.task(id: try XCTUnwrap(trip.taskID)))
        try tasks.setSchedule(task, plannedDate: day(3), startMinute: nil)
        try store.followCalendar()
        XCTAssertEqual(trip.day, day(3))
        try tasks.delete(task)
        try store.followCalendar()
        XCTAssertNil(trip.day)
        XCTAssertEqual(try store.items(of: trip).count, 1)
        // A new day makes a new task: the link to the deleted one is not in the way.
        try store.move(trip, to: day(2), title: "Courses")
        XCTAssertEqual(try tasks.allTasks().map(\.plannedDate), [day(2)])
    }

    func testUndoingTheDeletionOfTheTaskPutsTheTripBackOnItsDay() throws {
        let (store, tasks) = try makeStore()
        try store.add("Lait")
        let trip = try XCTUnwrap(try store.validate(on: day(1), title: "Courses"))
        let before = try tasks.backup()
        try tasks.delete(try XCTUnwrap(try tasks.allTasks().first))
        try store.followCalendar()
        XCTAssertNil(trip.day)
        try tasks.restore(before)
        try store.followCalendar()
        XCTAssertEqual(trip.day, day(1))
        try store.delete(trip)
        XCTAssertTrue(try tasks.allTasks().isEmpty)
    }
}

final class AmountTests: XCTestCase {
    func testText() {
        XCTAssertEqual(ShoppingAmount(1500, .gram).text(), "1,5 kg")
        XCTAssertEqual(ShoppingAmount(1500, .gram).text(french: false), "1.5 kg")
        XCTAssertEqual(ShoppingAmount(75, .centilitre).text(), "75 cl")
        XCTAssertEqual(ShoppingAmount(2, .pack).text(), "2 paquets")
        XCTAssertEqual(ShoppingAmount(1, .pack).text(french: false), "1 pack")
        XCTAssertEqual(ShoppingAmount(3).text(), "3")
    }

    func testStepsNeverReachZero() {
        for unit in ShoppingUnit.allCases {
            var amount = ShoppingAmount(unit.startValue, unit)
            for _ in 0..<60 { amount = amount.stepped(up: false) }
            XCTAssertGreaterThan(amount.value, 0, unit.rawValue)
        }
        XCTAssertEqual(ShoppingAmount(1000, .gram).stepped(up: true).value, 1500)
        XCTAssertEqual(ShoppingAmount(1000, .gram).stepped(up: false).value, 900)
    }

    func testReader() {
        func read(_ text: String) -> String? {
            ProductReader.read(text).map { "\($0.name)|\($0.amount?.text() ?? "-")|\($0.kind ?? "-")" }
        }
        XCTAssertEqual(read("500g de farine"), "Farine|500 g|-")
        XCTAssertEqual(read("1,5 L d'eau"), "Eau|1,5 L|-")
        XCTAssertEqual(read("3 bouteilles de jus"), "Jus|3 bouteilles|-")
        XCTAssertEqual(read("jus 3 bouteilles"), "Jus|3 bouteilles|-")
        XCTAssertEqual(read("oeufs x"), "Oeufs x|-|-")
        XCTAssertEqual(read("6x oeufs"), "Oeufs|6|-")
        XCTAssertEqual(read("7"), "7|-|-")
        XCTAssertNil(read("  "))
    }
}
