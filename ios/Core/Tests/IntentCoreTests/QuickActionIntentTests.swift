import XCTest
import TaskCore
@testable import IntentCore

/// "Tired", "Short on time", "Something came up": the sentences (fr + en) and the pills lead to the quick actions.
/// The reorganisation itself is built by AdaptationCore; here only the intention and its route are checked.
@MainActor
final class QuickActionIntentTests: XCTestCase {
    private let tired = [
        "Je suis fatigué", "Fatigué", "Fatiguée", "Je suis fatiguée", "Je suis très fatigué", "Je suis épuisé",
        "I'm tired", "I am tired", "Tired", "I am so tired", "I'm exhausted", "Low energy"
    ]
    private let shortOnTime = [
        "Je manque de temps", "Manque de temps", "Je n'ai pas le temps", "Je n'ai pas assez de temps",
        "I'm short on time", "I am short on time", "Not enough time", "Running out of time"
    ]
    private let unexpected = [
        "J'ai un imprévu", "Un imprévu", "Imprévu", "Something came up", "Something unexpected came up", "Unexpected"
    ]

    func testTheSentencesResolveToTheQuickActions() throws {
        for text in tired { XCTAssertEqual(try resolvedIntent(text).kind, .feelTired, text) }
        for text in shortOnTime { XCTAssertEqual(try resolvedIntent(text).kind, .shortOnTime, text) }
        for text in unexpected { XCTAssertEqual(try resolvedIntent(text).kind, .unexpected, text) }
    }

    func testAnAccentOrACaseDoesNotMatter() throws {
        XCTAssertEqual(try resolvedIntent("JE SUIS FATIGUE").kind, .feelTired)
        XCTAssertEqual(try resolvedIntent("j ai un imprevu").kind, .unexpected)
    }

    func testTheQuickActionsOpenARouteAndWriteNothing() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        func route(_ text: String) -> AssistantRoute? {
            if case .route(let route) = engine.handle(text) { return route }
            return nil
        }
        XCTAssertEqual(route("Je suis fatigué"), .quickAction(.tired, minutes: nil))
        XCTAssertEqual(route("Je manque de temps"), .quickAction(.shortOnTime, minutes: nil))
        XCTAssertEqual(route("J'ai un imprévu"), .quickAction(.unexpected, minutes: nil))
        XCTAssertEqual(route("Something came up"), .quickAction(.unexpected, minutes: nil))
        XCTAssertTrue(try stores.tasks.allTasks().isEmpty)
        XCTAssertFalse(engine.canUndoLast)
    }

    func testADurationInTheSentenceIsPassedOn() throws {
        let engine = try Stores().engine()
        guard case .route(let route) = engine.handle("Imprévu d'une heure") else { return XCTFail("a route") }
        XCTAssertEqual(route, .quickAction(.unexpected, minutes: 60))
        guard case .route(let other) = engine.handle("Je manque de temps, 90 minutes") else { return XCTFail("a route") }
        XCTAssertEqual(other, .quickAction(.shortOnTime, minutes: 90))
    }

    func testTheQuickActionKindFollowsTheIntention() {
        for kind in QuickActionKind.allCases { XCTAssertEqual(QuickActionKind(kind.intentKind), kind) }
        XCTAssertEqual(QuickActionKind(.feelTired), .tired)
        XCTAssertEqual(QuickActionKind(.shortOnTime), .shortOnTime)
        XCTAssertEqual(QuickActionKind(.unexpected), .unexpected)
    }

    // MARK: Pills

    func testThePillsAreThreeAndSendASentenceThatResolvesToTheirAction() throws {
        let bank = try loadBank()
        let pills = StarterChips.quickChips(bank: bank)
        XCTAssertEqual(pills.map(\.id), ["tired", "shortOnTime", "unexpected"])
        XCTAssertEqual(pills.map(\.kind), [.feelTired, .shortOnTime, .unexpected])
        for pill in pills {
            XCTAssertEqual(try resolvedIntent(pill.text.fr).kind, pill.kind, pill.text.fr)
            XCTAssertEqual(try resolvedIntent(pill.text.en).kind, pill.kind, pill.text.en)
        }
    }

    func testThePillsAreNotPartOfTheMomentChips() {
        for hour in 0..<24 {
            let ids = StarterChips.ids(for: ChipContext(hour: hour))
            XCTAssertTrue(Set(ids).isDisjoint(with: StarterChips.quickActionIDs), "hour \(hour)")
        }
    }

    func testTheCommandBarSuggestsTheQuickActions() throws {
        let suggester = CommandSuggester(bank: try loadBank(), language: .fr)
        XCTAssertTrue(suggester.suggestions(for: "fatig").contains("Je suis fatigué"))
        XCTAssertTrue(suggester.suggestions(for: "impr").contains("J'ai un imprévu"))
    }

    // MARK: Nothing else changed

    func testExistingRequestsStillResolveTheSameWay() throws {
        XCTAssertEqual(try resolvedIntent("Planifie ma journée").kind, .planDay)
        XCTAssertEqual(try resolvedIntent("Ajoute appeler le dentiste").kind, .addTask)
        XCTAssertEqual(try resolvedIntent("Lance un minuteur de 25 minutes").kind, .startTimer)
        XCTAssertEqual(try resolvedIntent("Reporte mes tâches à demain").kind, .postponeUnfinished)
    }
}
