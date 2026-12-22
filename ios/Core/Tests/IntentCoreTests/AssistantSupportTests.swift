import XCTest
import OnboardingCore
@testable import IntentCore

final class AssistantSupportTests: XCTestCase {
    // MARK: Starter chips

    func testChipsFollowTheMoment() {
        XCTAssertEqual(StarterChips.ids(for: ChipContext(hour: 8)).first, "planDay")
        XCTAssertEqual(StarterChips.ids(for: ChipContext(hour: 14)).first, "takeStock")
        XCTAssertEqual(StarterChips.ids(for: ChipContext(hour: 21)).first, "prepareTomorrow")
        XCTAssertEqual(StarterChips.ids(for: ChipContext(hour: 2)).first, "prepareTomorrow")
    }

    func testUnsortedTasksPutPrioritiseFirst() {
        let ids = StarterChips.ids(for: ChipContext(hour: 8, unclassifiedTaskCount: 3))
        XCTAssertEqual(ids.first, "prioritize")
    }

    func testManyWaitingNotesPutEmptyingTheHeadFirst() {
        let ids = StarterChips.ids(for: ChipContext(hour: 8, unclassifiedTaskCount: 3, inboxNoteCount: 5))
        XCTAssertEqual(ids.first, "organizeThoughts")
        XCTAssertEqual(ids[1], "prioritize")
    }

    func testChipsAreUniqueKnownAndStable() {
        for hour in 0..<24 {
            for context in [ChipContext(hour: hour), ChipContext(hour: hour, unclassifiedTaskCount: 2, inboxNoteCount: 4)] {
                let ids = StarterChips.ids(for: context)
                XCTAssertEqual(Set(ids).count, ids.count)
                XCTAssertTrue((3...4).contains(ids.count))
                XCTAssertTrue(ids.allSatisfy(StarterChips.all.contains))
                XCTAssertEqual(ids, StarterChips.ids(for: context))
            }
        }
    }

    func testChipsReadTheBank() throws {
        let bank = try loadBank()
        let chips = StarterChips.chips(for: ChipContext(hour: 8), bank: bank)
        XCTAssertEqual(chips.first?.text.fr, "Planifie ma journée")
        XCTAssertEqual(chips.first?.text.en, "Plan my day")
    }

    // MARK: Command bar suggestions

    func testSuggestionsStartLikeWhatIsTyped() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr)
        XCTAssertTrue(suggester.suggestions(for: "ajou").contains("Ajoute du lait aux courses"))
        XCTAssertTrue(suggester.suggestions(for: "plan").contains("Planifie ma journée"))
        XCTAssertTrue(suggester.suggestions(for: "PRIORI").contains("Priorise mes tâches"))
        XCTAssertTrue(suggester.suggestions(for: "ajoute lait").contains("Ajoute du lait aux courses"))
    }

    func testSuggestionsFollowTheLanguage() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .en)
        XCTAssertTrue(suggester.suggestions(for: "add").contains("Add milk to the shopping list"))
        XCTAssertFalse(suggester.suggestions(for: "ajou").contains("Ajoute du lait aux courses"))
    }

    func testNothingForABlankFieldAndNeverMoreThanFour() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr)
        XCTAssertTrue(suggester.suggestions(for: "").isEmpty)
        XCTAssertTrue(suggester.suggestions(for: "   ").isEmpty)
        XCTAssertTrue(suggester.suggestions(for: "e").count <= CommandSuggester.maxSuggestions)
        XCTAssertTrue(suggester.suggestions(for: "zzzz").isEmpty)
    }

    func testTheSentenceAlreadyTypedIsNotSuggestedAgain() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr)
        XCTAssertFalse(suggester.suggestions(for: "planifie ma journée").contains("Planifie ma journée"))
    }

    func testGoalCompletionsAreAddedAfterTheExamples() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr) { typed in
            typed.lowercased().hasPrefix("mar") ? ["préparer un marathon"] : []
        }
        let result = suggester.suggestions(for: "mar")
        XCTAssertEqual(result.last, "préparer un marathon", "bank sentences first, goal endings after")
    }

    func testSuggestionsAreDeterministic() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr)
        XCTAssertEqual(suggester.suggestions(for: "a"), suggester.suggestions(for: "a"))
    }

    func testVeryLongTypedTextGivesNothing() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr)
        XCTAssertTrue(suggester.suggestions(for: String(repeating: "a", count: 1_000)).isEmpty)
    }

    // MARK: History

    func testTheHistoryKeepsTheLastEntriesOnly() {
        var log = ConversationLog()
        let date = Date(timeIntervalSince1970: 0)
        for index in 0..<(ConversationLog.capacity + 10) {
            log.record(.request, text: "demande \(index)", date: date)
        }
        XCTAssertEqual(log.entries.count, ConversationLog.capacity)
        XCTAssertEqual(log.entries.first?.text, "demande 10")
        XCTAssertEqual(log.entries.last?.text, "demande \(ConversationLog.capacity + 9)")
    }

    func testTheHistoryShortensAndIgnoresBlankText() {
        var log = ConversationLog()
        let date = Date(timeIntervalSince1970: 0)
        log.record(.request, text: "   \n ", date: date)
        XCTAssertTrue(log.isEmpty)
        log.record(.request, text: String(repeating: "a", count: 500), date: date)
        XCTAssertEqual(log.entries[0].text.count, ConversationLog.maxTextLength)
        log.record(.request, text: "deux\nlignes   ici", date: date)
        XCTAssertEqual(log.entries[1].text, "deux lignes ici")
    }

    func testTheHistoryIsErasedInOneGestureAndSurvivesEncoding() throws {
        var log = ConversationLog()
        let date = Date(timeIntervalSince1970: 100)
        log.record(.request, text: "Ajoute du lait", date: date)
        log.record(.action, text: "assistant.history.approved", argument: "1", date: date)
        let restored = ConversationLog.decode(log.encoded())
        XCTAssertEqual(restored, log)
        log.clear()
        XCTAssertTrue(log.isEmpty)
        XCTAssertTrue(ConversationLog.decode(nil).isEmpty)
        XCTAssertTrue(ConversationLog.decode(Data("garbage".utf8)).isEmpty, "an unreadable history is an empty one")
    }
}
