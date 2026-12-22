import XCTest
import SwiftData
@testable import CaptureCore

private struct SpyCreator: TaskCreating {
    final class Box { var titles: [String] = [] }
    let box = Box()
    func createTask(title: String) throws { box.titles.append(title) }
}

private struct FailingCreator: TaskCreating {
    struct Failure: Error {}
    func createTask(title: String) throws { throw Failure() }
}

@MainActor
final class NoteArchiveTests: XCTestCase {
    private var container: ModelContainer?

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private func makeStore() throws -> NoteStore {
        let container = try ModelContainer(
            for: Note.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let clock = Clock()
        return NoteStore(context: container.mainContext, now: { clock.tick() })
    }

    func testNewNoteHasNoArchiveDate() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("a"))
        XCTAssertNil(note.archivedAt)
        XCTAssertEqual(note.state, .toSort)
    }

    func testArchiveRemovesFromInboxAndKeepsText() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("Appeler Marie"))
        try store.archive(note)
        XCTAssertTrue(try store.notesToSort().isEmpty)
        let archived = try store.archivedNotes()
        XCTAssertEqual(archived.map(\.text), ["Appeler Marie"])
        XCTAssertNotNil(archived.first?.archivedAt)
        XCTAssertEqual(try store.inboxCount(), 0)
    }

    func testArchiveTwiceKeepsFirstDate() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("a"))
        try store.archive(note)
        let first = note.archivedAt
        try store.archive(note)
        XCTAssertEqual(note.archivedAt, first)
    }

    func testRestoreFromArchivesBringsBackNoteWithOriginalDates() throws {
        let store = try makeStore()
        _ = try store.add("avant")
        let note = try XCTUnwrap(try store.add("milieu"))
        _ = try store.add("après")
        let created = note.createdAt
        try store.archive(note)
        XCTAssertEqual(try store.notesToSort().map(\.text), ["après", "avant"])
        try store.unarchive(note)
        XCTAssertEqual(try store.notesToSort().map(\.text), ["après", "milieu", "avant"])
        XCTAssertEqual(note.createdAt, created)
        XCTAssertNil(note.archivedAt)
        XCTAssertTrue(try store.archivedNotes().isEmpty)
    }

    func testUnarchiveOnInboxNoteDoesNothing() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("a"))
        try store.unarchive(note)
        XCTAssertEqual(try store.notesToSort().count, 1)
    }

    func testArchivedNotesMostRecentFirst() throws {
        let store = try makeStore()
        let a = try XCTUnwrap(try store.add("a"))
        let b = try XCTUnwrap(try store.add("b"))
        try store.archive(b)
        try store.archive(a)
        XCTAssertEqual(try store.archivedNotes().map(\.text), ["a", "b"])
    }

    func testConvertToTaskArchivesInsteadOfDeleting() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("Réserver le train"))
        let creator = SpyCreator()
        try store.convertToTask(note, using: creator)
        XCTAssertEqual(creator.box.titles, ["Réserver le train"])
        XCTAssertTrue(try store.notesToSort().isEmpty)
        XCTAssertEqual(try store.archivedNotes().map(\.text), ["Réserver le train"])
    }

    func testConvertFailureKeepsNoteInInbox() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("x"))
        XCTAssertThrowsError(try store.convertToTask(note, using: FailingCreator()))
        XCTAssertEqual(try store.notesToSort().count, 1)
        XCTAssertTrue(try store.archivedNotes().isEmpty)
    }

    func testPermanentDeleteFromArchives() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("a"))
        try store.archive(note)
        _ = try store.delete(note)
        XCTAssertTrue(try store.archivedNotes().isEmpty)
        XCTAssertTrue(try store.notesToSort().isEmpty)
    }

    func testFindNoteById() throws {
        let store = try makeStore()
        let note = try XCTUnwrap(try store.add("a"))
        XCTAssertEqual(try store.note(id: note.id)?.id, note.id)
        XCTAssertNil(try store.note(id: UUID()))
    }

    func testLegacyStateStillReadable() {
        let note = Note(text: "old", state: .convertedToTask)
        XCTAssertEqual(note.state, .convertedToTask)
        note.stateRaw = "unknown"
        XCTAssertEqual(note.state, .toSort)
    }

    // MARK: View model

    func testArchiveViewModelRestoreAndDelete() throws {
        let store = try makeStore()
        let a = try XCTUnwrap(try store.add("a"))
        let b = try XCTUnwrap(try store.add("b"))
        try store.archive(a)
        try store.archive(b)
        let model = ArchiveViewModel(store: store)
        XCTAssertEqual(model.notes.count, 2)
        model.restore(try XCTUnwrap(model.notes.first { $0.text == "a" }))
        XCTAssertEqual(model.notes.map(\.text), ["b"])
        XCTAssertEqual(try store.notesToSort().map(\.text), ["a"])
        model.deletePermanently(try XCTUnwrap(model.notes.first))
        XCTAssertTrue(model.notes.isEmpty)
        XCTAssertFalse(model.saveFailed)
    }

    func testInboxViewModelNoLongerListsArchivedNotes() throws {
        let store = try makeStore()
        let model = NoteListViewModel(store: store, taskCreator: SpyCreator())
        model.capture("a")
        model.convertToTask(model.notes[0])
        XCTAssertTrue(model.notes.isEmpty)
        XCTAssertEqual(try store.archivedNotes().count, 1)
    }
}
