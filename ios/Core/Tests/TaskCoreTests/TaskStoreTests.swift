import XCTest
import SwiftData
import CaptureCore
@testable import TaskCore

@MainActor
final class TaskStoreTests: XCTestCase {
    private var container: ModelContainer?
    private let day = Date(timeIntervalSince1970: 1_700_000_000)

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_700_000_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private func makeStore() throws -> TaskStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TaskItem.self, TaskStep.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        let clock = Clock()
        return TaskStore(context: container.mainContext, now: { clock.tick() })
    }

    func testCreateMinimal() throws {
        let store = try makeStore()
        let task = try store.create(title: "  Ranger  ", plannedDate: nil)
        XCTAssertEqual(task.title, "Ranger")
        XCTAssertEqual(task.estimatedMinutes, 15)
        XCTAssertEqual(task.state, .todo)
        XCTAssertNil(task.plannedDate)
        XCTAssertTrue(task.steps.isEmpty)
        XCTAssertEqual(try store.allTasks().count, 1)
    }

    func testCompletionHookFiresOnceWhenATaskBecomesDone() throws {
        let store = try makeStore()
        var completed: [String] = []
        store.onTaskCompleted = { completed.append($0.title) }
        let task = try store.create(title: "Ranger", plannedDate: nil)
        try store.setState(task, .inProgress)
        XCTAssertTrue(completed.isEmpty)
        try store.setState(task, .done)
        try store.setState(task, .done) // already done: not counted again
        XCTAssertEqual(completed, ["Ranger"])
        try store.setState(task, .todo)
        try store.setState(task, .done) // done again after being unchecked
        XCTAssertEqual(completed.count, 2)
    }

    func testCompletionHookIgnoresATaskThatIsNotSaved() throws {
        let store = try makeStore()
        var calls = 0
        store.onTaskCompleted = { _ in calls += 1 }
        let free = TaskItem(title: "Temps libre", estimatedMinutes: 10)
        try store.setState(free, .done)
        XCTAssertEqual(calls, 0)
    }

    func testCreateWithStepsKeepsOrder() throws {
        let store = try makeStore()
        let task = try store.create(
            title: "Cuisiner", estimatedMinutes: 45, plannedDate: day,
            steps: [StepDraft(title: "Éplucher"), StepDraft(title: " "), StepDraft(title: "Cuire")])
        XCTAssertEqual(task.orderedSteps.map(\.title), ["Éplucher", "Cuire"])
        XCTAssertEqual(task.orderedSteps.map(\.position), [0, 1])
        XCTAssertEqual(task.plannedDate, day)
    }

    func testInvalidInputCreatesNothing() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.create(title: " ", plannedDate: nil))
        XCTAssertThrowsError(try store.create(title: "x", estimatedMinutes: 0, plannedDate: nil))
        XCTAssertThrowsError(try store.create(title: "x", estimatedMinutes: 601, plannedDate: nil))
        XCTAssertThrowsError(try store.create(
            title: "x", plannedDate: nil,
            steps: [StepDraft(title: String(repeating: "a", count: 201))]))
        XCTAssertEqual(try store.allTasks().count, 0)
    }

    func testDurationBoundsAccepted() throws {
        let store = try makeStore()
        XCTAssertNoThrow(try store.create(title: "min", estimatedMinutes: 1, plannedDate: nil))
        XCTAssertNoThrow(try store.create(title: "max", estimatedMinutes: 600, plannedDate: nil))
    }

    func testUpdateReplacesFieldsAndSteps() throws {
        let store = try makeStore()
        let task = try store.create(
            title: "A", plannedDate: nil,
            steps: [StepDraft(title: "one"), StepDraft(title: "two"), StepDraft(title: "three")])
        let ordered = task.orderedSteps
        let keepID = ordered[2].id
        let removedID = ordered[0].id
        // Keep "three" (moved first, renamed, done), drop "one", keep "two", add "four".
        try store.update(
            task, title: " B ", estimatedMinutes: 30, plannedDate: day,
            steps: [
                StepDraft(id: keepID, title: "three!", isDone: true),
                StepDraft(id: ordered[1].id, title: "two"),
                StepDraft(title: "four")
            ])
        XCTAssertEqual(task.title, "B")
        XCTAssertEqual(task.estimatedMinutes, 30)
        XCTAssertEqual(task.plannedDate, day)
        XCTAssertEqual(task.orderedSteps.map(\.title), ["three!", "two", "four"])
        XCTAssertEqual(task.orderedSteps.map(\.position), [0, 1, 2])
        XCTAssertTrue(task.orderedSteps[0].isDone)
        XCTAssertEqual(task.orderedSteps[0].id, keepID)
        XCTAssertFalse(task.steps.contains { $0.id == removedID })
    }

    func testFailedUpdateLeavesTaskUnchanged() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 20, plannedDate: nil,
                                    steps: [StepDraft(title: "s")])
        XCTAssertThrowsError(try store.update(
            task, title: "B", estimatedMinutes: 0, plannedDate: day, steps: []))
        XCTAssertEqual(task.title, "A")
        XCTAssertEqual(task.estimatedMinutes, 20)
        XCTAssertEqual(task.steps.count, 1)
    }

    func testUpdateWithNoStepsRemovesAll() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", plannedDate: nil, steps: [StepDraft(title: "s")])
        try store.update(task, title: "A", estimatedMinutes: 15, plannedDate: nil, steps: [])
        XCTAssertTrue(task.steps.isEmpty)
    }

    func testSetStateAndModifiedDate() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", plannedDate: nil)
        let before = task.modifiedAt
        try store.setState(task, .inProgress)
        XCTAssertEqual(task.state, .inProgress)
        XCTAssertGreaterThan(task.modifiedAt, before)
        try store.setState(task, .done)
        XCTAssertEqual(task.state, .done)
    }

    func testToggleStep() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", plannedDate: nil,
                                    steps: [StepDraft(title: "s1"), StepDraft(title: "s2")])
        let first = task.orderedSteps[0]
        XCTAssertTrue(try store.toggleStep(first))
        XCTAssertEqual(task.completedStepCount, 1)
        XCTAssertFalse(try store.toggleStep(first))
        XCTAssertEqual(task.completedStepCount, 0)
    }

    func testDeleteRemovesStepsToo() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", plannedDate: nil, steps: [StepDraft(title: "s")])
        try store.delete(task)
        XCTAssertEqual(try store.allTasks().count, 0)
        let context = try XCTUnwrap(container).mainContext
        XCTAssertEqual(try context.fetch(FetchDescriptor<TaskStep>()).count, 0)
    }

    func testUnknownStateRawFallsBackToTodo() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", plannedDate: nil)
        task.stateRaw = "garbage"
        XCTAssertEqual(task.state, .todo)
    }

    // MARK: Link with capture

    func testCreateFromNoteCollapsesWhitespaceAndPlansToday() throws {
        let store = try makeStore()
        let task = try store.createFromNote(text: "Acheter\n du  pain \n")
        XCTAssertEqual(task.title, "Acheter du pain")
        XCTAssertEqual(task.estimatedMinutes, 15)
        XCTAssertNotNil(task.plannedDate)
    }

    func testCreateFromNoteTooLongThrows() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.createFromNote(text: String(repeating: "a", count: 201))) {
            XCTAssertEqual($0 as? TaskError, .titleTooLong)
        }
        XCTAssertEqual(try store.allTasks().count, 0)
    }

    func testAdapterCreatesTask() throws {
        let store = try makeStore()
        let adapter = TaskCreatorAdapter(store: store)
        try adapter.createTask(title: "Appeler le médecin")
        XCTAssertEqual(try store.allTasks().map(\.title), ["Appeler le médecin"])
    }

    func testAdapterPropagatesFailure() throws {
        let store = try makeStore()
        let adapter = TaskCreatorAdapter(store: store)
        XCTAssertThrowsError(try adapter.createTask(title: "   "))
    }

    func testNoteConversionKeepsNoteWhenTaskCreationFails() throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Note.self, TaskItem.self, TaskStep.self, configurations: config)
        self.container = container
        let taskStore = TaskStore(context: container.mainContext)
        let noteStore = NoteStore(context: container.mainContext)
        let adapter = TaskCreatorAdapter(store: taskStore)
        let long = try XCTUnwrap(try noteStore.add(String(repeating: "a", count: 300)))
        XCTAssertThrowsError(try noteStore.convertToTask(long, using: adapter))
        XCTAssertEqual(try noteStore.notesToSort().count, 1)
        let short = try XCTUnwrap(try noteStore.add("Court"))
        try noteStore.convertToTask(short, using: adapter)
        XCTAssertEqual(try noteStore.notesToSort().count, 1)
        XCTAssertEqual(try taskStore.allTasks().map(\.title), ["Court"])
    }
}
