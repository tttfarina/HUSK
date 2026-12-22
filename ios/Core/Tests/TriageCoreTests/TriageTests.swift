import XCTest
import SwiftData
import CaptureCore
import TaskCore
import ShoppingCore
@testable import TriageCore

@MainActor
final class TriageTests: XCTestCase {
    private var container: ModelContainer?

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_700_000_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private struct Env {
        let notes: NoteStore
        let tasks: TaskStore
        let shopping: ShoppingStore
    }

    private func makeEnv(_ texts: [String] = []) throws -> Env {
        let container = try ModelContainer(
            for: Note.self, TaskItem.self, TaskStep.self, ShoppingItem.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let clock = Clock()
        let context = container.mainContext
        let env = Env(
            notes: NoteStore(context: context, now: { clock.tick() }),
            tasks: TaskStore(context: context, now: { clock.tick() }),
            shopping: ShoppingStore(context: context, now: { clock.tick() }))
        for text in texts { try env.notes.add(text) }
        return env
    }

    private func makeModel(_ env: Env) -> TriageViewModel {
        TriageViewModel(noteStore: env.notes, taskStore: env.tasks, shoppingStore: env.shopping)
    }

    // MARK: Queue

    func testQueueIsOldestFirstAndEmptyInboxIsFinished() throws {
        let env = try makeEnv(["a", "b", "c"])
        let model = makeModel(env)
        XCTAssertEqual(model.queue.map(\.text), ["a", "b", "c"])
        XCTAssertEqual(model.current?.text, "a")
        let empty = makeModel(try makeEnv())
        XCTAssertTrue(empty.isFinished)
        empty.apply(.work)
        empty.undo()
        XCTAssertEqual(empty.total, 0)
    }

    func testArchivedNotesAreNotInTheQueue() throws {
        let env = try makeEnv(["a", "b"])
        try env.notes.archive(try XCTUnwrap(try env.notes.notesToSort().first))
        XCTAssertEqual(makeModel(env).queue.count, 1)
    }

    // MARK: Choices

    func testWorkCreatesTaskAndArchivesNote() throws {
        let env = try makeEnv(["Envoyer le devis", "suite"])
        let model = makeModel(env)
        model.apply(.work)
        XCTAssertEqual(model.current?.text, "suite")
        let tasks = try env.tasks.allTasks()
        XCTAssertEqual(tasks.map(\.title), ["Envoyer le devis"])
        XCTAssertEqual(tasks[0].domain, .work)
        XCTAssertEqual(tasks[0].quadrant, .unclassified)
        XCTAssertEqual(try env.notes.notesToSort().map(\.text), ["suite"])
        XCTAssertEqual(try env.notes.archivedNotes().map(\.text), ["Envoyer le devis"])
    }

    func testHouseworkAndOtherDomains() throws {
        let env = try makeEnv(["a", "b"])
        let model = makeModel(env)
        model.apply(.housework)
        model.apply(.otherTask)
        XCTAssertEqual(try env.tasks.allTasks().map(\.domain), [.housework, .other])
        XCTAssertTrue(model.isFinished)
        XCTAssertEqual(model.handledCount, 2)
    }

    func testShoppingSplitsLinesIntoArticlesAndArchives() throws {
        let env = try makeEnv(["lait\npain\n\n2x œufs"])
        let model = makeModel(env)
        model.apply(.shopping)
        XCTAssertEqual(try env.shopping.allItems().map(\.name), ["lait", "pain", "œufs"])
        XCTAssertEqual(try env.shopping.allItems().last?.quantity, "2")
        XCTAssertEqual(try env.notes.archivedNotes().count, 1)
        XCTAssertTrue(try env.tasks.allTasks().isEmpty)
    }

    func testKeepAsNoteLeavesNoteInInboxAndMovesOn() throws {
        let env = try makeEnv(["a", "b"])
        let model = makeModel(env)
        model.apply(.keepAsNote)
        XCTAssertEqual(model.current?.text, "b")
        XCTAssertEqual(try env.notes.notesToSort().count, 2)
        XCTAssertTrue(try env.notes.archivedNotes().isEmpty)
    }

    func testDeleteRemovesNote() throws {
        let env = try makeEnv(["a"])
        let model = makeModel(env)
        model.apply(.delete)
        XCTAssertTrue(model.isFinished)
        XCTAssertTrue(try env.notes.notesToSort().isEmpty)
        XCTAssertTrue(try env.notes.archivedNotes().isEmpty)
    }

    // MARK: Limits and refusals

    func testIdeaOf200CharactersBecomesATask() throws {
        let env = try makeEnv([String(repeating: "a", count: 200)])
        let model = makeModel(env)
        model.apply(.work)
        XCTAssertNil(model.lastIssue)
        XCTAssertEqual(try env.tasks.allTasks().count, 1)
    }

    func testIdeaOf201CharactersIsRefusedAndStaysUntouched() throws {
        let env = try makeEnv([String(repeating: "a", count: 201), "b"])
        let model = makeModel(env)
        model.apply(.work)
        XCTAssertEqual(model.lastIssue, .tooLongForTask)
        XCTAssertFalse(model.saveFailed)
        XCTAssertEqual(model.current?.text.count, 201)
        XCTAssertTrue(try env.tasks.allTasks().isEmpty)
        XCTAssertEqual(try env.notes.notesToSort().count, 2)
        XCTAssertTrue(try env.notes.archivedNotes().isEmpty)
        // It can still be kept, deleted or turned into articles.
        model.apply(.keepAsNote)
        XCTAssertNil(model.lastIssue)
        XCTAssertEqual(model.current?.text, "b")
    }

    func testMultilineIdeaCollapsedIntoOneTitle() throws {
        let env = try makeEnv(["Appeler\nle plombier"])
        makeModel(env).apply(.housework)
        XCTAssertEqual(try env.tasks.allTasks().first?.title, "Appeler le plombier")
    }

    func testShoppingWithTooLongLinesOnlyIsRefusedAndNoteStays() throws {
        let env = try makeEnv([String(repeating: "a", count: 150)])
        let model = makeModel(env)
        model.apply(.shopping)
        XCTAssertEqual(model.lastIssue, .nothingToBuy)
        XCTAssertEqual(try env.notes.notesToSort().count, 1)
        XCTAssertTrue(try env.shopping.allItems().isEmpty)
    }

    func testShoppingWithDuplicatesOnlyStillArchives() throws {
        let env = try makeEnv(["lait"])
        try env.shopping.add(text: "lait")
        let model = makeModel(env)
        model.apply(.shopping)
        XCTAssertNil(model.lastIssue)
        XCTAssertEqual(try env.shopping.allItems().count, 1)
        XCTAssertEqual(try env.notes.archivedNotes().count, 1)
    }

    // MARK: Undo

    func testUndoWorkRemovesTaskAndRestoresNoteToInbox() throws {
        let env = try makeEnv(["a"])
        let model = makeModel(env)
        model.apply(.work)
        XCTAssertTrue(model.canUndo)
        model.undo()
        XCTAssertEqual(model.current?.text, "a")
        XCTAssertTrue(try env.tasks.allTasks().isEmpty)
        XCTAssertEqual(try env.notes.notesToSort().map(\.text), ["a"])
        XCTAssertTrue(try env.notes.archivedNotes().isEmpty)
        XCTAssertFalse(model.canUndo)
    }

    func testUndoShoppingRemovesArticlesButKeepsOlderOnes() throws {
        let env = try makeEnv(["lait\npain"])
        try env.shopping.add(text: "beurre")
        let model = makeModel(env)
        model.apply(.shopping)
        XCTAssertEqual(try env.shopping.allItems().count, 3)
        model.undo()
        XCTAssertEqual(try env.shopping.allItems().map(\.name), ["beurre"])
        XCTAssertEqual(try env.notes.notesToSort().count, 1)
    }

    func testUndoShoppingPutsRevivedArticleBackAsChecked() throws {
        let env = try makeEnv(["lait"])
        try env.shopping.add(text: "lait")
        try env.shopping.toggle(try XCTUnwrap(try env.shopping.allItems().first))
        let model = makeModel(env)
        model.apply(.shopping)
        XCTAssertFalse(try XCTUnwrap(try env.shopping.allItems().first).isChecked)
        model.undo()
        XCTAssertTrue(try XCTUnwrap(try env.shopping.allItems().first).isChecked)
    }

    func testUndoDeleteRestoresNoteWithItsDates() throws {
        let env = try makeEnv(["a", "b"])
        let original = try XCTUnwrap(try env.notes.notesToSort().last)
        let created = original.createdAt
        let model = makeModel(env)
        model.apply(.delete)
        XCTAssertEqual(try env.notes.notesToSort().count, 1)
        model.undo()
        let restored = try env.notes.notesToSort()
        XCTAssertEqual(restored.map(\.text), ["b", "a"])
        XCTAssertEqual(restored.last?.createdAt, created)
        XCTAssertEqual(model.current?.text, "a")
    }

    func testUndoKeepJustStepsBack() throws {
        let env = try makeEnv(["a", "b"])
        let model = makeModel(env)
        model.apply(.keepAsNote)
        model.undo()
        XCTAssertEqual(model.current?.text, "a")
        XCTAssertEqual(try env.notes.notesToSort().count, 2)
    }

    func testSeveralUndosGoBackStepByStep() throws {
        let env = try makeEnv(["a", "b", "c"])
        let model = makeModel(env)
        model.apply(.work)
        model.apply(.housework)
        model.apply(.delete)
        XCTAssertTrue(model.isFinished)
        model.undo()
        XCTAssertEqual(model.current?.text, "c")
        model.undo()
        XCTAssertEqual(model.current?.text, "b")
        model.undo()
        XCTAssertEqual(model.current?.text, "a")
        XCTAssertFalse(model.canUndo)
        XCTAssertTrue(try env.tasks.allTasks().isEmpty)
        XCTAssertEqual(try env.notes.notesToSort().count, 3)
    }

    func testUndoThenDifferentChoice() throws {
        let env = try makeEnv(["a"])
        let model = makeModel(env)
        model.apply(.work)
        model.undo()
        model.apply(.housework)
        XCTAssertEqual(try env.tasks.allTasks().map(\.domain), [.housework])
        XCTAssertEqual(try env.notes.archivedNotes().count, 1)
    }

    func testUndoIgnoresTaskAlreadyDeleted() throws {
        let env = try makeEnv(["a"])
        let model = makeModel(env)
        model.apply(.work)
        try env.tasks.delete(try XCTUnwrap(try env.tasks.allTasks().first))
        model.undo()
        XCTAssertFalse(model.saveFailed)
        XCTAssertEqual(try env.notes.notesToSort().count, 1)
    }

    // MARK: Restoring from the archives after a triage

    func testNoteSortedThenRestoredFromArchivesReturnsToInbox() throws {
        let env = try makeEnv(["Penser aux impôts"])
        makeModel(env).apply(.work)
        let archived = try XCTUnwrap(try env.notes.archivedNotes().first)
        try env.notes.unarchive(archived)
        XCTAssertEqual(try env.notes.notesToSort().map(\.text), ["Penser aux impôts"])
        // The task created earlier is not touched by the restoration.
        XCTAssertEqual(try env.tasks.allTasks().count, 1)
    }

    func testNoteIsAlreadyGoneWhenSorting() throws {
        let env = try makeEnv(["a", "b"])
        let model = makeModel(env)
        _ = try env.notes.delete(try XCTUnwrap(try env.notes.notesToSort().last))
        model.apply(.work)
        XCTAssertEqual(model.current?.text, "b")
        XCTAssertTrue(try env.tasks.allTasks().isEmpty)
        XCTAssertFalse(model.saveFailed)
    }
}
