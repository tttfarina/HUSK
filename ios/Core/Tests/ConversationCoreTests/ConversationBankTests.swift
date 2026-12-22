import XCTest
import OnboardingCore
import ProfileCore
@testable import ConversationCore

final class ConversationBankTests: XCTestCase {
    private func bank() throws -> ConversationBank { try ConversationBank.loadBundled() }

    private func allSentences(_ bank: ConversationBank) -> [(id: SentenceID, tone: AssistantTone, text: Localized<String>)] {
        var result: [(id: SentenceID, tone: AssistantTone, text: Localized<String>)] = []
        for id in SentenceID.allCases {
            for tone in AssistantTone.allCases {
                for variant in bank.variants(id, tone: tone) { result.append((id, tone, variant)) }
            }
        }
        return result
    }

    private func tokens(_ text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    // MARK: Shape

    func testTheBundledBankLoadsAndIsVersioned() throws {
        let bank = try bank()
        XCTAssertEqual(bank.version, 1)
        XCTAssertEqual(ConversationBank.schemaVersion, 1)
    }

    func testEverySentenceExistsInEveryToneAndBothLanguages() throws {
        let bank = try bank()
        for id in SentenceID.allCases {
            for tone in AssistantTone.allCases {
                let variants = bank.variants(id, tone: tone)
                XCTAssertFalse(variants.isEmpty, "\(id) / \(tone)")
                for variant in variants {
                    XCTAssertFalse(variant.fr.isEmpty, "\(id) fr")
                    XCTAssertFalse(variant.en.isEmpty, "\(id) en")
                }
            }
        }
    }

    func testTheFileHoldsExactlyTheKnownSentences() throws {
        let bank = try bank()
        XCTAssertEqual(bank.fileSentenceIDs, Set(SentenceID.allCases.map(\.rawValue)))
    }

    func testPlaceholdersAreTheSameInBothLanguages() throws {
        let bank = try bank()
        for entry in allSentences(bank) {
            XCTAssertEqual(
                ConversationBank.placeholders(in: entry.text.fr), ConversationBank.placeholders(in: entry.text.en),
                "\(entry.id)")
        }
        XCTAssertEqual(ConversationBank.placeholders(in: "a {count} b {day}"), ["count", "day"])
        XCTAssertEqual(ConversationBank.placeholders(in: "no placeholder"), [])
    }

    func testEveryPlaceholderIsOneTheResponderFills() throws {
        let bank = try bank()
        let known: Set<String> = ["count", "day", "minutes"]
        for entry in allSentences(bank) {
            for name in ConversationBank.placeholders(in: entry.text.fr) {
                XCTAssertTrue(known.contains(name), "\(entry.id): {\(name)}")
            }
        }
    }

    func testSentencesStayShort() throws {
        let bank = try bank()
        for entry in allSentences(bank) {
            XCTAssertLessThanOrEqual(entry.text.fr.count, ConversationBank.maxSentenceLength, "\(entry.id) fr")
            XCTAssertLessThanOrEqual(entry.text.en.count, ConversationBank.maxSentenceLength, "\(entry.id) en")
        }
    }

    func testTheDayWordsExist() throws {
        let bank = try bank()
        XCTAssertEqual(bank.word("day.tomorrow", language: .fr), "demain")
        XCTAssertEqual(bank.word("day.tomorrow", language: .en), "tomorrow")
        for number in 1...7 {
            XCTAssertFalse(bank.word("day.weekday.\(number)", language: .fr).isEmpty)
            XCTAssertFalse(bank.word("day.weekday.\(number)", language: .en).isEmpty)
        }
        XCTAssertEqual(bank.word("unknown", language: .fr), "")
    }

    // MARK: Character: no AI talk, no blame

    func testNoSentenceTalksAboutThinkingOrAboutAnAI() throws {
        let bank = try bank()
        let frTokens: Set<String> = ["ia", "gpt", "llm", "robot", "chatgpt"]
        let enTokens: Set<String> = ["ai", "gpt", "llm", "robot", "chatgpt"]
        let fragments = [
            "réfléchi", "reflechi", "intelligence", "artificielle", "algorithm", "propuls", "powered", "calcul",
            "computing", "thought about", "thinking", "analys"
        ]
        for entry in allSentences(bank) {
            XCTAssertTrue(Set(tokens(entry.text.fr)).isDisjoint(with: frTokens), "\(entry.id) fr")
            XCTAssertTrue(Set(tokens(entry.text.en)).isDisjoint(with: enTokens), "\(entry.id) en")
            for fragment in fragments {
                XCTAssertFalse(entry.text.fr.lowercased().contains(fragment), "\(entry.id) fr: \(fragment)")
                XCTAssertFalse(entry.text.en.lowercased().contains(fragment), "\(entry.id) en: \(fragment)")
            }
        }
    }

    func testNoSentenceBlamesThePerson() throws {
        let bank = try bank()
        let frTokens: Set<String> = ["retard", "raté", "ratée", "échec", "paresse", "paresseux", "culpabilité", "honte", "dû"]
        let enTokens: Set<String> = ["late", "missed", "failed", "failure", "behind", "lazy", "overdue", "ashamed", "guilty"]
        let phrases = ["tu dois", "tu aurais dû", "you must", "you should have", "j'ai pensé", "i thought"]
        for entry in allSentences(bank) {
            XCTAssertTrue(Set(tokens(entry.text.fr)).isDisjoint(with: frTokens), "\(entry.id) fr")
            XCTAssertTrue(Set(tokens(entry.text.en)).isDisjoint(with: enTokens), "\(entry.id) en")
            for phrase in phrases {
                XCTAssertFalse(entry.text.fr.lowercased().contains(phrase), "\(entry.id) fr")
                XCTAssertFalse(entry.text.en.lowercased().contains(phrase), "\(entry.id) en")
            }
        }
    }

    // MARK: Picking a variant

    func testTheSameSeedAlwaysGivesTheSameSentence() throws {
        let bank = try bank()
        for seed in -3...5 {
            let first = bank.sentence(.proposalAddTask, tone: .warm, language: .fr, seed: seed)
            let second = bank.sentence(.proposalAddTask, tone: .warm, language: .fr, seed: seed)
            XCTAssertEqual(first, second)
            XCTAssertFalse(first.isEmpty)
        }
    }

    func testSeedsTurnThroughTheVariantsWithoutEverFailing() throws {
        let bank = try bank()
        let count = bank.variants(.proposalAddTask, tone: .warm).count
        XCTAssertGreaterThanOrEqual(count, 2)
        let first = bank.sentence(.proposalAddTask, tone: .warm, language: .en, seed: 0)
        let wrapped = bank.sentence(.proposalAddTask, tone: .warm, language: .en, seed: count)
        XCTAssertEqual(first, wrapped)
        XCTAssertNotEqual(first, bank.sentence(.proposalAddTask, tone: .warm, language: .en, seed: 1))
        // Extreme seeds never crash.
        _ = bank.sentence(.proposalAddTask, tone: .warm, language: .en, seed: Int.min + 1)
        _ = bank.sentence(.proposalAddTask, tone: .warm, language: .en, seed: Int.max)
    }

    func testTonesAndLanguagesDiffer() throws {
        let bank = try bank()
        let warm = bank.sentence(.followupCancelled, tone: .warm, language: .fr, seed: 0)
        let neutral = bank.sentence(.followupCancelled, tone: .neutral, language: .fr, seed: 0)
        let concise = bank.sentence(.followupCancelled, tone: .concise, language: .fr, seed: 0)
        XCTAssertEqual(Set([warm, neutral, concise]).count, 3)
        XCTAssertLessThan(concise.count, warm.count, "the concise tone uses fewer words")
        XCTAssertNotEqual(warm, bank.sentence(.followupCancelled, tone: .warm, language: .en, seed: 0))
    }

    func testPlaceholdersAreFilled() throws {
        let bank = try bank()
        let text = bank.sentence(.proposalMulti, tone: .warm, language: .fr, seed: 0, values: ["count": "3"])
        XCTAssertTrue(text.contains("3"))
        XCTAssertFalse(text.contains("{"))
        let missing = bank.sentence(.proposalMulti, tone: .warm, language: .fr, seed: 0)
        XCTAssertTrue(missing.contains("{count}"), "a value left out stays visible to the tests")
    }

    // MARK: Loading errors

    func testABrokenFileIsRefusedWithoutDetails() {
        XCTAssertThrowsError(try ConversationBank(data: Data("nope".utf8))) { error in
            XCTAssertEqual(error as? ConversationBankError, .invalidJSON)
        }
        let wrongSchema = #"{"schema_version": 9, "bank_version": 1, "sentences": {}, "words": {}}"#
        XCTAssertThrowsError(try ConversationBank(data: Data(wrongSchema.utf8))) { error in
            XCTAssertEqual(error as? ConversationBankError, .unsupportedSchema)
        }
        let empty = #"{"schema_version": 1, "bank_version": 1, "sentences": {}, "words": {}}"#
        XCTAssertThrowsError(try ConversationBank(data: Data(empty.utf8))) { error in
            XCTAssertEqual(error as? ConversationBankError, .missingSentence)
        }
    }
}
