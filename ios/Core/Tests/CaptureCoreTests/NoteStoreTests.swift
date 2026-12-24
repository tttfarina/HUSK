import XCTest
import SwiftData
@testable import CaptureCore

private struct SpyTaskCreator: TaskCreating {
    final class Box { var titles: [String] = [] }
    let box = Box()
    func createTask(title: String) throws { box.titles.append(title) }
}

private struct FailingTaskCreator: TaskCreating {
    struct Failure: Error {}
    func createTask(title: String) throws { throw Failure() }
}

@MainActor
final class NoteStoreTests: XCTestCase {
    private var container: ModelContainer?

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    // Each call to the clock moves 10 s forward, so creation dates are distinct.
    private func makeStore() throws -> NoteStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Note.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        let clock = Clock()
        return NoteStore(context: container.mainContext, now: { clock.tick() })
    }

    // MARK: Creation

    func testAddValidText() throws {
        let store = try makeStore()
        let note = try store.add("Appeler le dentiste")
        XCTAssertEqual(note?.text, "Appeler le dentiste")
        XCTAssertEqual(note?.state, .toSort)
        XCTAssertEqual(try store.notesToSort().count, 1)
    }

    func testPagesAreNotOfferedForSorting() throws {
        let store = try makeStore()
        try store.add("Idée")
        let page = try store.addPage("Cadeaux\nLivre pour Léa")
        XCTAssertEqual(page?.title, "Cadeaux")
        XCTAssertEqual(page?.body, "Livre pour Léa")
        XCTAssertEqual(try store.notesToSort().map(\.text), ["Idée"])
        XCTAssertEqual(try store.pages().count, 1)
        XCTAssertNil(try store.addPage("  "))
    }

    func testEmptyTextIsNotSaved() throws {
        let store = try makeStore()
        XCTAssertNil(try store.add(""))
        XCTAssertTrue(try store.notesToSort().isEmpty)
    }

    func testWhitespaceOnlyTextIsNotSaved() throws {
        let store = try makeStore()
        XCTAssertNil(try store.add("   \t "))
        XCTAssertNil(try store.add("\n\n"))
        XCTAssertTrue(try store.notesToSort().isEmpty)
    }

    func testNewlinesAndEmojisAreKeptAsTyped() throws {
        let store = try makeStore()
        let text = "Courses :\n- lait 🥛\n- pain"
        let note = try store.add(text)
        XCTAssertEqual(note?.text, text)
    }

    // MARK: Length limit

    func testTextAtExactLimitIsAccepted() throws {
        let store = try makeStore()
        let text = String(repeating: "a", count: NoteText.maxLength)
        let note = try store.add(text)
        XCTAssertEqual(note?.text.count, NoteText.maxLength)
    }

    func testTextOverLimitIsRefusedAndNotTruncated() throws {
        let store = try makeStore()
        let text = String(repeating: "a", count: NoteText.maxLength + 1)
        XCTAssertThrowsError(try store.add(text)) { error in
            XCTAssertEqual(error as? NoteError, .tooLong)
        }
        XCTAssertTrue(try store.notesToSort().isEmpty)
    }

    func testEmojisCountAsOneCharacter() throws {
        let store = try makeStore()
        let atLimit = String(repeating: "🥛", count: NoteText.maxLength)
        XCTAssertNotNil(try store.add(atLimit))
        let overLimit = atLimit + "🥛"
        XCTAssertThrowsError(try store.add(overLimit))
        XCTAssertEqual(try store.notesToSort().count, 1)
    }

    func testUpdateOverLimitIsRefusedAndKeepsText() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("court"))
        let tooLong = String(repeating: "b", count: NoteText.maxLength + 1)
        XCTAssertThrowsError(try store.update(note, text: tooLong)) { error in
            XCTAssertEqual(error as? NoteError, .tooLong)
        }
        XCTAssertEqual(note.text, "court")
        XCTAssertTrue(try store.update(note, text: String(repeating: "b", count: NoteText.maxLength)))
    }

    func testViewModelFlagsTooLongWithoutSaveFailure() throws {
        let store = try makeStore()
        let model = NoteListViewModel(store: store, taskCreator: SpyTaskCreator())
        XCTAssertFalse(model.capture(String(repeating: "a", count: NoteText.maxLength + 1)))
        XCTAssertTrue(model.textTooLong)
        XCTAssertFalse(model.saveFailed)
        XCTAssertTrue(model.capture("ok"))
        XCTAssertFalse(model.textTooLong)
    }

    // MARK: Sorting

    func testNotesAreSortedNewestFirst() throws {
        let store = try makeStore()
        try store.add("première")
        try store.add("deuxième")
        try store.add("troisième")
        XCTAssertEqual(try store.notesToSort().map(\.text), ["troisième", "deuxième", "première"])
    }

    // MARK: Delete and undo

    func testDeleteThenUndoRestoresNoteAndPosition() throws {
        let store = try makeStore()
        try store.add("a")
        let middle = try XCTUnwrap(try store.add("b"))
        try store.add("c")
        let originalDate = middle.createdAt

        let deleted = try store.delete(middle)
        XCTAssertEqual(try store.notesToSort().map(\.text), ["c", "a"])

        try store.restore(deleted)
        let notes = try store.notesToSort()
        XCTAssertEqual(notes.map(\.text), ["c", "b", "a"])
        XCTAssertEqual(notes[1].createdAt, originalDate)
    }

    func testRestoreTwiceDoesNotDuplicate() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("a"))
        let deleted = try store.delete(note)
        let first = try store.restore(deleted)
        let second = try store.restore(deleted)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(try store.notesToSort().count, 1)
    }

    // MARK: Update

    func testUpdateChangesTextAndRejectsBlank() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("avant"))
        XCTAssertTrue(try store.update(note, text: "après"))
        XCTAssertEqual(note.text, "après")
        XCTAssertGreaterThan(note.modifiedAt, note.createdAt)
        XCTAssertFalse(try store.update(note, text: "  "))
        XCTAssertEqual(note.text, "après")
    }

    // MARK: Convert to task

    func testConvertToTaskRemovesNoteFromList() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("Réserver le train"))
        let creator = SpyTaskCreator()
        try store.convertToTask(note, using: creator)
        XCTAssertEqual(creator.box.titles, ["Réserver le train"])
        XCTAssertTrue(try store.notesToSort().isEmpty)
    }

    func testConvertToTaskFailureKeepsNote() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("Réserver le train"))
        XCTAssertThrowsError(try store.convertToTask(note, using: FailingTaskCreator()))
        XCTAssertEqual(try store.notesToSort().count, 1)
    }

    // MARK: Pages

    func testAPageLeavesTheNotesToSortAndComesBack() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("Idées de cadeaux"))
        try store.setPage(note, true)
        XCTAssertTrue(note.isPage)
        XCTAssertTrue(try store.notesToSort().isEmpty)
        try store.setPage(note, false)
        XCTAssertEqual(try store.notesToSort().count, 1)
    }

    // MARK: View model

    func testViewModelCaptureAndUndo() throws {
        let store = try makeStore()
        let model = NoteListViewModel(store: store, taskCreator: SpyTaskCreator())
        XCTAssertFalse(model.capture("   "))
        XCTAssertTrue(model.capture("idée"))
        XCTAssertEqual(model.captureCount, 1)
        XCTAssertEqual(model.notes.map(\.text), ["idée"])

        model.delete(model.notes[0])
        XCTAssertTrue(model.notes.isEmpty)
        XCTAssertNotNil(model.lastDeleted)

        model.undoDelete()
        XCTAssertEqual(model.notes.map(\.text), ["idée"])
        XCTAssertNil(model.lastDeleted)
    }
}
