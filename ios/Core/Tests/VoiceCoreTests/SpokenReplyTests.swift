import XCTest
@testable import VoiceCore

final class SpokenReplyTests: XCTestCase {
    func testOffByDefaultLogic() {
        XCTAssertFalse(SpokenReply.shouldSpeak(enabled: false, muted: false, voiceOverRunning: false))
    }

    func testSpeaksOnlyWhenEnabledUnmutedAndVoiceOverOff() {
        XCTAssertTrue(SpokenReply.shouldSpeak(enabled: true, muted: false, voiceOverRunning: false))
        XCTAssertFalse(SpokenReply.shouldSpeak(enabled: true, muted: true, voiceOverRunning: false))
        XCTAssertFalse(SpokenReply.shouldSpeak(enabled: true, muted: false, voiceOverRunning: true))
    }

    func testRemovesMarkdownAndBullets() {
        let text = "**Voici** le plan :\n- boire de l'eau\n- `marcher`\n\n# Fin"
        XCTAssertEqual(SpokenReply.speakableText(text), "Voici le plan : boire de l'eau. marcher. Fin")
    }

    func testCollapsesSpaces() {
        XCTAssertEqual(SpokenReply.speakableText("  a   b  "), "a b")
    }

    func testLongTextIsCutAtASentenceEnd() {
        let sentence = "Une phrase de test assez courte. "
        let long = String(repeating: sentence, count: 40)
        let spoken = SpokenReply.speakableText(long)
        XCTAssertLessThanOrEqual(spoken.count, SpokenReply.maxLength)
        XCTAssertTrue(spoken.hasSuffix("."))
    }

    func testLanguageFromCode() {
        XCTAssertEqual(VoiceLanguage(code: "fr-CA"), .fr)
        XCTAssertEqual(VoiceLanguage(code: "en"), .en)
        XCTAssertEqual(VoiceLanguage(code: nil), .en)
        XCTAssertEqual(VoiceLanguage.fr.localeIdentifier, "fr-FR")
        XCTAssertEqual(VoiceLanguage.en.localeIdentifier, "en-US")
    }
}
