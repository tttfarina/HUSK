import XCTest
import OnboardingCore
@testable import IntentCore

final class IntentBankTests: XCTestCase {
    func testTheBundledBankLoads() throws {
        let bank = try loadBank()
        XCTAssertEqual(bank.version, 1)
        XCTAssertEqual(Set(bank.intents.map(\.kind)), Set(IntentKind.allCases))
        XCTAssertEqual(bank.intents.count, IntentKind.allCases.count)
    }

    func testEveryIntentHasSomethingToMatch() throws {
        for intent in try loadBank().intents {
            let total = intent.phrases.count + intent.leads.count + intent.phrasesWithDay.count
                + (intent.containerAsLead ? 1 : 0)
            XCTAssertGreaterThan(total, 0, intent.kind.rawValue)
        }
    }

    func testTheFileIsValidJSONAndDocumentsItsMigration() throws {
        let url = try XCTUnwrap(IntentBank.bundledFileURL)
        let data = try Data(contentsOf: url)
        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let doc = try XCTUnwrap(object["doc"] as? String)
        XCTAssertTrue(doc.contains("backend/banks"))
    }

    /// Every example of the command bar sends a sentence that resolves to the intention written next to it.
    func testEveryExampleResolvesToItsIntention() throws {
        let bank = try loadBank()
        XCTAssertGreaterThanOrEqual(bank.examples.count, 10)
        for example in bank.examples {
            for language in OnboardingLanguage.allCases {
                let text = example.text[language]
                XCTAssertEqual(try resolvedIntent(text).kind, example.kind, "\(language): \(text)")
            }
        }
    }

    func testEveryIntentionIsReachableFromAnExample() throws {
        let bank = try loadBank()
        let covered = Set(bank.examples.map(\.kind))
        XCTAssertEqual(covered, Set(IntentKind.allCases))
    }

    /// Every starter chip sends a sentence that resolves to the intention written next to it, in both languages.
    func testEveryChipResolvesToItsIntention() throws {
        let bank = try loadBank()
        XCTAssertEqual(Set(bank.chips.map(\.id)), Set(StarterChips.all))
        for chip in bank.chips {
            for language in OnboardingLanguage.allCases {
                let text = chip.text[language]
                XCTAssertEqual(try resolvedIntent(text).kind, chip.kind, "\(language): \(text)")
            }
        }
    }

    func testTheSpecChipsAreThere() throws {
        let fr = try loadBank().chips.map { $0.text.fr }
        for text in ["Planifie ma journée", "Priorise mes tâches", "Organise mes pensées", "Fais le point"] {
            XCTAssertTrue(fr.contains(text), text)
        }
    }

    func testABrokenBankIsRefused() throws {
        XCTAssertThrowsError(try IntentBank(data: Data("not json".utf8))) {
            XCTAssertEqual($0 as? IntentBankError, .invalidJSON)
        }
        let url = try XCTUnwrap(IntentBank.bundledFileURL)
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])

        var wrongSchema = object
        wrongSchema["schema_version"] = 99
        XCTAssertThrowsError(try IntentBank(data: JSONSerialization.data(withJSONObject: wrongSchema))) {
            XCTAssertEqual($0 as? IntentBankError, .unsupportedSchema)
        }

        var intents = try XCTUnwrap(object["intents"] as? [[String: Any]])
        intents.removeLast()
        object["intents"] = intents
        XCTAssertThrowsError(try IntentBank(data: JSONSerialization.data(withJSONObject: object))) {
            XCTAssertEqual($0 as? IntentBankError, .badIntentList)
        }
    }

    // MARK: Days

    func testDayReferencesFromAFixedClock() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let friday = Date(timeIntervalSince1970: 1_710_496_800) // 2024-03-15 10:00 UTC
        XCTAssertEqual(DayReference.today.date(from: friday, calendar: calendar), friday)
        let tomorrow = DayReference.tomorrow.date(from: friday, calendar: calendar)
        XCTAssertEqual(calendar.component(.day, from: tomorrow), 16)
        XCTAssertEqual(calendar.component(.hour, from: tomorrow), 0)
        XCTAssertEqual(calendar.component(.day, from: DayReference.dayAfterTomorrow.date(from: friday, calendar: calendar)), 17)
        // Monday (2) is the next one, 3 days later; Friday (6) is next week, never today.
        XCTAssertEqual(calendar.component(.day, from: DayReference.weekday(2).date(from: friday, calendar: calendar)), 18)
        XCTAssertEqual(calendar.component(.day, from: DayReference.weekday(6).date(from: friday, calendar: calendar)), 22)
    }
}
