import Foundation
import CaptureCore
import IntentCore
import ShoppingCore
import TaskCore

/// The cards made from an answer, and how many actions were left out.
public struct ActionConversion: Equatable, Sendable {
    public var cards: [ActionCard]
    /// Actions that did not pass the checks of the phone (they are not shown).
    public var dropped: Int

    public init(cards: [ActionCard] = [], dropped: Int = 0) {
        self.cards = cards
        self.dropped = dropped
    }
}

/// Turns the actions proposed by the server into the cards the person approves, after checking each one again on the
/// phone (the answer is never trusted): dates in the window and not in the past, durations in range, references that
/// exist in what was sent, lengths, no link / e-mail / number in any text, no more than 40 new tasks, no more than 600
/// minutes in a day. An action that fails a check is dropped as a whole; nothing is repaired or guessed.
///
/// Titles of existing tasks always come from the phone, never from the server: a card that moves a task shows the
/// task's own title. Nothing is written here: the result is inert cards.
public struct ActionConverter {
    /// The duration given to the event itself in a plan (the contract has none): a normal block, easy to change.
    public static let eventMinutes = 60
    /// Cards of one answer.
    public static let maxCards = OnlineLimits.maxNewTasksTotal + OnlineLimits.maxShoppingItems

    private let calendar: Calendar
    private let today: CivilDate
    private let minuteNow: Int
    private let refs: [String: OnlineItemSource]
    private let french: Bool
    private let makeID: () -> UUID

    public init(
        now: Date, calendar: Calendar, refs: [String: OnlineItemSource], french: Bool = true,
        makeID: @escaping () -> UUID = UUID.init
    ) {
        self.calendar = calendar
        self.today = CivilDate(date: now, calendar: calendar)
        self.minuteNow = TurnRequestBuilder.minuteOfDay(now, calendar)
        self.refs = refs
        self.french = french
        self.makeID = makeID
    }

    public func convert(_ actions: [OnlineAction]) -> ActionConversion {
        var result = ActionConversion()
        var newTasks = 0
        // Minutes already planned per day (what was sent) plus what this answer adds.
        var load: [CivilDate: Int] = [:]
        for item in refs.values where !item.isDone {
            if let date = item.plannedDate { load[CivilDate(date: date, calendar: calendar), default: 0] += item.minutes }
        }

        // Where the new tasks are in `result.cards`, by the id the answer gave them.
        var createdAt: [String: Int] = [:]
        for action in actions {
            // Steps of a task created earlier in this answer go inside its card.
            if case let .createSubtasks(_, parentRef, subtasks) = action, refs[parentRef] == nil {
                if let index = createdAt[parentRef], let titles = stepTitles(subtasks) {
                    var card = result.cards[index]
                    card.steps += titles
                    if card.isComplete {
                        result.cards[index] = card
                        continue
                    }
                }
                result.dropped += 1
                continue
            }
            guard let cards = cards(for: action) else {
                result.dropped += 1
                continue
            }
            let created = cards.filter { $0.kind == .createTask }
            var addition: [CivilDate: Int] = [:]
            for card in created {
                if let day = card.exactDay { addition[CivilDate(date: day, calendar: calendar), default: 0] += card.minutes ?? 0 }
            }
            let overloaded = addition.contains { day, minutes in (load[day] ?? 0) + minutes > OnlineLimits.maxMinutesPerDay }
            guard newTasks + created.count <= OnlineLimits.maxNewTasksTotal,
                  result.cards.count + cards.count <= Self.maxCards, !overloaded else {
                result.dropped += 1
                continue
            }
            newTasks += created.count
            for (day, minutes) in addition { load[day, default: 0] += minutes }
            if case let .createTask(id?, _, _, _, _) = action { createdAt[id] = result.cards.count }
            result.cards.append(contentsOf: cards)
        }
        return result
    }

    // MARK: One action

    private func cards(for action: OnlineAction) -> [ActionCard]? {
        switch action {
        case let .createTask(_, title, date, startTime, minutes):
            return createTask(title: title, date: date, startTime: startTime, minutes: minutes)
        case let .createSubtasks(_, parentRef, subtasks):
            return addSteps(parentRef: parentRef, subtasks: subtasks)
        case let .createEventPlan(_, title, _, eventDate, eventStartTime, milestones):
            return eventPlan(title: title, date: eventDate, startTime: eventStartTime, milestones: milestones)
        case let .schedule(_, ref, date, startTime, minutes):
            return move(ref: ref, date: date, startTime: startTime, minutes: minutes, note: nil)
        case let .reschedule(_, ref, newDate, newStartTime, reason):
            guard let note = text(reason, limit: OnlineLimits.maxReason) else { return nil }
            return move(ref: ref, date: newDate, startTime: newStartTime, minutes: nil, note: note)
        case let .addShopping(_, names):
            return shopping(names)
        case let .addNote(_, text):
            return note(text)
        }
    }

    private func createTask(title: String, date: String?, startTime: String?, minutes: Int) -> [ActionCard]? {
        guard let title = text(title, limit: OnlineLimits.maxTitle), isDuration(minutes) else { return nil }
        var day: (civil: CivilDate, start: Date)?
        if let date {
            guard let valid = validDay(date) else { return nil }
            day = valid
        }
        var start: Int?
        if let startTime {
            guard let parsed = ClockText.minutes(from: startTime) else { return nil }
            // A time already gone today is simply not used: the task stays on the day, without a time.
            if let day { start = isPast(parsed, on: day.civil) ? nil : parsed } else { start = nil }
        }
        let card = ActionCard(
            id: makeID(), kind: .createTask, title: title, minutes: minutes, exactDay: day?.start, startMinute: start)
        return card.isComplete ? [card] : nil
    }

    private func addSteps(parentRef: String, subtasks: [OnlineSubtask]) -> [ActionCard]? {
        guard let parent = refs[parentRef], !parent.isDone, let titles = stepTitles(subtasks) else { return nil }
        // The title shown is the task's own.
        let card = ActionCard(id: makeID(), kind: .addSteps, title: parent.title, taskID: parent.id, steps: titles)
        return card.isComplete ? [card] : nil
    }

    private func stepTitles(_ subtasks: [OnlineSubtask]) -> [String]? {
        guard (1...OnlineLimits.maxSubtasks).contains(subtasks.count) else { return nil }
        var titles: [String] = []
        for subtask in subtasks {
            guard isDuration(subtask.durationMinutes) else { return nil }
            if let title = text(subtask.title, limit: OnlineLimits.maxTitle) { titles.append(title) }
        }
        return titles.isEmpty ? nil : titles
    }

    /// The event itself (a block when it has a time), then each milestone on its own day with its steps.
    private func eventPlan(title: String, date: String, startTime: String?, milestones: [OnlineMilestone]) -> [ActionCard]? {
        guard let title = text(title, limit: OnlineLimits.maxTitle), let event = validDay(date),
              (1...OnlineLimits.maxMilestones).contains(milestones.count) else { return nil }
        var eventStart: Int?
        if let startTime {
            guard let parsed = ClockText.minutes(from: startTime) else { return nil }
            eventStart = isPast(parsed, on: event.civil) ? nil : parsed
        }
        var cards = [
            ActionCard(
                id: makeID(), kind: .createTask, title: title, minutes: Self.eventMinutes, exactDay: event.start,
                startMinute: eventStart)
        ]
        // Milestones in date order (stable for equal days).
        var dated: [(offset: Int, civil: CivilDate, start: Date, milestone: OnlineMilestone)] = []
        for (offset, milestone) in milestones.enumerated() {
            guard let day = validDay(milestone.date),
                  day.civil.days(since: event.civil) <= OnlineLimits.maxAfterEventDays else { return nil }
            dated.append((offset, day.civil, day.start, milestone))
        }
        dated.sort { ($0.civil, $0.offset) < ($1.civil, $1.offset) }
        for entry in dated {
            let milestone = entry.milestone
            guard let milestoneTitle = text(milestone.title, limit: OnlineLimits.maxTitle),
                  isDuration(milestone.durationMinutes) else { return nil }
            var steps: [String] = []
            for subtask in milestone.subtasks {
                guard isDuration(subtask.durationMinutes), let stepTitle = text(subtask.title, limit: OnlineLimits.maxTitle) else {
                    return nil
                }
                steps.append(stepTitle)
            }
            // The steps of one milestone together never take longer than the milestone.
            if milestone.subtasks.reduce(0, { $0 + $1.durationMinutes }) > milestone.durationMinutes { return nil }
            cards.append(ActionCard(
                id: makeID(), kind: .createTask, title: milestoneTitle, minutes: milestone.durationMinutes,
                exactDay: entry.start, steps: steps))
        }
        return cards.allSatisfy(\.isComplete) ? cards : nil
    }

    /// `schedule` and `reschedule`: a day (and a time) for a task that exists.
    private func move(ref: String, date: String, startTime: String?, minutes: Int?, note: String?) -> [ActionCard]? {
        guard let item = refs[ref], !item.isDone, let day = validDay(date) else { return nil }
        if let minutes, !isDuration(minutes) { return nil }
        var start: Int?
        if let startTime {
            guard let parsed = ClockText.minutes(from: startTime) else { return nil }
            start = isPast(parsed, on: day.civil) ? nil : parsed
        }
        let card = ActionCard(
            id: makeID(), kind: .planTask, title: item.title, minutes: minutes, taskID: item.id,
            exactDay: day.start, startMinute: start, note: note)
        return card.isComplete ? [card] : nil
    }

    private func shopping(_ names: [String]) -> [ActionCard]? {
        guard (1...OnlineLimits.maxShoppingItems).contains(names.count) else { return nil }
        let cards = names.compactMap { name -> ActionCard? in
            guard let clean = text(name, limit: OnlineLimits.maxShoppingName) else { return nil }
            var card = ActionCard(id: makeID(), kind: .addShoppingItem, title: clean)
            // "2 kg de tomates" is the product "Tomates" and the quantity "2 kg".
            if let phrase = ProductReader.read(clean), let amount = phrase.amount {
                card.title = [phrase.name, phrase.kind].compactMap { $0 }.joined(separator: " ")
                card.quantity = amount.text(french: french)
            }
            return card.isComplete ? card : nil
        }
        return cards.isEmpty ? nil : cards
    }

    private func note(_ value: String) -> [ActionCard]? {
        let clean = SensitiveDataFilter.tidy(value)
        guard clean.count <= OnlineLimits.maxNote, SensitiveDataFilter.isSafeToShow(clean) else { return nil }
        let card = ActionCard(id: makeID(), kind: .createNote, title: clean)
        return card.isComplete ? [card] : nil
    }

    // MARK: Checks

    /// A day from today to two years ahead, as an instant (start of the day) in the calendar.
    private func validDay(_ iso: String) -> (civil: CivilDate, start: Date)? {
        guard let civil = CivilDate(iso: iso) else { return nil }
        let offset = civil.days(since: today)
        guard (0...OnlineLimits.windowDays).contains(offset), let start = civil.startOfDay(calendar: calendar) else {
            return nil
        }
        return (civil, start)
    }

    private func isPast(_ minute: Int, on day: CivilDate) -> Bool {
        day == today && minute < minuteNow
    }

    private func isDuration(_ minutes: Int) -> Bool {
        (OnlineLimits.minMinutes...OnlineLimits.maxMinutes).contains(minutes) && TaskValidation.isValidDuration(minutes)
    }

    /// One line, not empty, within the limit, safe to show (no link, e-mail, number or control character).
    private func text(_ value: String, limit: Int) -> String? {
        let clean = TaskValidation.collapsingWhitespace(value)
        guard !clean.isEmpty, clean.count <= limit, SensitiveDataFilter.isSafeToShow(clean) else { return nil }
        return clean
    }
}
