import XCTest
import TaskCore
@testable import OnboardingCore

final class FirstActionTests: XCTestCase {
    private let fr = GoalMatcher(language: .fr)

    func testEveryActionFitsTaskLimits() {
        XCTAssertEqual(FirstActions.all.count, FirstActionID.allCases.count)
        for action in FirstActions.all {
            for language in OnboardingLanguage.allCases {
                let title = action.title[language]
                XCTAssertFalse(title.isEmpty)
                XCTAssertLessThanOrEqual(title.count, TaskLimits.titleMaxLength)
                XCTAssertFalse(action.detail[language].isEmpty)
            }
            XCTAssertTrue(TaskLimits.validMinutes.contains(action.minutes))
        }
    }

    func testEverySuggestionPointsToAnAction() {
        for suggestion in GoalCatalog.all {
            XCTAssertEqual(FirstActions.action(suggestion.firstAction).id, suggestion.firstAction)
        }
    }

    func testFallbackIsEmptyMyHead() {
        XCTAssertEqual(FirstAction.fallback.id, .emptyHead)
        XCTAssertEqual(FirstAction.fallback.title.fr, "Vider ma tête")
        XCTAssertEqual(FirstAction.fallback.minutes, 3)
    }

    func testChosenSuggestionDecides() {
        let action = FirstActionSelector.action(selectedSuggestionId: "sleep", text: "n'importe quoi", matcher: fr)
        XCTAssertEqual(action.id, .sleepTime)
    }

    func testClearFreeTextDecides() {
        let action = FirstActionSelector.action(selectedSuggestionId: nil, text: "reprendre le sport", matcher: fr)
        XCTAssertEqual(action.id, .walk)
    }

    func testNothingMatchingGivesTheDefault() {
        for text in ["", "   ", "zzzz", "🙂", "faire un gâteau"] {
            XCTAssertEqual(
                FirstActionSelector.action(selectedSuggestionId: nil, text: text, matcher: fr).id, .emptyHead, text)
        }
    }

    func testUnknownSuggestionIdFallsBackToText() {
        let action = FirstActionSelector.action(selectedSuggestionId: "removed_id", text: "", matcher: fr)
        XCTAssertEqual(action.id, .emptyHead)
    }

    func testLanguageSelection() {
        XCTAssertEqual(OnboardingLanguage(code: "fr"), .fr)
        XCTAssertEqual(OnboardingLanguage(code: "fr-CA"), .fr)
        XCTAssertEqual(OnboardingLanguage(code: "FR"), .fr)
        XCTAssertEqual(OnboardingLanguage(code: "en"), .en)
        XCTAssertEqual(OnboardingLanguage(code: "de"), .en)
        XCTAssertEqual(OnboardingLanguage(code: nil), .en)
    }
}
