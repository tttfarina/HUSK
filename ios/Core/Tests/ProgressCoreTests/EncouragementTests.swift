import XCTest
import OnboardingCore
import ProfileCore
@testable import ProgressCore

final class EncouragementTests: XCTestCase {
    /// Words that would blame, count a delay or claim a calculation. None may appear in the bank.
    private let forbiddenFragments = [
        "retard", "manqu", "raté", "rate ", "échec", "echec", "dommage", "culpab", "honte",
        "late", "missed", "behind", "failed", "failure", "lost your", "streak",
        "réfléchi", "reflechi", "intelligence", " ia ", " ai ", "algorithm", "calcul"
    ]

    func testEveryContextAndToneHasTwoVariantsInBothLanguages() {
        for context in EncouragementContext.allCases {
            for tone in AssistantTone.allCases {
                let list = EncouragementBank.variants(context, tone: tone)
                XCTAssertEqual(list.count, EncouragementBank.variantsPerTone, "\(context) \(tone)")
                for item in list {
                    XCTAssertFalse(item.fr.trimmingCharacters(in: .whitespaces).isEmpty)
                    XCTAssertFalse(item.en.trimmingCharacters(in: .whitespaces).isEmpty)
                    XCTAssertNotEqual(item.fr, item.en)
                }
                XCTAssertEqual(Set(list.map(\.fr)).count, list.count, "variants differ \(context) \(tone)")
            }
        }
    }

    func testNoSentenceBlamesOrClaimsToCalculate() {
        for context in EncouragementContext.allCases {
            for tone in AssistantTone.allCases {
                for item in EncouragementBank.variants(context, tone: tone) {
                    for language in OnboardingLanguage.allCases {
                        let text = " " + item[language].lowercased() + " "
                        for fragment in forbiddenFragments {
                            XCTAssertFalse(text.contains(fragment), "\"\(text)\" contains \"\(fragment)\"")
                        }
                    }
                }
            }
        }
    }

    func testSelectionIsDeterministic() {
        for seed in -3...10 {
            let first = EncouragementBank.message(.active, tone: .warm, language: .fr, seed: seed)
            let second = EncouragementBank.message(.active, tone: .warm, language: .fr, seed: seed)
            XCTAssertEqual(first, second)
        }
    }

    func testSeedPicksDifferentVariantsAndNegativeSeedsWork() {
        let zero = EncouragementBank.message(.stageUp, tone: .neutral, language: .en, seed: 0)
        let one = EncouragementBank.message(.stageUp, tone: .neutral, language: .en, seed: 1)
        XCTAssertNotEqual(zero, one)
        XCTAssertEqual(EncouragementBank.message(.stageUp, tone: .neutral, language: .en, seed: 2), zero)
        XCTAssertFalse(EncouragementBank.message(.stageUp, tone: .neutral, language: .en, seed: -7).isEmpty)
    }

    func testTonesDiffer() {
        let warm = EncouragementBank.message(.active, tone: .warm, language: .fr, seed: 0)
        let concise = EncouragementBank.message(.active, tone: .concise, language: .fr, seed: 0)
        XCTAssertNotEqual(warm, concise)
        XCTAssertLessThan(concise.count, warm.count)
    }

    func testContextFollowsTheState() {
        let fresh = ProgressState()
        XCTAssertEqual(EncouragementBank.context(for: fresh, now: noon(0), calendar: testCalendar), .firstSteps)

        let active = state(afterTasksOnDays: [0])
        XCTAssertEqual(EncouragementBank.context(for: active, now: noon(0), calendar: testCalendar), .active)
        XCTAssertEqual(EncouragementBank.context(for: active, now: noon(5), calendar: testCalendar), .resting)
        XCTAssertEqual(
            EncouragementBank.context(for: active, justAdvanced: true, now: noon(5), calendar: testCalendar), .stageUp)
    }
}
