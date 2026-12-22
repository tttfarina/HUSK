import XCTest
import SwiftData
import CompletionCore
import CaptureCore
import TaskCore
import ShoppingCore
@testable import IntentCore

/// A goal matcher that needs no bank: a few keywords, each leading to a plan family.
struct StubGoalMatcher: GoalMatching {
    let rules: [(keyword: String, family: String)]

    static let standard = StubGoalMatcher(rules: [("marathon", "sport_endurance"), ("guitar", "learning")])

    func match(_ text: String) -> GoalMatch? {
        let folded = CompletionText.fold(text)
        for rule in rules where folded.contains(rule.keyword) {
            return GoalMatch(completionID: "c.\(rule.keyword)", planFamilyID: rule.family)
        }
        return nil
    }
}

enum TestFailure: Error { case unexpected(String) }

func loadBank() throws -> IntentBank { try IntentBank.loadBundled() }

func makeResolver(
    name: String? = nil, matcher: (any GoalMatching)? = StubGoalMatcher.standard
) throws -> IntentResolver {
    IntentResolver(bank: try loadBank(), goalMatcher: matcher, assistantName: name)
}

/// The intent a text resolves to, or a test failure that shows what came back instead.
func resolvedIntent(
    _ text: String, name: String? = nil, file: StaticString = #filePath, line: UInt = #line
) throws -> ResolvedIntent {
    let resolution = try makeResolver(name: name).resolve(text)
    guard case .intent(let intent) = resolution else {
        XCTFail("\"\(text)\" did not resolve to an intent: \(resolution)", file: file, line: line)
        throw TestFailure.unexpected(text)
    }
    return intent
}

/// Stores on an in-memory container and a clock the test controls.
@MainActor
final class Stores {
    let container: ModelContainer
    let tasks: TaskStore
    let shopping: ShoppingStore
    let notes: NoteStore
    var current = Date(timeIntervalSince1970: 1_710_496_800) // Friday 2024-03-15 10:00 UTC

    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    init() throws {
        let container = try ModelContainer(
            for: Note.self, TaskItem.self, TaskStep.self, ShoppingItem.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let context = container.mainContext
        // The stores read the clock through closures that do not outlive this object in the tests.
        var clock = Date(timeIntervalSince1970: 1_710_496_800)
        let tick: () -> Date = { clock = clock.addingTimeInterval(1); return clock }
        tasks = TaskStore(context: context, now: tick)
        shopping = ShoppingStore(context: context, now: tick)
        notes = NoteStore(context: context, now: tick)
    }

    func engine(name: String? = nil, matcher: (any GoalMatching)? = StubGoalMatcher.standard) throws -> AssistantEngine {
        var counter: UInt8 = 0
        let ids: () -> UUID = {
            counter &+= 1
            return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, counter))
        }
        let resolver = try makeResolver(name: name, matcher: matcher)
        return AssistantEngine(
            resolver: resolver, taskStore: tasks, shoppingStore: shopping, noteStore: notes,
            now: { [unowned self] in self.current }, calendar: calendar, makeID: ids)
    }

    func titles() throws -> [String] { try tasks.allTasks().map(\.title) }
}
