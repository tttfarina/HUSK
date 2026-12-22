import XCTest
import SwiftData
import CompletionCore
import CaptureCore
import TaskCore
import ShoppingCore
import IntentCore
import OnboardingCore
import ProfileCore
@testable import ConversationCore

enum TestFailure: Error { case unexpected(String) }

/// A goal matcher that needs no bank: a few keywords, each leading to a plan family.
struct StubGoalMatcher: GoalMatching {
    func match(_ text: String) -> IntentCore.GoalMatch? {
        let folded = CompletionText.fold(text)
        if folded.contains("marathon") { return IntentCore.GoalMatch(completionID: "c.marathon", planFamilyID: "sport_endurance") }
        return nil
    }
}

/// Stores on an in-memory container, an engine and a local responder, all driven by a clock the test controls.
@MainActor
final class Conversation {
    let container: ModelContainer
    let tasks: TaskStore
    let shopping: ShoppingStore
    let notes: NoteStore
    let engine: AssistantEngine
    let local: LocalResponder
    var context: ConversationContext

    let calendar: Calendar

    init(language: OnboardingLanguage = .fr, tone: AssistantTone = .warm) throws {
        let container = try ModelContainer(
            for: Note.self, TaskItem.self, TaskStep.self, ShoppingItem.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let modelContext = container.mainContext
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        self.calendar = utc
        var clock = Date(timeIntervalSince1970: 1_710_496_800) // Friday 2024-03-15 10:00 UTC
        let tick: () -> Date = { clock = clock.addingTimeInterval(1); return clock }
        let taskStore = TaskStore(context: modelContext, now: tick)
        let shoppingStore = ShoppingStore(context: modelContext, now: tick)
        let noteStore = NoteStore(context: modelContext, now: tick)
        tasks = taskStore
        shopping = shoppingStore
        notes = noteStore
        let resolver = IntentResolver(bank: try IntentBank.loadBundled(), goalMatcher: StubGoalMatcher(), assistantName: nil)
        var counter: UInt8 = 0
        let ids: () -> UUID = {
            counter &+= 1
            return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, counter))
        }
        let builtEngine = AssistantEngine(
            resolver: resolver, taskStore: taskStore, shoppingStore: shoppingStore, noteStore: noteStore,
            now: { Date(timeIntervalSince1970: 1_710_496_800) }, calendar: utc, makeID: ids)
        engine = builtEngine
        local = LocalResponder(engine: builtEngine, bank: try ConversationBank.loadBundled())
        self.context = ConversationContext(language: language, tone: tone)
    }

    /// Says something, then notes the reply in the context like the app does.
    @discardableResult
    func say(_ text: String) -> ConversationReply {
        let reply = local.reply(to: text, context: context)
        context.record(reply)
        return reply
    }

    func titles() throws -> [String] { try tasks.allTasks().map(\.title) }
}

extension ConversationReply {
    /// The cards of the proposal in the reply, or a test failure.
    @MainActor
    func cardKinds() -> [ActionCard.Kind] { proposal?.cards.map(\.kind) ?? [] }

    var hasQuickAction: Bool {
        parts.contains { part in
            if case .quickAction = part { return true }
            return false
        }
    }
}
