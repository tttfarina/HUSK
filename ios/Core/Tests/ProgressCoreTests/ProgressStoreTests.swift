import XCTest
import SwiftData
@testable import ProgressCore

@MainActor
final class ProgressStoreTests: XCTestCase {
    private var container: ModelContainer?
    private var current = noon(0)

    private func makeStore() throws -> ProgressStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: ProgressRecord.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        return ProgressStore(context: container.mainContext, calendar: testCalendar, now: { [unowned self] in self.current })
    }

    func testEmptyStoreGivesAnEmptyState() throws {
        let store = try makeStore()
        XCTAssertEqual(try store.state(), ProgressState())
    }

    func testRecordingIsSavedAndReloaded() throws {
        let store = try makeStore()
        let update = try store.record(.taskCompleted)
        XCTAssertTrue(update.becameActiveDay)
        current = noon(1)
        try store.record(.timerCompleted(minutes: 20))
        let saved = try store.state()
        XCTAssertEqual(saved.activeDays, 2)
        XCTAssertEqual(saved.energy, 2 * GrowthRules.energyPerActiveDay)
        XCTAssertEqual(saved.tasksCompleted, 1)
        XCTAssertEqual(saved.focusMinutes, 20)
    }

    func testChoicesAreSaved() throws {
        let store = try makeStore()
        try store.chooseElement(.garden)
        try store.setAnimatesGrowth(false)
        let saved = try store.state()
        XCTAssertEqual(saved.element, .garden)
        XCTAssertFalse(saved.animatesGrowth)
        XCTAssertTrue(saved.isEnabled)
    }

    func testTurningOffKeepsWhatWasEarned() throws {
        let store = try makeStore()
        try store.record(.taskCompleted)
        try store.setEnabled(false)
        current = noon(3)
        try store.record(.taskCompleted)
        let saved = try store.state()
        XCTAssertFalse(saved.isEnabled)
        XCTAssertEqual(saved.energy, GrowthRules.energyPerActiveDay)
        XCTAssertEqual(saved.tasksCompleted, 1)
    }

    func testAnOldRecordWithEmptyFieldsReadsAsDefaults() throws {
        let store = try makeStore()
        let context = try XCTUnwrap(container?.mainContext)
        context.insert(ProgressRecord())
        try context.save()
        XCTAssertEqual(try store.state(), ProgressState())
    }

    func testEraseGoesBackToAFreshStart() throws {
        let store = try makeStore()
        try store.chooseElement(.tree)
        try store.record(.taskCompleted)
        try store.erase()
        XCTAssertEqual(try store.state(), ProgressState())
        XCTAssertEqual(try store.record(.taskCompleted).becameActiveDay, true)
    }
}
