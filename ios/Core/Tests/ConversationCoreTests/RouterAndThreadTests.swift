import XCTest
import IntentCore
import OnboardingCore
import ProfileCore
@testable import ConversationCore

/// A responder that records when it was asked and answers with a fixed reply.
@MainActor
final class SpyResponder: ConversationResponder {
    let name: String
    let log: CallLog
    let reply: ConversationReply
    private(set) var calls = 0

    init(name: String, log: CallLog, reply: ConversationReply) {
        self.name = name
        self.log = log
        self.reply = reply
    }

    func respond(to text: String, context: ConversationContext) async -> ConversationReply {
        calls += 1
        log.entries.append(name)
        return reply
    }
}

@MainActor
final class CallLog {
    var entries: [String] = []
}

@MainActor
final class ResponderRouterTests: XCTestCase {
    private func certain(_ text: String) -> ConversationReply { ConversationReply(parts: [.text(text)]) }
    private func unsure(_ text: String) -> ConversationReply { ConversationReply(parts: [.text(text)], isUncertain: true) }

    func testTheOnlineFallbackIsOffByDefault() {
        let router = ResponderRouter(local: SpyResponder(name: "local", log: CallLog(), reply: certain("x")))
        XCTAssertFalse(router.onlineFallbackEnabled)
    }

    func testLocalAlwaysGoesFirst() async {
        let log = CallLog()
        let local = SpyResponder(name: "local", log: log, reply: certain("local answer"))
        let online = SpyResponder(name: "online", log: log, reply: certain("online answer"))
        let router = ResponderRouter(local: local, online: online)
        router.onlineFallbackEnabled = true

        let reply = await router.respond(to: "hello", context: ConversationContext())
        XCTAssertEqual(log.entries, ["local"], "a sure local answer is enough")
        XCTAssertEqual(reply.texts, ["local answer"])
        XCTAssertEqual(reply.source, .local)
    }

    func testAnUncertainLocalAnswerNeverCallsTheDisabledFallback() async {
        let log = CallLog()
        let local = SpyResponder(name: "local", log: log, reply: unsure("not sure"))
        let online = SpyResponder(name: "online", log: log, reply: certain("online answer"))
        let router = ResponderRouter(local: local, online: online)

        let reply = await router.respond(to: "blabla", context: ConversationContext())
        XCTAssertEqual(log.entries, ["local"])
        XCTAssertEqual(online.calls, 0)
        XCTAssertEqual(reply.texts, ["not sure"], "the local answer is kept")
        XCTAssertEqual(reply.source, .local)
    }

    func testWithoutAnOnlineResponderTheLocalAnswerIsAlwaysKept() async {
        let log = CallLog()
        let router = ResponderRouter(local: SpyResponder(name: "local", log: log, reply: unsure("not sure")))
        router.onlineFallbackEnabled = true
        let reply = await router.respond(to: "blabla", context: ConversationContext())
        XCTAssertEqual(reply.texts, ["not sure"])
        XCTAssertEqual(log.entries, ["local"])
    }

    func testWhenAllowedTheFallbackIsOnlyAskedAfterTheLocalOneWasNotSure() async {
        let log = CallLog()
        let local = SpyResponder(name: "local", log: log, reply: unsure("not sure"))
        let online = SpyResponder(name: "online", log: log, reply: certain("online answer"))
        let router = ResponderRouter(local: local, online: online)
        router.onlineFallbackEnabled = true

        let reply = await router.respond(to: "blabla", context: ConversationContext())
        XCTAssertEqual(log.entries, ["local", "online"], "local first, always")
        XCTAssertEqual(reply.texts, ["online answer"])
        XCTAssertEqual(reply.source, .online, "an online answer is marked as such")
    }

    func testAnOnlineAnswerCanNeverOpenAScreenNorStartAnAction() async {
        let log = CallLog()
        let local = SpyResponder(name: "local", log: log, reply: unsure("not sure"))
        let pushy = ConversationReply(parts: [
            .text("online answer"), .route(.archives), .quickAction(.tired, minutes: nil)
        ])
        let router = ResponderRouter(local: local, online: SpyResponder(name: "online", log: log, reply: pushy))
        router.onlineFallbackEnabled = true

        let reply = await router.respond(to: "blabla", context: ConversationContext())
        XCTAssertEqual(reply.texts, ["online answer"])
        XCTAssertNil(reply.route)
        XCTAssertFalse(reply.hasQuickAction)
    }

    func testAnEmptyOnlineAnswerKeepsTheLocalOne() async {
        let log = CallLog()
        let local = SpyResponder(name: "local", log: log, reply: unsure("not sure"))
        let online = SpyResponder(name: "online", log: log, reply: ConversationReply(parts: []))
        let router = ResponderRouter(local: local, online: online)
        router.onlineFallbackEnabled = true
        let reply = await router.respond(to: "blabla", context: ConversationContext())
        XCTAssertEqual(reply.texts, ["not sure"])
    }

    func testTheRealLocalResponderGoesThroughTheRouter() async throws {
        let chat = try Conversation()
        let router = ResponderRouter(local: chat.local)
        let reply = await router.respond(to: "Ajoute appeler le dentiste", context: chat.context)
        XCTAssertEqual(reply.proposal?.cards.map(\.kind), [.createTask])
        XCTAssertEqual(reply.source, .local)
        XCTAssertTrue(try chat.titles().isEmpty, "answering never writes")
    }
}

@MainActor
final class ConversationThreadTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_710_496_800)

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    private func makeProposal() -> Proposal {
        Proposal(id: UUID(), introKey: "assistant.proposal.addTask", cards: [])
    }

    private func reply(_ id: String) -> QuickReply {
        QuickReply(id: id, label: .verbatim(id), action: .send(id))
    }

    func testMessagesKeepTheirOrderAndAuthors() {
        var thread = ConversationThread()
        XCTAssertTrue(thread.isEmpty)
        let first = thread.append(.user("salut"), date: at(0))
        thread.append(.assistantText("coucou"), date: at(1))
        thread.append(.system("effacé"), date: at(2))
        XCTAssertEqual(thread.messages.map(\.author), [.user, .assistant, .system])
        XCTAssertEqual(thread.messages.map(\.text), ["salut", "coucou", "effacé"])
        XCTAssertEqual(thread.message(id: first)?.text, "salut")
        XCTAssertNil(thread.message(id: UUID()))
    }

    func testOnlyTheLastMessageKeepsItsQuickReplies() {
        var thread = ConversationThread()
        thread.append(.assistantText("choisis"), date: at(0))
        thread.append(.quickReplies([reply("a"), reply("b")]), date: at(0))
        XCTAssertEqual(thread.quickReplies.map(\.id), ["a", "b"])

        thread.append(.user("a"), date: at(1))
        XCTAssertTrue(thread.quickReplies.isEmpty)
        XCTAssertEqual(thread.messages.count, 2, "the old answers are gone")

        thread.append(.quickReplies([reply("c")]), date: at(2))
        thread.append(.quickReplies([reply("d")]), date: at(3))
        XCTAssertEqual(thread.quickReplies.map(\.id), ["d"])
        XCTAssertEqual(thread.messages.filter { $0.quickReplies != nil }.count, 1)
    }

    func testAProposalShownAgainMovesToTheEnd() {
        var thread = ConversationThread()
        let proposal = makeProposal()
        thread.append(.proposal(proposal), date: at(0))
        thread.append(.user("mets-la à demain"), date: at(1))
        thread.append(.assistantText("c'est fait"), date: at(2))
        thread.append(.proposal(proposal), date: at(3))
        XCTAssertEqual(thread.messages.count, 3)
        XCTAssertTrue(thread.messages.last?.proposal === proposal)
        XCTAssertEqual(thread.messages.filter { $0.proposal != nil }.count, 1)
    }

    func testPendingProposalsAreListedInOrder() {
        var thread = ConversationThread()
        let first = makeProposal()
        let second = makeProposal()
        thread.append(.proposal(first), date: at(0))
        thread.append(.proposal(second), date: at(1))
        XCTAssertEqual(thread.pendingProposals.count, 2)
        XCTAssertTrue(thread.pendingProposals[0] === first)
    }

    func testTheThreadIsCappedAndDropsTheOldestFirst() {
        var thread = ConversationThread()
        for index in 0..<(ConversationThread.capacity + 5) {
            thread.append(.user("m\(index)"), date: at(Double(index)))
        }
        XCTAssertEqual(thread.messages.count, ConversationThread.capacity)
        XCTAssertEqual(thread.messages.first?.text, "m5")
        XCTAssertEqual(thread.messages.last?.text, "m\(ConversationThread.capacity + 4)")
    }

    func testClearForgetsEverything() {
        var thread = ConversationThread()
        thread.append(.user("salut"), date: at(0))
        thread.append(.quickReplies([reply("a")]), date: at(0))
        thread.clear()
        XCTAssertTrue(thread.isEmpty)
        XCTAssertTrue(thread.quickReplies.isEmpty)
    }

    // MARK: Groups and times

    func testMessagesOfOneAuthorCloseInTimeFormAGroup() {
        var thread = ConversationThread()
        thread.append(.assistantText("un"), date: at(0))
        thread.append(.assistantText("deux"), date: at(5))
        thread.append(.proposal(makeProposal()), date: at(6))
        thread.append(.user("merci"), date: at(10))
        XCTAssertEqual(thread.layout(at: 0), .init(startsGroup: true, endsGroup: false, showsTimestamp: true))
        XCTAssertEqual(thread.layout(at: 1), .init(startsGroup: false, endsGroup: false, showsTimestamp: false))
        XCTAssertEqual(thread.layout(at: 2), .init(startsGroup: false, endsGroup: true, showsTimestamp: false))
        XCTAssertEqual(thread.layout(at: 3), .init(startsGroup: true, endsGroup: true, showsTimestamp: false))
    }

    func testAPauseBreaksTheGroupAndShowsTheTime() {
        var thread = ConversationThread()
        thread.append(.assistantText("un"), date: at(0))
        thread.append(.assistantText("deux"), date: at(ConversationThread.groupGap + 1))
        thread.append(.assistantText("trois"), date: at(ConversationThread.timestampGap + ConversationThread.groupGap + 10))
        XCTAssertTrue(thread.layout(at: 0).endsGroup)
        XCTAssertTrue(thread.layout(at: 1).startsGroup)
        XCTAssertFalse(thread.layout(at: 1).showsTimestamp, "a short pause shows no time")
        XCTAssertTrue(thread.layout(at: 2).showsTimestamp, "a long pause does")
    }

    func testTheAnswersUnderTheLastMessageAreNotPartOfItsGroup() {
        var thread = ConversationThread()
        thread.append(.assistantText("choisis"), date: at(0))
        thread.append(.quickReplies([reply("a")]), date: at(1))
        XCTAssertTrue(thread.layout(at: 0).endsGroup)
    }

    func testSystemLinesNeverGroup() {
        var thread = ConversationThread()
        thread.append(.system("a"), date: at(0))
        thread.append(.system("b"), date: at(1))
        XCTAssertTrue(thread.layout(at: 0).endsGroup)
        XCTAssertTrue(thread.layout(at: 1).startsGroup)
    }

    func testAnUnknownIndexIsHarmless() {
        let thread = ConversationThread()
        XCTAssertEqual(thread.layout(at: 3), .init(startsGroup: true, endsGroup: true, showsTimestamp: false))
    }
}

final class TextRevealTests: XCTestCase {
    func testAnAnswerNeverTakesMoreThanAboutHalfASecond() {
        for count in [1, 2, 5, 12, 40, 200, 1_000] {
            let text = (0..<count).map { "mot\($0)" }.joined(separator: " ")
            let plan = TextReveal.plan(for: text, animated: true)
            XCTAssertEqual(plan.wordCount, count)
            XCTAssertLessThanOrEqual(plan.total, TextReveal.maxTotalSeconds + 0.000_001, "\(count) words")
            XCTAssertLessThanOrEqual(plan.perWordDelay, TextReveal.maxSecondsPerWord)
            XCTAssertEqual(plan.typingDelay, TextReveal.typingSeconds)
        }
    }

    func testReducedMotionShowsEverythingAtOnce() {
        let plan = TextReveal.plan(for: "une phrase de plusieurs mots", animated: false)
        XCTAssertTrue(plan.isImmediate)
        XCTAssertEqual(plan.total, 0)
        XCTAssertEqual(plan.wordCount, 5)
    }

    func testAnEmptyTextHasNothingToWaitFor() {
        XCTAssertTrue(TextReveal.plan(for: "   ", animated: true).isImmediate)
        XCTAssertEqual(TextReveal.wordCount(""), 0)
    }

    func testThePrefixKeepsSpacingAndNeverCutsAWord() {
        let text = "Voilà ce que  je te\npropose"
        XCTAssertEqual(TextReveal.prefix(of: text, words: 0), "")
        XCTAssertEqual(TextReveal.prefix(of: text, words: 1), "Voilà")
        XCTAssertEqual(TextReveal.prefix(of: text, words: 4), "Voilà ce que  je")
        XCTAssertEqual(TextReveal.prefix(of: text, words: 6), "Voilà ce que  je te\npropose")
        XCTAssertEqual(TextReveal.prefix(of: text, words: 99), text)
        XCTAssertEqual(TextReveal.prefix(of: text, words: -2), "")
        XCTAssertEqual(TextReveal.prefix(of: "", words: 3), "")
    }

    func testRevealingWordByWordEndsOnTheWholeText() {
        let text = "un deux trois quatre"
        let count = TextReveal.wordCount(text)
        var last = ""
        for words in 0...count {
            let part = TextReveal.prefix(of: text, words: words)
            XCTAssertTrue(text.hasPrefix(part))
            XCTAssertGreaterThanOrEqual(part.count, last.count)
            last = part
        }
        XCTAssertEqual(last, text)
    }
}
