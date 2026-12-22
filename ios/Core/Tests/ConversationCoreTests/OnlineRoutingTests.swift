import XCTest
import Foundation
import IntentCore
import OnboardingCore
@testable import ConversationCore

@MainActor
final class OnlineRoutingTests: XCTestCase {
    private func router(
        _ conversation: Conversation, spy: SpyOnline, gate: OnlineGate
    ) -> ResponderRouter {
        ResponderRouter(
            local: conversation.local, assistant: spy, gate: gate, notice: { id, _ in "notice:\(id.rawValue)" })
    }

    private func onlineReply() -> ConversationReply {
        ConversationReply(parts: [.text("online answer")], source: .online)
    }

    func testGreetingNeverCallsOnline() async throws {
        let conversation = try Conversation()
        let spy = SpyOnline(.reply(onlineReply()))
        let router = router(conversation, spy: spy, gate: makeGate(consent: makeConsent()))
        for text in ["merci", "Bonjour", "Tu es une IA ?", "vide ma tête", "je suis fatigué"] {
            _ = await router.respond(to: text, context: conversation.context)
        }
        XCTAssertEqual(spy.calls, 0)
    }

    func testFreeRequestGoesOnlineWhenGateIsActive() async throws {
        let conversation = try Conversation()
        let spy = SpyOnline(.reply(onlineReply()))
        let router = router(conversation, spy: spy, gate: makeGate(consent: makeConsent()))
        let reply = await router.respond(to: "organise mon anniversaire surprise", context: conversation.context)
        XCTAssertEqual(spy.calls, 1)
        XCTAssertEqual(reply.source, .online)
    }

    func testNoOnlineCallWhenGateIsClosed() async throws {
        let conversation = try Conversation()
        let closed: [OnlineGate] = [
            makeGate(consent: makeConsent(), online: false),
            makeGate(consent: makeConsent(granted: false)),
            makeGate(consent: makeConsent(), configured: false),
            makeGate(consent: makeConsent(), enabled: false)
        ]
        for gate in closed {
            let spy = SpyOnline(.reply(onlineReply()))
            let router = router(conversation, spy: spy, gate: gate)
            let reply = await router.respond(to: "organise mon anniversaire surprise", context: conversation.context)
            XCTAssertEqual(spy.calls, 0)
            XCTAssertNotEqual(reply.source, .online)
        }
    }

    func testFailureFallsBackLocallyWithShortNotice() async throws {
        let conversation = try Conversation()
        let spy = SpyOnline(.unavailable(.network))
        let router = router(conversation, spy: spy, gate: makeGate(consent: makeConsent()))
        let reply = await router.respond(to: "organise mon anniversaire surprise", context: conversation.context)
        XCTAssertEqual(spy.calls, 1)
        XCTAssertNotEqual(reply.source, .online)
        XCTAssertEqual(reply.systemLines.count, 1)
    }
}
