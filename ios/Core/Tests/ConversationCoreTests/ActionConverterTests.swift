import XCTest
import IntentCore
import TaskCore
@testable import ConversationCore

/// The actions of the server become cards only after the phone checks them again.
@MainActor
final class ActionConverterTests: XCTestCase {
    private let calendar = OnlineClock.calendar

    private func source(
        _ title: String = "Trier les papiers", day: String? = "2024-03-18", start: Int? = nil, minutes: Int = 30,
        done: Bool = false
    ) -> OnlineItemSource {
        OnlineItemSource(
            id: UUID(), title: title, plannedDate: day.map(OnlineClock.day), startMinute: start, minutes: minutes, isDone: done)
    }

    private func converter(_ refs: [String: OnlineItemSource] = [:]) -> ActionConverter {
        ActionConverter(now: OnlineClock.now, calendar: calendar, refs: refs)
    }

    private func task(
        _ title: String = "Appeler le plombier", date: String? = "2024-03-16", start: String? = nil, minutes: Int = 15
    ) -> OnlineAction {
        .createTask(id: nil, title: title, date: date, startTime: start, durationMinutes: minutes)
    }

    private func plan(
        _ title: String = "Déménagement", date: String = "2024-04-10", start: String? = nil,
        milestones: [OnlineMilestone]
    ) -> OnlineAction {
        .createEventPlan(
            id: nil, title: title, eventKind: "moving", eventDate: date, eventStartTime: start, milestones: milestones)
    }

    private func milestone(
        _ title: String, _ date: String, minutes: Int = 60, steps: [(String, Int)] = []
    ) -> OnlineMilestone {
        OnlineMilestone(
            title: title, date: date, durationMinutes: minutes,
            subtasks: steps.map { OnlineSubtask(title: $0.0, durationMinutes: $0.1) })
    }

    // MARK: create_task

    func testATaskBecomesACardWithItsDayTimeAndDuration() {
        let result = converter().convert([task(start: "14:00")])
        XCTAssertEqual(result.dropped, 0)
        let card = result.cards.first
        XCTAssertEqual(card?.kind, .createTask)
        XCTAssertEqual(card?.title, "Appeler le plombier")
        XCTAssertEqual(card?.minutes, 15)
        XCTAssertEqual(card?.exactDay, OnlineClock.day("2024-03-16"))
        XCTAssertEqual(card?.startMinute, 14 * 60)
        XCTAssertNil(card?.day)
        XCTAssertEqual(card?.isComplete, true)
    }

    func testATaskWithoutADayStaysWithoutADay() {
        let card = converter().convert([task(date: nil)]).cards.first
        XCTAssertNil(card?.exactDay)
        XCTAssertNil(card?.startMinute)
    }

    func testATimeAlreadyGoneTodayIsNotUsedButTheTaskStays() {
        // It is 10:00 on 2024-03-15.
        let past = converter().convert([task(date: "2024-03-15", start: "08:00")]).cards.first
        XCTAssertEqual(past?.exactDay, OnlineClock.day("2024-03-15"))
        XCTAssertNil(past?.startMinute)
        let later = converter().convert([task(date: "2024-03-15", start: "16:00")]).cards.first
        XCTAssertEqual(later?.startMinute, 16 * 60)
        let tomorrow = converter().convert([task(date: "2024-03-16", start: "08:00")]).cards.first
        XCTAssertEqual(tomorrow?.startMinute, 8 * 60)
    }

    func testDatesOutsideTheWindowDropTheAction() {
        XCTAssertEqual(converter().convert([task(date: "2024-03-14")]).dropped, 1, "yesterday")
        XCTAssertEqual(converter().convert([task(date: "2026-03-15")]).cards.count, 1, "730 days is the last day")
        XCTAssertEqual(converter().convert([task(date: "2026-03-16")]).dropped, 1, "731 days")
        XCTAssertEqual(converter().convert([task(date: "2024-02-30")]).dropped, 1)
    }

    func testDurationsAreCheckedAgain() {
        XCTAssertEqual(converter().convert([task(minutes: 4)]).dropped, 1)
        XCTAssertEqual(converter().convert([task(minutes: 481)]).dropped, 1)
        XCTAssertEqual(converter().convert([task(minutes: 480)]).cards.count, 1)
    }

    func testTextsWithALinkAnEmailOrANumberDropTheAction() {
        for title in ["Voir https://exemple.fr", "Écrire à a@b.fr", "Appeler le 06 12 34 56 78", "a\u{202E}b", String(repeating: "x", count: 81), "   "] {
            XCTAssertEqual(converter().convert([task(title)]).dropped, 1, title)
        }
        XCTAssertEqual(converter().convert([task("Appeler   le\nplombier")]).cards.first?.title, "Appeler le plombier")
    }

    // MARK: Event plans

    func testAnEventPlanIsTheEventThenDatedMilestonesWithSteps() throws {
        let action = plan(start: "18:30", milestones: [
            milestone("Réserver le camion", "2024-04-05", minutes: 30),
            milestone("Faire les cartons", "2024-03-30", minutes: 120, steps: [("Acheter des cartons", 30), ("Emballer la cuisine", 60)]),
            milestone("Changer d'adresse", "2024-04-08", minutes: 45)
        ])
        let result = converter().convert([action])
        XCTAssertEqual(result.dropped, 0)
        XCTAssertEqual(
            result.cards.map(\.title), ["Déménagement", "Faire les cartons", "Réserver le camion", "Changer d'adresse"],
            "the event first, then the milestones in date order")
        let event = result.cards[0]
        XCTAssertEqual(event.exactDay, OnlineClock.day("2024-04-10"))
        XCTAssertEqual(event.startMinute, 18 * 60 + 30, "an event with a time is a block of the calendar")
        XCTAssertEqual(event.minutes, ActionConverter.eventMinutes)
        let boxes = result.cards[1]
        XCTAssertEqual(boxes.exactDay, OnlineClock.day("2024-03-30"))
        XCTAssertEqual(boxes.steps, ["Acheter des cartons", "Emballer la cuisine"])
        XCTAssertEqual(boxes.minutes, 120)
        XCTAssertTrue(result.cards.allSatisfy { $0.kind == .createTask && $0.isComplete })
    }

    func testAnEventPlanWithABadMilestoneIsDroppedAsAWhole() {
        let far = plan(milestones: [milestone("Trop loin", "2024-04-25")])
        XCTAssertEqual(converter().convert([far]).dropped, 1, "more than 14 days after the event")
        let after = plan(milestones: [milestone("Remerciements", "2024-04-24")])
        XCTAssertEqual(converter().convert([after]).cards.count, 2, "14 days after is allowed")
        let past = plan(milestones: [milestone("Hier", "2024-03-14")])
        XCTAssertEqual(converter().convert([past]).dropped, 1)
        let tooLong = plan(milestones: [milestone("Cartons", "2024-04-01", minutes: 30, steps: [("a", 20), ("b", 20)])])
        XCTAssertEqual(converter().convert([tooLong]).dropped, 1, "steps longer than their milestone")
        let link = plan(milestones: [milestone("Voir www.exemple.fr", "2024-04-01")])
        XCTAssertEqual(converter().convert([link]).dropped, 1)
        let pastEvent = plan(date: "2024-03-01", milestones: [milestone("x", "2024-03-20")])
        XCTAssertEqual(converter().convert([pastEvent]).dropped, 1)
    }

    func testAnEventTimeAlreadyGoneIsNotUsed() {
        let action = plan(date: "2024-03-15", start: "09:00", milestones: [milestone("Préparer", "2024-03-15", minutes: 30)])
        XCTAssertNil(converter().convert([action]).cards.first?.startMinute)
    }

    func testADayCannotHoldMoreThanTenHours() {
        let heavy = plan(milestones: [milestone("A", "2024-04-01", minutes: 300), milestone("B", "2024-04-01", minutes: 300)])
        // 60 (event, another day) + 300 + 300 = 600 on 04-01: exactly the limit.
        XCTAssertEqual(converter().convert([heavy]).cards.count, 3)
        let tooHeavy = plan(milestones: [milestone("A", "2024-04-01", minutes: 300), milestone("B", "2024-04-01", minutes: 301)])
        XCTAssertEqual(converter().convert([tooHeavy]).dropped, 1)
        // What is already planned that day counts too.
        let busy = source("Gros chantier", day: "2024-03-16", minutes: 500)
        XCTAssertEqual(converter(["t1": busy]).convert([task(minutes: 120)]).dropped, 1)
        XCTAssertEqual(converter(["t1": busy]).convert([task(minutes: 100)]).cards.count, 1)
    }

    func testNoMoreThanFortyNewTasksInAnAnswer() {
        func bigPlan(_ month: String, _ title: String) -> OnlineAction {
            plan(title, date: "2024-\(month)-28", milestones: (1...12).map {
                milestone("Étape \($0)", "2024-\(month)-\(String(format: "%02d", $0))", minutes: 30)
            })
        }
        let result = converter().convert([bigPlan("04", "Un"), bigPlan("05", "Deux"), bigPlan("06", "Trois"), bigPlan("07", "Quatre")])
        XCTAssertEqual(result.cards.count, 39, "three plans of 13 cards")
        XCTAssertEqual(result.dropped, 1, "the fourth would pass 40")
    }

    // MARK: Existing tasks

    func testStepsAreAddedToATaskThatExistsAndKeepItsOwnTitle() {
        let parent = source("Préparer le dossier")
        let action = OnlineAction.createSubtasks(
            id: nil, parentRef: "t1", subtasks: [OnlineSubtask(title: "Rassembler les pièces", durationMinutes: 20), OnlineSubtask(title: "Photocopier", durationMinutes: 10)])
        let card = converter(["t1": parent]).convert([action]).cards.first
        XCTAssertEqual(card?.kind, .addSteps)
        XCTAssertEqual(card?.title, "Préparer le dossier")
        XCTAssertEqual(card?.taskID, parent.id)
        XCTAssertEqual(card?.steps, ["Rassembler les pièces", "Photocopier"])
        XCTAssertEqual(card?.isComplete, true)
    }

    func testStepsOfATaskCreatedInTheSameAnswerGoInsideItsCard() {
        let garage = OnlineAction.createTask(
            id: "g1", title: "Ranger le garage", date: nil, startTime: nil, durationMinutes: 90)
        let steps = OnlineAction.createSubtasks(id: nil, parentRef: "g1", subtasks: [
            OnlineSubtask(title: "Vider le sol", durationMinutes: 30),
            OnlineSubtask(title: "Trier les étagères", durationMinutes: 30)
        ])
        let result = converter().convert([task(), garage, steps])
        XCTAssertEqual(result.dropped, 0)
        XCTAssertEqual(result.cards.map(\.title), ["Appeler le plombier", "Ranger le garage"])
        XCTAssertEqual(result.cards.map(\.steps), [[], ["Vider le sol", "Trier les étagères"]])
    }

    func testStepsOfANewTaskThatWasLeftOutAreLeftOutToo() {
        let past = OnlineAction.createTask(
            id: "g1", title: "Ranger", date: "2020-01-01", startTime: nil, durationMinutes: 90)
        let steps = OnlineAction.createSubtasks(
            id: nil, parentRef: "g1", subtasks: [OnlineSubtask(title: "Vider", durationMinutes: 30)])
        let result = converter().convert([past, steps])
        XCTAssertEqual(result.dropped, 2)
        XCTAssertTrue(result.cards.isEmpty)
    }

    func testAnUnknownOrFinishedReferenceDropsTheAction() {
        let steps = [OnlineSubtask(title: "Étape", durationMinutes: 10)]
        let unknown = OnlineAction.createSubtasks(id: nil, parentRef: "t9", subtasks: steps)
        XCTAssertEqual(converter(["t1": source()]).convert([unknown]).dropped, 1)
        let finished = OnlineAction.createSubtasks(id: nil, parentRef: "t1", subtasks: steps)
        XCTAssertEqual(converter(["t1": source(done: true)]).convert([finished]).dropped, 1)
        let move = OnlineAction.reschedule(id: nil, ref: "zz", newDate: "2024-03-20", newStartTime: nil, reason: "Fatigue")
        XCTAssertEqual(converter(["t1": source()]).convert([move]).dropped, 1)
    }

    func testRescheduleAndScheduleMoveTheTaskUnderItsOwnTitle() {
        let item = source("Courses de la semaine", day: "2024-03-16")
        let reschedule = OnlineAction.reschedule(
            id: nil, ref: "t1", newDate: "2024-03-19", newStartTime: "09:30", reason: "Journée trop chargée")
        let moved = converter(["t1": item]).convert([reschedule]).cards.first
        XCTAssertEqual(moved?.kind, .planTask)
        XCTAssertEqual(moved?.title, "Courses de la semaine")
        XCTAssertEqual(moved?.taskID, item.id)
        XCTAssertEqual(moved?.exactDay, OnlineClock.day("2024-03-19"))
        XCTAssertEqual(moved?.startMinute, 9 * 60 + 30)
        XCTAssertEqual(moved?.note, "Journée trop chargée")
        XCTAssertEqual(moved?.isComplete, true)

        let schedule = OnlineAction.schedule(id: nil, ref: "t1", date: "2024-03-20", startTime: nil, durationMinutes: 45)
        let planned = converter(["t1": item]).convert([schedule]).cards.first
        XCTAssertEqual(planned?.minutes, 45)
        XCTAssertNil(planned?.startMinute)
        XCTAssertNil(planned?.note)

        let badReason = OnlineAction.reschedule(id: nil, ref: "t1", newDate: "2024-03-19", newStartTime: nil, reason: "Voir https://x.fr")
        XCTAssertEqual(converter(["t1": item]).convert([badReason]).dropped, 1)
        let past = OnlineAction.schedule(id: nil, ref: "t1", date: "2024-03-10", startTime: nil, durationMinutes: nil)
        XCTAssertEqual(converter(["t1": item]).convert([past]).dropped, 1)
    }

    // MARK: Shopping and notes

    func testShoppingGivesOneCardPerArticleAndSkipsBadOnes() {
        let action = OnlineAction.addShopping(id: nil, names: ["Lait", "  Pain  complet ", "https://x.fr", ""])
        let result = converter().convert([action])
        XCTAssertEqual(result.cards.map(\.title), ["Lait", "Pain complet"])
        XCTAssertTrue(result.cards.allSatisfy { $0.kind == .addShoppingItem })
        XCTAssertEqual(converter().convert([.addShopping(id: nil, names: ["a@b.fr"])]).dropped, 1)
    }

    func testAQuantityWrittenInTheNameBecomesTheQuantityOfTheArticle() {
        let names = ["2 kg de tomates", "500 g de tomates cerises", "Lait"]
        let cards = converter().convert([.addShopping(id: nil, names: names)]).cards
        XCTAssertEqual(cards.map(\.title), ["Tomates", "Tomates cerises", "Lait"])
        XCTAssertEqual(cards.map(\.quantity), ["2 kg", "500 g", nil])
    }

    func testANoteIsKeptAsATextCardUnlessItHoldsALink() {
        let card = converter().convert([.addNote(id: nil, text: "Penser au cadeau de Marie")]).cards.first
        XCTAssertEqual(card?.kind, .createNote)
        XCTAssertEqual(card?.title, "Penser au cadeau de Marie")
        XCTAssertEqual(converter().convert([.addNote(id: nil, text: "Voir www.exemple.fr")]).dropped, 1)
    }

    func testTheRemainingActionsStillWorkWhenOneIsDropped() {
        let result = converter().convert([task(date: "2020-01-01"), task("Réserver le dentiste"), .addNote(id: nil, text: "Idée")])
        XCTAssertEqual(result.dropped, 1)
        XCTAssertEqual(result.cards.map(\.kind), [.createTask, .createNote])
    }

    // MARK: From cards to data, through the real engine (approval, undo)

    private func approvableChat() throws -> Conversation { try Conversation() }

    func testApprovingAnEventPlanCreatesDatedTasksWithStepsAndUndoRemovesThem() throws {
        let chat = try approvableChat()
        let action = plan(start: "18:30", milestones: [
            milestone("Faire les cartons", "2024-03-30", minutes: 120, steps: [("Acheter des cartons", 30), ("Emballer la cuisine", 60)]),
            milestone("Réserver le camion", "2024-04-05", minutes: 30)
        ])
        let cards = converter().convert([action]).cards
        let proposal = chat.engine.makeProposal(introKey: "assistant.proposal.online", cards: cards)

        XCTAssertTrue(try chat.tasks.allTasks().isEmpty, "nothing is written before the approval")
        XCTAssertEqual(proposal.approveCount, 3)

        let result = chat.engine.approve(proposal)
        XCTAssertEqual(result, ApprovalResult(applied: 3, alreadyThere: 0, failed: 0))
        let tasks = try chat.tasks.allTasks()
        XCTAssertEqual(tasks.count, 3)
        let boxes = try XCTUnwrap(tasks.first { $0.title == "Faire les cartons" })
        XCTAssertEqual(boxes.plannedDate, OnlineClock.day("2024-03-30"))
        XCTAssertEqual(boxes.estimatedMinutes, 120)
        XCTAssertEqual(boxes.orderedSteps.map(\.title), ["Acheter des cartons", "Emballer la cuisine"])
        XCTAssertNil(boxes.startMinuteOfDay)
        let event = try XCTUnwrap(tasks.first { $0.title == "Déménagement" })
        XCTAssertEqual(event.plannedDate, OnlineClock.day("2024-04-10"))
        XCTAssertEqual(event.startMinuteOfDay, 18 * 60 + 30, "the event is placed in the calendar")

        XCTAssertTrue(chat.engine.undoLast())
        XCTAssertTrue(try chat.tasks.allTasks().isEmpty)
        XCTAssertEqual(proposal.state, .undone)
    }

    func testALeftOutCardIsNotApplied() throws {
        let chat = try approvableChat()
        let cards = converter().convert([task("Une"), task("Deux")]).cards
        let proposal = chat.engine.makeProposal(introKey: "assistant.proposal.online", cards: cards)
        proposal.setIncluded(cards[1].id, false)
        chat.engine.approve(proposal)
        XCTAssertEqual(try chat.titles(), ["Une"])
    }

    func testCancellingLeavesNoTrace() throws {
        let chat = try approvableChat()
        let proposal = chat.engine.makeProposal(
            introKey: "assistant.proposal.online", cards: converter().convert([task()]).cards)
        chat.engine.cancel(proposal)
        XCTAssertEqual(proposal.state, .cancelled)
        XCTAssertTrue(try chat.tasks.allTasks().isEmpty)
        XCTAssertEqual(chat.engine.approve(proposal).applied, 0, "a cancelled proposal cannot be approved afterwards")
    }

    func testStepsAreAddedAndUndone() throws {
        let chat = try approvableChat()
        let existing = try chat.tasks.create(
            title: "Préparer le dossier", plannedDate: nil, steps: [StepDraft(title: "Déjà là")])
        let parent = OnlineItemSource(
            id: existing.id, title: existing.title, plannedDate: nil, startMinute: nil, minutes: 15, isDone: false)
        let action = OnlineAction.createSubtasks(
            id: nil, parentRef: "t1", subtasks: [OnlineSubtask(title: "Rassembler", durationMinutes: 20), OnlineSubtask(title: "Photocopier", durationMinutes: 10)])
        let cards = converter(["t1": parent]).convert([action]).cards
        let proposal = chat.engine.makeProposal(introKey: "assistant.proposal.online", cards: cards)
        chat.engine.approve(proposal)
        XCTAssertEqual(existing.orderedSteps.map(\.title), ["Déjà là", "Rassembler", "Photocopier"])
        XCTAssertTrue(chat.engine.undoLast())
        XCTAssertEqual(existing.orderedSteps.map(\.title), ["Déjà là"], "only the added steps go away")
    }

    func testAMoveChangesTheDayAndTheTimeAndUndoPutsThemBack() throws {
        let chat = try approvableChat()
        let block = try chat.tasks.createBlock(
            title: "Réunion", plannedDate: OnlineClock.day("2024-03-16"), startMinute: 9 * 60, minutes: 60,
            iconRaw: nil, colorRaw: nil)
        let item = OnlineItemSource(
            id: block.id, title: block.title, plannedDate: block.plannedDate, startMinute: 9 * 60, minutes: 60, isDone: false)
        let action = OnlineAction.reschedule(
            id: nil, ref: "e1", newDate: "2024-03-19", newStartTime: "14:00", reason: "Plus calme l'après-midi")
        let cards = converter(["e1": item]).convert([action]).cards
        let proposal = chat.engine.makeProposal(introKey: "assistant.proposal.online", cards: cards)
        XCTAssertEqual(block.plannedDate, OnlineClock.day("2024-03-16"), "not moved before the approval")

        chat.engine.approve(proposal)
        XCTAssertEqual(block.plannedDate, OnlineClock.day("2024-03-19"))
        XCTAssertEqual(block.startMinuteOfDay, 14 * 60)
        XCTAssertEqual(block.estimatedMinutes, 60)

        XCTAssertTrue(chat.engine.undoLast())
        XCTAssertEqual(block.plannedDate, OnlineClock.day("2024-03-16"))
        XCTAssertEqual(block.startMinuteOfDay, 9 * 60)
    }

    func testAMoveToADayOnlyKeepsTheTimeOfABlock() throws {
        let chat = try approvableChat()
        let block = try chat.tasks.createBlock(
            title: "Réunion", plannedDate: OnlineClock.day("2024-03-16"), startMinute: 9 * 60, minutes: 60,
            iconRaw: nil, colorRaw: nil)
        let item = OnlineItemSource(
            id: block.id, title: block.title, plannedDate: block.plannedDate, startMinute: 9 * 60, minutes: 60, isDone: false)
        let action = OnlineAction.reschedule(id: nil, ref: "e1", newDate: "2024-03-19", newStartTime: nil, reason: "Imprévu")
        let proposal = chat.engine.makeProposal(
            introKey: "assistant.proposal.online", cards: converter(["e1": item]).convert([action]).cards)
        chat.engine.approve(proposal)
        XCTAssertEqual(block.plannedDate, OnlineClock.day("2024-03-19"))
        XCTAssertEqual(block.startMinuteOfDay, 9 * 60)
    }

    func testAnEditedDayReplacesTheExactDayOfACard() throws {
        let chat = try approvableChat()
        let cards = converter().convert([task(date: "2024-03-30")]).cards
        let proposal = chat.engine.makeProposal(introKey: "assistant.proposal.online", cards: cards)
        // "Put it on tomorrow" works on an online card like on any other.
        XCTAssertEqual(FollowUpApplier.apply(.day(.tomorrow), to: [cards[0].id], in: proposal), 1)
        XCTAssertNil(proposal.cards[0].exactDay)
        XCTAssertEqual(proposal.cards[0].day, .tomorrow)
        chat.engine.approve(proposal)
        XCTAssertEqual(try chat.tasks.allTasks().first?.plannedDate, OnlineClock.day("2024-03-16"))
    }
}
