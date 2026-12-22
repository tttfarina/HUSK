import XCTest
@testable import OnboardingCore

final class GoalMatcherTests: XCTestCase {
    private let fr = GoalMatcher(language: .fr)
    private let en = GoalMatcher(language: .en)

    private func ids(_ matcher: GoalMatcher, _ text: String) -> [String] {
        matcher.suggestions(for: text).map(\.id)
    }

    // MARK: Empty field

    func testEmptyFieldShowsFivePopularSuggestions() {
        let result = fr.suggestions(for: "")
        XCTAssertEqual(result.count, 5)
        XCTAssertTrue(result.allSatisfy(\.isPopular))
        XCTAssertEqual(ids(fr, ""), [
            "organize_daily", "empty_mind", "stop_procrastinating", "specific_goal", "morning_routine"
        ])
    }

    func testBlankTextsShowPopularSuggestions() {
        let popular = ids(fr, "")
        XCTAssertEqual(ids(fr, "   "), popular)
        XCTAssertEqual(ids(fr, "\n\t "), popular)
    }

    func testOnlyTheOpeningPhraseShowsPopularSuggestions() {
        let popular = ids(fr, "")
        XCTAssertEqual(ids(fr, "j'aimerais"), popular)
        XCTAssertEqual(ids(fr, "J’aimerais "), popular)
        XCTAssertEqual(ids(en, "I'd like to"), ids(en, ""))
    }

    // MARK: Filtering

    func testPrefixOfAWordMatches() {
        XCTAssertEqual(ids(fr, "proc").first, "stop_procrastinating")
        XCTAssertEqual(ids(fr, "p").isEmpty, false)
    }

    func testCaseAndAccentsDoNotMatter() {
        let a = ids(fr, "débord")
        XCTAssertEqual(a.first, "not_overwhelmed")
        XCTAssertEqual(ids(fr, "DEBORD"), a)
        XCTAssertEqual(ids(fr, "Débord"), a)
        XCTAssertEqual(ids(fr, "menage").first, "housework")
        XCTAssertEqual(ids(fr, "MÉNAGE").first, "housework")
    }

    func testKeywordsMatch() {
        XCTAssertEqual(ids(fr, "sommeil").first, "sleep")
        XCTAssertEqual(ids(en, "insomnia").first, "sleep")
    }

    func testSeveralWordsNarrowTheList() {
        XCTAssertEqual(ids(fr, "arrêter de procrastiner").first, "stop_procrastinating")
        XCTAssertEqual(ids(fr, "reprendre le sport").first, "sport")
    }

    func testOpeningPhraseIsIgnored() {
        XCTAssertEqual(ids(fr, "j'aimerais arrêter de procrastiner"), ids(fr, "arrêter de procrastiner"))
        XCTAssertEqual(ids(en, "I'd like to sleep better").first, "sleep")
        XCTAssertEqual(ids(en, "I would like to sleep better"), ids(en, "sleep better"))
    }

    func testEnglishCatalog() {
        XCTAssertEqual(ids(en, "exam").first, "exam_prep")
        XCTAssertEqual(ids(en, "overwhel").first, "not_overwhelmed")
    }

    func testOtherLanguageWordsDoNotMatch() {
        XCTAssertEqual(ids(fr, "overwhelmed"), [])
    }

    func testAtMostFiveResults() {
        XCTAssertLessThanOrEqual(fr.suggestions(for: "m").count, 5)
        XCTAssertLessThanOrEqual(fr.suggestions(for: "o").count, 5)
        XCTAssertEqual(fr.suggestions(for: "o").count, 5)
    }

    func testNoResult() {
        XCTAssertEqual(ids(fr, "zzzzqx"), [])
        XCTAssertNil(fr.confidentMatch(for: "zzzzqx"))
    }

    func testTextWithoutLettersGivesNoSuggestion() {
        XCTAssertEqual(ids(fr, "🙂"), [])
        XCTAssertEqual(ids(fr, "?!..."), [])
    }

    func testEmojiNextToWordsIsIgnored() {
        XCTAssertEqual(ids(fr, "🙂 sommeil 🌙").first, "sleep")
    }

    func testVeryLongTextIsHandled() {
        let long = String(repeating: "organiser ", count: 5_000)
        let result = ids(fr, long)
        XCTAssertLessThanOrEqual(result.count, 5)
        XCTAssertEqual(result.first, "organize_daily")
        let noise = String(repeating: "xyz ", count: 100_000)
        XCTAssertEqual(ids(fr, noise), [])
    }

    func testResultsAreDeterministic() {
        for text in ["", "o", "organiser", "mieux", "m", "sport", "temps"] {
            XCTAssertEqual(ids(fr, text), ids(fr, text))
            XCTAssertEqual(fr.matches(for: text), fr.matches(for: text))
        }
    }

    func testScoresAreSortedAndTiesFollowCatalogOrder() {
        let matches = fr.matches(for: "organiser")
        XCTAssertEqual(matches.map(\.score), matches.map(\.score).sorted(by: >))
        // organize_daily is popular and first in the catalogue: it wins ties.
        XCTAssertEqual(matches.first?.suggestion.id, "organize_daily")
    }

    func testEverySuggestionIsFoundByItsOwnLabel() {
        for language in OnboardingLanguage.allCases {
            let matcher = GoalMatcher(language: language)
            for suggestion in GoalCatalog.all {
                XCTAssertEqual(
                    matcher.suggestions(for: suggestion.label[language]).first?.id, suggestion.id,
                    "\(suggestion.id) in \(language)")
            }
        }
    }

    // MARK: Confident match

    func testConfidentMatchNeedsAClearMatch() {
        XCTAssertEqual(fr.confidentMatch(for: "reprendre le sport")?.suggestion.id, "sport")
        XCTAssertNil(fr.confidentMatch(for: "faire un gâteau"))
        XCTAssertNil(fr.confidentMatch(for: "organiser mon mariage"))
        XCTAssertNil(fr.confidentMatch(for: ""))
        XCTAssertNil(fr.confidentMatch(for: "j'aimerais"))
    }

    // MARK: Normalisation

    func testNormalisation() {
        XCTAssertEqual(SearchText.tokens("Ça, c'est L'ÉTÉ !"), ["ca", "c", "est", "l", "ete"])
        XCTAssertEqual(SearchText.tokens("a🙂b"), ["a", "b"])
        XCTAssertEqual(SearchText.tokens(""), [])
        XCTAssertTrue(SearchText.sameWords("Vider  MA tête", "vider ma tete"))
        XCTAssertFalse(SearchText.sameWords("vider ma tête", "vider ma tête vite"))
    }

    // MARK: Catalogue

    func testCatalogueIsSound() {
        let all = GoalCatalog.all
        XCTAssertTrue((22...30).contains(all.count))
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids are unique")
        XCTAssertEqual(all.filter(\.isPopular).count, 5)
        XCTAssertTrue(all.contains(where: \.isComingSoon))
        for suggestion in all {
            for language in OnboardingLanguage.allCases {
                let label = suggestion.label[language]
                XCTAssertFalse(label.trimmingCharacters(in: .whitespaces).isEmpty, suggestion.id)
                XCTAssertEqual(String(label.prefix(1)), String(label.prefix(1)).lowercased(), "starts in lowercase: \(label)")
                XCTAssertFalse(suggestion.keywords[language].isEmpty, suggestion.id)
                XCTAssertLessThan(label.count, 70)
            }
        }
    }

    func testComingSoonEntriesAreSelectableLikeOthers() {
        let soon = GoalCatalog.all.filter(\.isComingSoon)
        for suggestion in soon {
            XCTAssertEqual(fr.suggestions(for: suggestion.label.fr).first?.id, suggestion.id)
        }
    }
}
