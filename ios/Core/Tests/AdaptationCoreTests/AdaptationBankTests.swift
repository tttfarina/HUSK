import XCTest
import OnboardingCore
import TaskCore
@testable import AdaptationCore

final class AdaptationBankTests: XCTestCase {
    func testTheBundledBankLoadsWithEverySentenceInBothLanguages() throws {
        let bank = try loadAdaptationBank()
        XCTAssertEqual(bank.version, 1)
        for id in AdaptationMessage.all {
            for language in OnboardingLanguage.allCases {
                XCTAssertFalse(bank.text(id, language: language).isEmpty, "\(id) \(language)")
            }
        }
        XCTAssertEqual(Set(bank.messages.keys), Set(AdaptationMessage.all), "no sentence the code never asks for")
    }

    func testTheFileIsValidJSONAndDocumentsItsMigration() throws {
        let url = try XCTUnwrap(AdaptationBank.bundledFileURL)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertTrue(try XCTUnwrap(object["doc"] as? String).contains("backend/banks"))
        XCTAssertEqual(object["schema_version"] as? Int, AdaptationBank.schemaVersion)
    }

    func testTheDemandingRulesAreASmallClosedList() throws {
        let rules = try loadAdaptationBank().demanding
        XCTAssertEqual(rules.minutes, 45)
        XCTAssertFalse(rules.domainRaws.isEmpty)
        XCTAssertLessThanOrEqual(rules.domainRaws.count, 4)
        // Only real domains of TaskCore.
        for raw in rules.domainRaws { XCTAssertNotNil(TaskDomain(rawValue: raw), raw) }
    }

    // MARK: Placeholders

    func testPlaceholdersAreReplaced() throws {
        let bank = try loadAdaptationBank()
        for language in OnboardingLanguage.allCases {
            let learned = bank.text(AdaptationMessage.learnedProposal, language: language, values: ["minutes": "45"])
            XCTAssertTrue(learned.contains("45"), learned)
            XCTAssertFalse(learned.contains("{"), learned)
            let task = bank.text(AdaptationMessage.dayEndTask, language: language, values: ["title": "Appeler"])
            XCTAssertTrue(task.contains("Appeler"), task)
            XCTAssertFalse(task.contains("{"), task)
        }
    }

    func testTheLearnedProposalSaysWhatTheSpecSays() throws {
        let fr = try loadAdaptationBank().text(AdaptationMessage.learnedProposal, language: .fr, values: ["minutes": "40"])
        XCTAssertEqual(fr, "D'habitude, ce type de tâche prend environ 40 min. Mettre 40 min ?")
    }

    func testAnUnknownIdGivesNothing() throws {
        XCTAssertEqual(try loadAdaptationBank().text("nope", language: .fr), "")
    }

    // MARK: Tone: no guilt

    private static let forbiddenWords: Set<String> = [
        "echec", "echecs", "echouer", "retard", "retards", "rate", "ratee", "rates", "ratees", "paresse", "paresseux",
        "fail", "failed", "failure", "late", "behind", "missed", "overdue", "lazy", "laziness", "guilty"
    ]

    private func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
    }

    func testNoSentenceBlamesThePerson() throws {
        let bank = try loadAdaptationBank()
        for (id, message) in bank.messages {
            for text in [message.fr, message.en] {
                for word in words(text) {
                    XCTAssertFalse(Self.forbiddenWords.contains(word), "\(id): \(word)")
                    XCTAssertFalse(word.hasPrefix("retard") || word.hasPrefix("echec"), "\(id): \(word)")
                }
            }
        }
    }

    func testTheCheckFindsAGuiltySentence() {
        XCTAssertTrue(words("C'est un échec, tu es en retard !").contains { Self.forbiddenWords.contains($0) })
        XCTAssertTrue(words("Tâche ratée").contains { Self.forbiddenWords.contains($0) })
        XCTAssertTrue(words("You are late, it failed").contains { Self.forbiddenWords.contains($0) })
        XCTAssertFalse(words("Ta journée est bien remplie.").contains { Self.forbiddenWords.contains($0) })
    }

    // MARK: A broken bank is refused

    func testABrokenBankIsRefused() throws {
        XCTAssertThrowsError(try AdaptationBank(data: Data("not json".utf8))) {
            XCTAssertEqual($0 as? AdaptationBankError, .invalidJSON)
        }
        let url = try XCTUnwrap(AdaptationBank.bundledFileURL)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])

        var wrongSchema = object
        wrongSchema["schema_version"] = 99
        XCTAssertThrowsError(try AdaptationBank(data: JSONSerialization.data(withJSONObject: wrongSchema))) {
            XCTAssertEqual($0 as? AdaptationBankError, .unsupportedSchema)
        }

        var messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
        messages.removeLast()
        object["messages"] = messages
        XCTAssertThrowsError(try AdaptationBank(data: JSONSerialization.data(withJSONObject: object))) {
            XCTAssertEqual($0 as? AdaptationBankError, .badMessages)
        }
    }
}
