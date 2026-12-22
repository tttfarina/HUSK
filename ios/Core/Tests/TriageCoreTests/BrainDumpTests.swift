import XCTest
import SwiftData
import CaptureCore
@testable import TriageCore

@MainActor
final class BrainDumpTests: XCTestCase {
    private var container: ModelContainer?

    private func makeStore() throws -> NoteStore {
        let container = try ModelContainer(
            for: Note.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        return NoteStore(context: container.mainContext)
    }

    func testOneIdeaPerSubmit() throws {
        let store = try makeStore()
        let model = BrainDumpViewModel(store: store)
        XCTAssertEqual(model.submit("Acheter du pain"), 1)
        XCTAssertEqual(model.submit("Appeler Marie"), 1)
        XCTAssertEqual(model.dumpedCount, 2)
        XCTAssertEqual(try store.notesToSort().count, 2)
    }

    func testBlankSubmitSavesNothing() throws {
        let store = try makeStore()
        let model = BrainDumpViewModel(store: store)
        XCTAssertEqual(model.submit(""), 0)
        XCTAssertEqual(model.submit("  \n\t \n"), 0)
        XCTAssertEqual(model.dumpedCount, 0)
        XCTAssertTrue(try store.notesToSort().isEmpty)
    }

    func testPastedLinesBecomeSeparateNotes() throws {
        let store = try makeStore()
        let model = BrainDumpViewModel(store: store)
        XCTAssertEqual(model.submit("a\n\n  b  \r\nc\n"), 3)
        XCTAssertEqual(try store.notesToSort().map(\.text).sorted(), ["a", "b", "c"])
        XCTAssertEqual(model.dumpedCount, 3)
    }

    func testTooLongLineIsSkippedNotCutAndOthersSaved() throws {
        let store = try makeStore()
        let model = BrainDumpViewModel(store: store)
        let long = String(repeating: "a", count: NoteText.maxLength + 1)
        XCTAssertEqual(model.submit("ok\n\(long)"), 1)
        XCTAssertEqual(model.lastSkippedTooLong, 1)
        XCTAssertEqual(model.lastRejected, [long])
        XCTAssertFalse(model.saveFailed)
        XCTAssertEqual(try store.notesToSort().map(\.text), ["ok"])
        model.submit("encore")
        XCTAssertEqual(model.lastSkippedTooLong, 0)
    }

    func testDuplicatesAreKeptBecauseNothingIsDecidedWhileDumping() throws {
        let store = try makeStore()
        let model = BrainDumpViewModel(store: store)
        model.submit("lait")
        model.submit("lait")
        XCTAssertEqual(try store.notesToSort().count, 2)
    }

    func testInboxCountIncludesOlderNotesButNotArchived() throws {
        let store = try makeStore()
        let old = try XCTUnwrap(try store.add("ancienne"))
        let archived = try XCTUnwrap(try store.add("rangée"))
        try store.archive(archived)
        let model = BrainDumpViewModel(store: store)
        model.submit("nouvelle")
        XCTAssertEqual(model.inboxCount(), 2)
        XCTAssertEqual(model.dumpedCount, 1)
        XCTAssertEqual(old.text, "ancienne")
    }
}
