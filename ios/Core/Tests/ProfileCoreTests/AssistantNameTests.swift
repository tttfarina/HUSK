import XCTest
import SwiftData
@testable import ProfileCore

final class AssistantNameTests: XCTestCase {
    func testSuggestionsAreSixDistinctValidNames() {
        XCTAssertEqual(AssistantName.suggestions.count, 6)
        XCTAssertEqual(Set(AssistantName.suggestions).count, 6)
        for name in AssistantName.suggestions {
            XCTAssertNil(AssistantName.problem(name), name)
        }
    }

    func testBlankNameIsEmpty() {
        XCTAssertEqual(AssistantName.problem(""), .empty)
        XCTAssertEqual(AssistantName.problem("  \n "), .empty)
    }

    func testLengthLimitIsThirtyCharactersAndNeverCuts() {
        XCTAssertNil(AssistantName.problem(String(repeating: "a", count: 30)))
        XCTAssertEqual(AssistantName.problem(String(repeating: "a", count: 31)), .tooLong)
        XCTAssertNil(AssistantName.clean(String(repeating: "a", count: 31)))
    }

    func testDigitsAreRefused() {
        XCTAssertEqual(AssistantName.problem("Bot2"), .containsDigit)
        XCTAssertEqual(AssistantName.problem("06 12 34 56 78"), .containsDigit)
    }

    func testLinksAreRefused() {
        XCTAssertEqual(AssistantName.problem("https://x.io"), .containsLink)
        XCTAssertEqual(AssistantName.problem("www"), .containsLink)
        XCTAssertEqual(AssistantName.problem("max@mail"), .containsLink)
        XCTAssertEqual(AssistantName.problem("super.app"), .containsLink)
        XCTAssertNil(AssistantName.problem("Mme. Léa"), "a dot followed by a space is not a link")
    }

    func testAccentsEmojiAndSeveralWordsAreFine() {
        XCTAssertNil(AssistantName.problem("Zoé"))
        XCTAssertNil(AssistantName.problem("Petit Chat 🐱"))
        XCTAssertNil(AssistantName.problem("Mon-Aide"))
    }

    func testNormalizedCollapsesWhitespace() {
        XCTAssertEqual(AssistantName.normalized("  Petit \n  Chat "), "Petit Chat")
        XCTAssertEqual(AssistantName.clean("  Mila "), "Mila")
    }

    func testDisplayFallsBackToTheDefaultName() {
        XCTAssertEqual(AssistantName.display(nil), "Assistant")
        XCTAssertEqual(AssistantName.display("   "), "Assistant")
        XCTAssertEqual(AssistantName.display("Bot2"), "Assistant")
        XCTAssertEqual(AssistantName.display(" Léo "), "Léo")
    }

    func testInitialIsAnUppercaseLetter() {
        XCTAssertEqual(AssistantName.initial("léo"), "L")
        XCTAssertEqual(AssistantName.initial(nil), "A")
    }

    // MARK: Profile

    @MainActor
    func testProfileValidationAcceptsBlankAndRefusesInvalidAssistantName() {
        let profile = Profile(displayName: "Zoé")
        XCTAssertNil(profile.assistantName, "a new field is empty by default (lightweight migration)")
        XCTAssertFalse(ProfileValidator.issues(in: profile, requireName: true, now: Date()).contains(.assistantNameInvalid))
        profile.assistantName = "  "
        XCTAssertFalse(ProfileValidator.issues(in: profile, requireName: true, now: Date()).contains(.assistantNameInvalid))
        profile.assistantName = "Bot9"
        XCTAssertTrue(ProfileValidator.issues(in: profile, requireName: true, now: Date()).contains(.assistantNameInvalid))
    }

    @MainActor
    func testAssistantNameIsSavedRestoredAndExported() throws {
        let container = try ModelContainer(
            for: Profile.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = ProfileStore(context: container.mainContext)
        let profile = try store.loadOrCreate()
        profile.displayName = "Zoé"
        profile.assistantName = "Mila"
        try store.save(profile)

        profile.assistantName = "Sam"
        store.discardChanges()
        XCTAssertEqual(profile.assistantName, "Mila")

        let data = try store.exportData()
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["assistantName"] as? String, "Mila")
    }

    @MainActor
    func testInvalidAssistantNameIsNotSaved() throws {
        let container = try ModelContainer(
            for: Profile.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let store = ProfileStore(context: container.mainContext)
        let profile = try store.loadOrCreate()
        profile.assistantName = "http://x"
        XCTAssertThrowsError(try store.save(profile))
    }
}
