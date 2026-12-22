import XCTest
import ProfileCore
import OnboardingCore
import TaskCore
import ShoppingCore
@testable import IntentCore

final class FollowUpParserTests: XCTestCase {
    private func parse(_ text: String, pending: Bool = true) throws -> FollowUpParse? {
        FollowUpParser.parse(text, resolver: try makeResolver(), hasPending: pending)
    }

    private func change(_ day: DayReference, _ target: CardTarget) -> FollowUpParse {
        .change(FollowUp(change: .day(day), target: target))
    }

    // MARK: Day

    func testPutItOnTomorrow() throws {
        XCTAssertEqual(try parse("mets-la à demain"), change(.tomorrow, .unspecified))
        XCTAssertEqual(try parse("Mets la à demain"), change(.tomorrow, .unspecified))
        XCTAssertEqual(try parse("make it tomorrow"), change(.tomorrow, .unspecified))
    }

    func testABareDayChangesEveryCard() throws {
        XCTAssertEqual(try parse("demain"), change(.tomorrow, .all))
        XCTAssertEqual(try parse("plutôt vendredi"), change(.weekday(6), .all))
        XCTAssertEqual(try parse("ce soir"), change(.today, .all))
    }

    func testADayForOneCard() throws {
        XCTAssertEqual(try parse("la deuxième pour demain"), change(.tomorrow, .index(2)))
        XCTAssertEqual(try parse("mets la dernière à lundi"), change(.weekday(2), .last))
    }

    func testAPeriodOfTheDayAsksTheDay() throws {
        XCTAssertEqual(try parse("plutôt le soir"), .askDay(.all))
        XCTAssertEqual(try parse("rather in the morning"), .askDay(.all))
    }

    // MARK: Duration

    func testADurationAloneIsAboutOneCardToChoose() throws {
        XCTAssertEqual(try parse("30 minutes"), .change(FollowUp(change: .minutes(30), target: .unspecified)))
        XCTAssertEqual(try parse("plutôt 20 min"), .change(FollowUp(change: .minutes(20), target: .unspecified)))
        XCTAssertEqual(
            try parse("la deuxième 45 minutes"), .change(FollowUp(change: .minutes(45), target: .index(2))))
    }

    // MARK: Leaving a card out

    func testNotTheSecondOne() throws {
        XCTAssertEqual(
            try parse("finalement non pour la deuxième"), .change(FollowUp(change: .exclude, target: .index(2))))
        XCTAssertEqual(try parse("enlève la dernière"), .change(FollowUp(change: .exclude, target: .last)))
        XCTAssertEqual(try parse("remove the second one"), .change(FollowUp(change: .exclude, target: .index(2))))
        XCTAssertEqual(try parse("pas ça"), .change(FollowUp(change: .exclude, target: .unspecified)))
    }

    func testRemovingEverythingOnlyLeavesCardsOut() throws {
        XCTAssertEqual(try parse("supprime tout"), .change(FollowUp(change: .exclude, target: .all)))
    }

    func testNoAloneCancelsTheWaitingProposal() throws {
        XCTAssertEqual(try parse("non"), .cancelProposal)
        XCTAssertEqual(try parse("laisse tomber"), .cancelProposal)
        XCTAssertEqual(try parse("never mind"), .cancelProposal)
        XCTAssertNil(try parse("non", pending: false))
    }

    func testANegationWithADayIsNotAFollowUp() throws {
        XCTAssertNil(try parse("pas demain"))
    }

    // MARK: Approval never goes through the text

    func testYesAndOkOnlyPointToTheButton() throws {
        for text in ["oui", "ok", "OK !", "valide", "c'est bon", "yes", "approve", "sounds good"] {
            XCTAssertEqual(try parse(text), .approvalHint, text)
        }
        XCTAssertNil(try parse("oui", pending: false))
    }

    // MARK: Also

    func testAlsoStartsANewRequest() throws {
        XCTAssertEqual(try parse("ajoute aussi du pain"), .addMore("ajoute du pain"))
        XCTAssertEqual(try parse("also add bread"), .addMore("add bread"))
        XCTAssertEqual(try parse("et aussi appeler Paul"), .addMore("appeler Paul"))
        XCTAssertEqual(try parse("ajoute aussi du pain", pending: false), .addMore("ajoute du pain"))
        XCTAssertNil(try parse("aussi"))
    }

    // MARK: New requests are left alone

    func testNewRequestsAreNotFollowUps() throws {
        for text in [
            "appeler Paul demain", "planifie ma journée", "ajoute du lait aux courses", "je suis fatigué",
            "reporte mes tâches à demain", "lance un minuteur de 25 minutes", "pas le temps"
        ] {
            XCTAssertNil(try parse(text), text)
        }
    }

    func testWithoutAWaitingProposalOnlyClearFormsAreRead() throws {
        XCTAssertNil(try parse("demain", pending: false))
        XCTAssertNil(try parse("30 minutes", pending: false))
        XCTAssertEqual(try parse("mets-la à demain", pending: false), change(.tomorrow, .unspecified))
    }

    func testBlankAndVeryLongTextsAreNotFollowUps() throws {
        XCTAssertNil(try parse(""))
        XCTAssertNil(try parse("   "))
        XCTAssertNil(try parse(String(repeating: "demain ", count: 100)))
    }

    func testTheSameSentenceAlwaysGivesTheSameAnswer() throws {
        XCTAssertEqual(try parse("mets-la à demain"), try parse("mets-la à demain"))
    }
}

@MainActor
final class FollowUpApplierTests: XCTestCase {
    private func makeProposal(_ engine: AssistantEngine) throws -> Proposal {
        let intents = [
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "Appeler Paul")),
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "Réserver le dentiste", minutes: 20)),
            ResolvedIntent(kind: .addShopping, parameters: IntentParameters(items: [ShoppingEntry(name: "lait")]))
        ]
        guard case .proposal(let proposal) = engine.outcome(forIntents: intents) else {
            throw TestFailure.unexpected("proposal")
        }
        return proposal
    }

    func testTargetsAreResolvedAgainstTheCards() throws {
        let stores = try Stores()
        let proposal = try makeProposal(try stores.engine())
        let ids = proposal.cards.map(\.id)
        XCTAssertEqual(FollowUpApplier.resolve(.all, in: proposal), .cards(ids))
        XCTAssertEqual(FollowUpApplier.resolve(.index(2), in: proposal), .cards([ids[1]]))
        XCTAssertEqual(FollowUpApplier.resolve(.last, in: proposal), .cards([ids[2]]))
        XCTAssertEqual(FollowUpApplier.resolve(.card(ids[0]), in: proposal), .cards([ids[0]]))
        XCTAssertEqual(FollowUpApplier.resolve(.index(4), in: proposal), .outOfRange)
        XCTAssertEqual(FollowUpApplier.resolve(.index(0), in: proposal), .outOfRange)
        XCTAssertEqual(FollowUpApplier.resolve(.card(UUID()), in: proposal), .outOfRange)
        XCTAssertEqual(FollowUpApplier.resolve(.unspecified, in: proposal), .ambiguous)
    }

    func testOnlyOneCardMakesItObvious() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        guard case .proposal(let proposal) = engine.handle("Ajoute appeler le dentiste") else {
            return XCTFail("expected a proposal")
        }
        XCTAssertEqual(proposal.cards.count, 1)
        XCTAssertEqual(FollowUpApplier.resolve(.unspecified, in: proposal), .cards([proposal.cards[0].id]))
    }

    func testChangingTheDayOnlyTouchesCardsThatHaveOne() throws {
        let stores = try Stores()
        let proposal = try makeProposal(try stores.engine())
        let ids = proposal.cards.map(\.id)
        let changed = FollowUpApplier.apply(.day(.tomorrow), to: ids, in: proposal)
        XCTAssertEqual(changed, 2, "the shopping article has no day")
        XCTAssertEqual(proposal.cards[0].day, .tomorrow)
        XCTAssertEqual(proposal.cards[1].day, .tomorrow)
        XCTAssertNil(proposal.cards[2].day)
        XCTAssertEqual(FollowUpApplier.apply(.day(.tomorrow), to: [ids[2]], in: proposal), 0)
    }

    func testChangingTheDuration() throws {
        let stores = try Stores()
        let proposal = try makeProposal(try stores.engine())
        let ids = proposal.cards.map(\.id)
        XCTAssertEqual(FollowUpApplier.apply(.minutes(45), to: [ids[1]], in: proposal), 1)
        XCTAssertEqual(proposal.cards[1].minutes, 45)
        XCTAssertEqual(FollowUpApplier.apply(.minutes(0), to: [ids[1]], in: proposal), 0, "an invalid duration is refused")
        XCTAssertEqual(proposal.cards[1].minutes, 45)
    }

    func testLeavingACardOutIsReversibleAndDeletesNothing() throws {
        let stores = try Stores()
        let proposal = try makeProposal(try stores.engine())
        let ids = proposal.cards.map(\.id)
        XCTAssertEqual(FollowUpApplier.apply(.exclude, to: [ids[1]], in: proposal), 1)
        XCTAssertFalse(proposal.isIncluded(ids[1]))
        XCTAssertEqual(proposal.cards.count, 3, "the card is still there, only left out")
        XCTAssertEqual(proposal.approveCount, 2)
        XCTAssertEqual(FollowUpApplier.apply(.exclude, to: [ids[1]], in: proposal), 0, "already left out")
        proposal.setIncluded(ids[1], true)
        XCTAssertEqual(proposal.approveCount, 3)
    }

    func testNothingChangesOnceTheProposalIsClosed() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        let proposal = try makeProposal(engine)
        engine.cancel(proposal)
        let ids = proposal.cards.map(\.id)
        XCTAssertEqual(FollowUpApplier.apply(.day(.tomorrow), to: ids, in: proposal), 0)
        XCTAssertEqual(FollowUpApplier.apply(.exclude, to: ids, in: proposal), 0)
        XCTAssertNil(proposal.cards[0].day)
    }

    func testApprovingAfterAFollowUpWritesTheChangedCard() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        guard case .proposal(let proposal) = engine.handle("Ajoute appeler le dentiste") else {
            return XCTFail("expected a proposal")
        }
        FollowUpApplier.apply(.day(.tomorrow), to: [proposal.cards[0].id], in: proposal)
        FollowUpApplier.apply(.minutes(30), to: [proposal.cards[0].id], in: proposal)
        XCTAssertTrue(try stores.tasks.allTasks().isEmpty, "a follow-up writes nothing")
        engine.approve(proposal)
        let task = try XCTUnwrap(try stores.tasks.allTasks().first)
        XCTAssertEqual(task.estimatedMinutes, 30)
        let planned = try XCTUnwrap(task.plannedDate)
        XCTAssertTrue(stores.calendar.isDate(planned, inSameDayAs: stores.current.addingTimeInterval(86_400)))
    }
}

@MainActor
final class MultipleIntentsEngineTests: XCTestCase {
    func testSeveralIntentsMakeOneProposalInTheOrderSaid() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        let outcome = engine.outcome(forIntents: [
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "Appeler Paul", day: .tomorrow)),
            ResolvedIntent(kind: .addShopping, parameters: IntentParameters(items: [
                ShoppingEntry(name: "lait"), ShoppingEntry(name: "pain", quantity: "2")])),
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "Réserver le dentiste", minutes: 20))
        ])
        guard case .proposal(let proposal) = outcome else { return XCTFail("expected a proposal") }
        XCTAssertEqual(proposal.introKey, "assistant.proposal.multi")
        XCTAssertEqual(proposal.cards.map(\.kind), [.createTask, .addShoppingItem, .addShoppingItem, .createTask])
        XCTAssertEqual(proposal.cards.map(\.title), ["Appeler Paul", "lait", "pain", "Réserver le dentiste"])
        XCTAssertEqual(proposal.cards[0].day, .tomorrow)
        XCTAssertEqual(proposal.cards[3].minutes, 20)
        XCTAssertEqual(proposal.state, .pending)
    }

    func testNothingIsWrittenBeforeApprovalAndApprovalWritesEverything() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        let outcome = engine.outcome(forIntents: [
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "Appeler Paul")),
            ResolvedIntent(kind: .addShopping, parameters: IntentParameters(items: [ShoppingEntry(name: "lait")]))
        ])
        guard case .proposal(let proposal) = outcome else { return XCTFail("expected a proposal") }
        XCTAssertTrue(try stores.titles().isEmpty)
        XCTAssertTrue(try stores.shopping.allItems().isEmpty)
        let result = engine.approve(proposal)
        XCTAssertEqual(result, ApprovalResult(applied: 2, alreadyThere: 0, failed: 0))
        XCTAssertEqual(try stores.titles(), ["Appeler Paul"])
        XCTAssertEqual(try stores.shopping.allItems().map(\.name), ["lait"])
    }

    func testCancellingLeavesNoTrace() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        let outcome = engine.outcome(forIntents: [
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "A")),
            ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "B"))
        ])
        guard case .proposal(let proposal) = outcome else { return XCTFail("expected a proposal") }
        engine.cancel(proposal)
        XCTAssertEqual(proposal.state, .cancelled)
        XCTAssertTrue(try stores.titles().isEmpty)
    }

    func testOtherKindsOfIntentAreIgnoredAndNoIntentIsEmpty() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        if case .empty = engine.outcome(forIntents: []) {} else { XCTFail("expected empty") }
        if case .empty = engine.outcome(forIntents: [ResolvedIntent(kind: .brainDump)]) {} else {
            XCTFail("a screen to open is not a card")
        }
    }

    func testTheNumberOfCardsIsCapped() throws {
        let stores = try Stores()
        let engine = try stores.engine()
        let intents = (1...30).map { ResolvedIntent(kind: .addTask, parameters: IntentParameters(title: "T\($0)")) }
        guard case .proposal(let proposal) = engine.outcome(forIntents: intents) else {
            return XCTFail("expected a proposal")
        }
        XCTAssertEqual(proposal.cards.count, AssistantEngine.maxMultiCards)
        XCTAssertEqual(proposal.cards.first?.title, "T1")
    }
}

@MainActor
final class ConversationContextTests: XCTestCase {
    private func proposal(_ stores: Stores, _ text: String = "Ajoute appeler le dentiste") throws -> (AssistantEngine, Proposal) {
        let engine = try stores.engine()
        guard case .proposal(let value) = engine.handle(text) else { throw TestFailure.unexpected(text) }
        return (engine, value)
    }

    func testAFreshContextRemembersNothing() {
        let context = ConversationContext(language: .en, tone: .concise)
        XCTAssertNil(context.lastProposal)
        XCTAssertNil(context.pendingProposal)
        XCTAssertEqual(context.turn, 0)
        XCTAssertTrue(context.canAskPrecision)
        XCTAssertFalse(context.lastWasShopping)
        XCTAssertEqual(context.language, .en)
        XCTAssertEqual(context.tone, .concise)
    }

    func testTheLastProposalIsPendingOnlyWhileItWaits() throws {
        let stores = try Stores()
        let (engine, value) = try proposal(stores)
        var context = ConversationContext()
        context.recordTurn(proposal: value, askedQuestion: false)
        XCTAssertTrue(context.pendingProposal === value)
        engine.cancel(value)
        XCTAssertNil(context.pendingProposal)
        XCTAssertTrue(context.lastProposal === value)
    }

    func testAReplyWithoutProposalKeepsTheLastOne() throws {
        let stores = try Stores()
        let (_, value) = try proposal(stores)
        var context = ConversationContext()
        context.recordTurn(proposal: value, askedQuestion: false)
        context.recordTurn(proposal: nil, askedQuestion: false)
        XCTAssertTrue(context.lastProposal === value)
        XCTAssertEqual(context.turn, 2)
    }

    func testQuestionsInARowAreLimitedToThree() {
        var context = ConversationContext()
        for _ in 0..<2 { context.recordTurn(proposal: nil, askedQuestion: true) }
        XCTAssertTrue(context.canAskPrecision)
        context.recordTurn(proposal: nil, askedQuestion: true)
        XCTAssertEqual(context.precisionStreak, ConversationContext.maxPrecisionStreak)
        XCTAssertFalse(context.canAskPrecision)
        context.recordTurn(proposal: nil, askedQuestion: false)
        XCTAssertEqual(context.precisionStreak, 0)
        XCTAssertTrue(context.canAskPrecision)
    }

    func testResetForgetsTheConversationButKeepsLanguageAndTone() throws {
        let stores = try Stores()
        let (_, value) = try proposal(stores)
        var context = ConversationContext(language: .en, tone: .neutral)
        context.recordTurn(proposal: value, askedQuestion: true)
        context.reset()
        XCTAssertNil(context.lastProposal)
        XCTAssertEqual(context.turn, 0)
        XCTAssertEqual(context.precisionStreak, 0)
        XCTAssertEqual(context.language, .en)
        XCTAssertEqual(context.tone, .neutral)
    }

    func testShoppingProposalsAreRecognised() throws {
        let stores = try Stores()
        let (_, shopping) = try proposal(stores, "Achète du lait et du pain")
        var context = ConversationContext()
        context.recordTurn(proposal: shopping, askedQuestion: false)
        XCTAssertTrue(context.lastWasShopping)
        let (_, task) = try proposal(stores)
        context.recordTurn(proposal: task, askedQuestion: false)
        XCTAssertFalse(context.lastWasShopping)
    }
}

final class ResolverReadingTests: XCTestCase {
    func testReadFindsTheDayAndTheDurationAndKeepsTheOtherWords() throws {
        let resolver = try makeResolver()
        let day = try XCTUnwrap(resolver.read("mets-la à demain"))
        XCTAssertEqual(day.day, .tomorrow)
        XCTAssertNil(day.minutes)
        XCTAssertEqual(day.leftover, ["mets", "la", "a"])
        let duration = try XCTUnwrap(resolver.read("30 minutes"))
        XCTAssertEqual(duration.minutes, 30)
        XCTAssertEqual(duration.leftover, [])
        XCTAssertNil(resolver.read("   "))
        XCTAssertNil(resolver.read(String(repeating: "a", count: IntentResolver.maxCommandLength + 1)))
    }

    func testAPieceBecomesATaskWithItsDayAndDuration() throws {
        let resolver = try makeResolver()
        let intent = try XCTUnwrap(resolver.resolveAsTask("appeler Paul demain 20 minutes"))
        XCTAssertEqual(intent.kind, .addTask)
        XCTAssertEqual(intent.parameters.title, "appeler Paul")
        XCTAssertEqual(intent.parameters.day, .tomorrow)
        XCTAssertEqual(intent.parameters.minutes, 20)
        XCTAssertEqual(try XCTUnwrap(resolver.resolveAsTask("réserver le dentiste")).parameters.title, "réserver le dentiste")
        XCTAssertNil(resolver.resolveAsTask(""))
        XCTAssertNil(resolver.resolveAsTask("demain"), "a day alone is not a task")
    }

    func testCourtesyOnlyPiecesAreRecognised() throws {
        let resolver = try makeResolver()
        XCTAssertTrue(resolver.isCourtesyOnly("merci"))
        XCTAssertTrue(resolver.isCourtesyOnly("Bonjour"))
        XCTAssertTrue(resolver.isCourtesyOnly("thank you"))
        XCTAssertFalse(resolver.isCourtesyOnly("appeler Paul"))
        XCTAssertFalse(resolver.isCourtesyOnly(""))
    }

    func testBareGroceries() throws {
        let resolver = try makeResolver()
        XCTAssertEqual(resolver.bareGroceries("du pain")?.map(\.name), ["pain"])
        XCTAssertNil(resolver.bareGroceries("appeler Paul"))
        XCTAssertNil(resolver.bareGroceries(""))
        XCTAssertTrue(resolver.areAllGroceries([ShoppingEntry(name: "lait")]))
        XCTAssertFalse(resolver.areAllGroceries([ShoppingEntry(name: "lait"), ShoppingEntry(name: "appeler Paul")]))
        XCTAssertFalse(resolver.areAllGroceries([]))
    }
}
