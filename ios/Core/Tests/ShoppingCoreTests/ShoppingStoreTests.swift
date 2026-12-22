import XCTest
import SwiftData
import TaskCore
@testable import ShoppingCore

@MainActor
final class ShoppingStoreTests: XCTestCase {
    private var container: ModelContainer?
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let day = Date(timeIntervalSince1970: 1_710_496_800)

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_700_000_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private func makeStores() throws -> (ShoppingStore, TaskStore) {
        let container = try ModelContainer(
            for: ShoppingItem.self, TaskItem.self, TaskStep.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let clock = Clock()
        let context = container.mainContext
        return (ShoppingStore(context: context, now: { clock.tick() }),
                TaskStore(context: context, now: { clock.tick() }))
    }

    private func names(_ store: ShoppingStore) throws -> [String] { try store.allItems().map(\.name) }

    // MARK: Adding

    func testPasteSeveralLinesCreatesSeveralItems() throws {
        let (store, _) = try makeStores()
        let result = try store.add(text: "lait\npain\n\nœufs")
        XCTAssertEqual(result.addedIDs.count, 3)
        XCTAssertEqual(try names(store), ["lait", "pain", "œufs"])
    }

    func testEmptyPasteThrowsAndChangesNothing() throws {
        let (store, _) = try makeStores()
        XCTAssertThrowsError(try store.add(text: "  \n ")) {
            XCTAssertEqual($0 as? ShoppingError, .nothingToAdd)
        }
        XCTAssertTrue(try store.allItems().isEmpty)
    }

    func testOnlyTooLongLinesThrows() throws {
        let (store, _) = try makeStores()
        XCTAssertThrowsError(try store.add(text: String(repeating: "a", count: 101)))
        XCTAssertTrue(try store.allItems().isEmpty)
    }

    func testTooLongLineIsSkippedOthersAdded() throws {
        let (store, _) = try makeStores()
        let result = try store.add(text: "lait\n" + String(repeating: "a", count: 101))
        XCTAssertEqual(result.addedIDs.count, 1)
        XCTAssertEqual(result.skippedCount, 1)
    }

    func testDuplicateInsidePasteAddedOnce() throws {
        let (store, _) = try makeStores()
        let result = try store.add(text: "Lait\nlait\nLAIT ")
        XCTAssertEqual(result.addedIDs.count, 1)
        XCTAssertEqual(result.duplicateCount, 2)
    }

    func testDuplicateOfExistingItemIsNotAdded() throws {
        let (store, _) = try makeStores()
        try store.add(text: "crème fraîche")
        let result = try store.add(text: "Creme fraiche")
        XCTAssertEqual(result.addedIDs.count, 0)
        XCTAssertEqual(result.duplicateCount, 1)
        XCTAssertEqual(try store.allItems().count, 1)
    }

    func testReAddingACheckedItemBringsItBack() throws {
        let (store, _) = try makeStores()
        try store.add(text: "lait\npain")
        let milk = try XCTUnwrap(try store.allItems().first)
        try store.toggle(milk)
        let result = try store.add(text: "lait")
        XCTAssertEqual(result.revivedIDs, [milk.id])
        XCTAssertFalse(milk.isChecked)
        XCTAssertNil(milk.checkedAt)
        XCTAssertEqual(try names(store), ["pain", "lait"])
        XCTAssertEqual(try store.allItems().count, 2)
    }

    func testQuantityIsParsedFromThePaste() throws {
        let (store, _) = try makeStores()
        try store.add(text: "2x lait")
        let item = try XCTUnwrap(try store.allItems().first)
        XCTAssertEqual(item.name, "lait")
        XCTAssertEqual(item.quantity, "2")
    }

    func testSafetyLimitOnItemCount() throws {
        let (store, _) = try makeStores()
        let big = (0..<(ShoppingLimits.maxItems + 5)).map { "article \($0)" }.joined(separator: "\n")
        let result = try store.add(text: big)
        XCTAssertEqual(result.addedIDs.count, ShoppingLimits.maxItems)
        XCTAssertEqual(result.skippedCount, 5)
    }

    // MARK: Ticking and order

    func testCheckedItemsGoToTheBottomAndComeBackInPlace() throws {
        let (store, _) = try makeStores()
        try store.add(text: "a\nb\nc")
        let items = try store.allItems()
        try store.toggle(items[0])
        XCTAssertEqual(try names(store), ["b", "c", "a"])
        XCTAssertNotNil(items[0].checkedAt)
        try store.toggle(items[0])
        XCTAssertEqual(try names(store), ["a", "b", "c"])
        XCTAssertNil(items[0].checkedAt)
    }

    func testCheckedItemsKeepTheirOwnOrder() throws {
        let (store, _) = try makeStores()
        try store.add(text: "a\nb\nc\nd")
        let items = try store.allItems()
        try store.toggle(items[2])
        try store.toggle(items[0])
        XCTAssertEqual(try names(store), ["b", "d", "a", "c"])
    }

    func testClearCheckedRemovesOnlyCheckedAndCounts() throws {
        let (store, _) = try makeStores()
        try store.add(text: "a\nb\nc")
        let items = try store.allItems()
        try store.toggle(items[0])
        try store.toggle(items[1])
        XCTAssertEqual(try store.clearChecked(), 2)
        XCTAssertEqual(try names(store), ["c"])
        XCTAssertEqual(try store.clearChecked(), 0)
    }

    func testCheckByIds() throws {
        let (store, _) = try makeStores()
        let result = try store.add(text: "a\nb")
        try store.check(ids: result.addedIDs)
        XCTAssertTrue(try store.allItems().allSatisfy(\.isChecked))
    }

    // MARK: Editing

    func testUpdateNameAndQuantity() throws {
        let (store, _) = try makeStores()
        try store.add(text: "lait")
        let item = try XCTUnwrap(try store.allItems().first)
        try store.update(item, name: "  lait   entier ", quantity: " 2 L ")
        XCTAssertEqual(item.name, "lait entier")
        XCTAssertEqual(item.quantity, "2 L")
        try store.update(item, name: "lait", quantity: "   ")
        XCTAssertNil(item.quantity)
    }

    func testUpdateRefusalsKeepTheItem() throws {
        let (store, _) = try makeStores()
        try store.add(text: "lait")
        let item = try XCTUnwrap(try store.allItems().first)
        XCTAssertThrowsError(try store.update(item, name: " ", quantity: nil)) {
            XCTAssertEqual($0 as? ShoppingError, .emptyName)
        }
        XCTAssertThrowsError(try store.update(item, name: String(repeating: "a", count: 101), quantity: nil)) {
            XCTAssertEqual($0 as? ShoppingError, .nameTooLong)
        }
        XCTAssertThrowsError(try store.update(item, name: "lait", quantity: String(repeating: "1", count: 21))) {
            XCTAssertEqual($0 as? ShoppingError, .quantityTooLong)
        }
        XCTAssertEqual(item.name, "lait")
        XCTAssertNil(item.quantity)
    }

    func testDeleteItem() throws {
        let (store, _) = try makeStores()
        try store.add(text: "a\nb")
        try store.delete(try XCTUnwrap(try store.allItems().first))
        XCTAssertEqual(try names(store), ["b"])
    }

    // MARK: View model, "Add to my day"

    private func makeModel() throws -> (ShoppingViewModel, TaskStore) {
        let (store, taskStore) = try makeStores()
        return (ShoppingViewModel(store: store, taskStore: taskStore, now: { self.day }, calendar: calendar), taskStore)
    }

    func testViewModelAddReportsAndSplitsLists() throws {
        let (model, _) = try makeModel()
        XCTAssertTrue(model.add("a\nb\nc"))
        XCTAssertEqual(model.lastAdd?.addedIDs.count, 3)
        model.toggle(try XCTUnwrap(model.items.first))
        XCTAssertEqual(model.toBuy.count, 2)
        XCTAssertEqual(model.checked.count, 1)
        model.clearChecked()
        XCTAssertEqual(model.items.count, 2)
    }

    func testViewModelBlankInputSetsErrorWithoutSaveFailure() throws {
        let (model, _) = try makeModel()
        XCTAssertFalse(model.add("  "))
        XCTAssertEqual(model.lastError, .nothingToAdd)
        XCTAssertFalse(model.saveFailed)
    }

    func testViewModelOnlyDuplicatesReturnsFalse() throws {
        let (model, _) = try makeModel()
        model.add("lait")
        XCTAssertFalse(model.add("lait"))
        XCTAssertEqual(model.lastAdd?.duplicateCount, 1)
        XCTAssertNil(model.lastError)
    }

    func testAddToMyDayCreatesOneTaskAndNeverTwo() throws {
        let (model, taskStore) = try makeModel()
        model.add("a\nb\nc")
        XCTAssertEqual(model.addToMyDay(title: "Faire les courses"), .created)
        let tasks = try taskStore.allTasks()
        XCTAssertEqual(tasks.count, 1)
        XCTAssertEqual(tasks[0].title, "Faire les courses")
        XCTAssertEqual(tasks[0].domain, .shopping)
        XCTAssertEqual(tasks[0].estimatedMinutes, ShoppingEstimate.minutes(forItemCount: 3))
        XCTAssertNotNil(tasks[0].plannedDate)
        XCTAssertEqual(model.addToMyDay(title: "Faire les courses"), .alreadyPlanned)
        XCTAssertEqual(try taskStore.allTasks().count, 1)
    }

    func testAddToMyDayAgainAfterTheTaskIsDone() throws {
        let (model, taskStore) = try makeModel()
        model.add("a")
        model.addToMyDay(title: "Faire les courses")
        try taskStore.setState(try XCTUnwrap(try taskStore.allTasks().first), .done)
        XCTAssertEqual(model.addToMyDay(title: "Faire les courses"), .created)
    }

    func testAddToMyDayWithNothingToBuy() throws {
        let (model, taskStore) = try makeModel()
        XCTAssertEqual(model.addToMyDay(title: "Faire les courses"), .nothingToBuy)
        model.add("a")
        model.toggle(try XCTUnwrap(model.items.first))
        XCTAssertEqual(model.addToMyDay(title: "Faire les courses"), .nothingToBuy)
        XCTAssertTrue(try taskStore.allTasks().isEmpty)
    }

    func testAddToMyDayDoesNotChangeTheList() throws {
        let (model, _) = try makeModel()
        model.add("a\nb")
        model.addToMyDay(title: "Faire les courses")
        XCTAssertEqual(model.toBuy.count, 2)
    }
}
