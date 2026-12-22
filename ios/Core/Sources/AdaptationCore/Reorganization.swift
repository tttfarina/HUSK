import Foundation
import IntentCore
import PlannerCore
import TaskCore

/// A proposed reorganisation of a day, as an inert value: it lists what could move and why. Nothing is written
/// anywhere until the person approves the matching `Proposal` (IntentCore), which writes through `TaskStore`.
public struct ReorganizationPlan: Equatable, Sendable {
    /// A task as the preview lists it.
    public struct Item: Equatable, Identifiable, Sendable {
        public let id: UUID
        public let title: String
        public let minutes: Int
        /// Start time (minutes since midnight) when the task has a fixed hour.
        public let startMinute: Int?
    }

    /// One task to move to another day.
    public struct Move: Equatable, Identifiable, Sendable {
        /// The task.
        public let id: UUID
        public let title: String
        public let minutes: Int
        public let startMinute: Int?
        /// Id of the short reason in the bank.
        public let reasonID: String
        public let target: DayReference
    }

    public struct Preview: Equatable, Sendable {
        /// Still on the day.
        public let stays: [Item]
        /// Going to another day.
        public let moved: [Item]
    }

    public let request: QuickActionRequest
    /// The day reorganised (start of the day).
    public let day: Date
    /// The tasks of the day that were looked at, in display order: the "before" list.
    public let before: [Item]
    public let moves: [Move]

    /// Id of the sentence of the bank that introduces the cards.
    public var introMessageID: String {
        switch request {
        case .tired: return AdaptationMessage.proposalTired
        case .shortOnTime: return AdaptationMessage.proposalShortOnTime
        case .unexpected: return AdaptationMessage.proposalUnexpected
        case .lighten: return AdaptationMessage.proposalLighten
        }
    }

    /// The "after" lists. `excluding`: moves the person left out (those tasks stay).
    public func preview(excluding: Set<UUID> = []) -> Preview {
        let movedIDs = Set(moves.map(\.id)).subtracting(excluding)
        let moved = moves.filter { movedIDs.contains($0.id) }
            .map { Item(id: $0.id, title: $0.title, minutes: $0.minutes, startMinute: $0.startMinute) }
        return Preview(stays: before.filter { !movedIDs.contains($0.id) }, moved: moved)
    }
}

public enum ReorganizationResult: Equatable, Sendable {
    case plan(ReorganizationPlan)
    /// Nothing to propose; the id of the fixed sentence of the bank that says so.
    case nothing(messageID: String)
}

/// What the generator reads besides the tasks. The clock and the calendar are injected.
public struct ReorganizationContext: Sendable {
    public var now: Date
    public var calendar: Calendar
    /// The day to reorganise (today for the quick actions; the shown day for the gauge).
    public var day: Date
    /// The hours of the profile.
    public var range: TimelineRange
    public var rules: DemandingRules

    public init(now: Date, calendar: Calendar, day: Date, range: TimelineRange, rules: DemandingRules) {
        self.now = now
        self.calendar = calendar
        self.day = day
        self.range = range
        self.rules = rules
    }
}

/// Builds reorganisation proposals. Deterministic: the same tasks, request and clock give the same plan.
///
/// Rules (docs/specs/adaptation-quotidienne.md):
/// - a commitment (fixed hour, deadline today, box Urgent+Important) is kept; only flexible tasks move;
/// - "Something came up" may also move a task with a fixed hour that falls in its window, unless it has a deadline
///   today or is Urgent+Important;
/// - a moved task goes to the next day with room (never above 80 % of its available time), over at most 3 days.
public enum ReorganizationPlanner {
    public static func plan(
        for request: QuickActionRequest, tasks: [TaskSnapshot], context: ReorganizationContext
    ) -> ReorganizationResult {
        let calendar = context.calendar
        let day = calendar.startOfDay(for: context.day)
        let isToday = calendar.isDate(day, inSameDayAs: context.now)
        let nowMinute = PlannerLogic.minuteOfDay(context.now, calendar: calendar)
        let range = context.range
        let rules = context.rules

        let counted = DayLoadGauge.countedTasks(tasks, on: day, now: context.now, calendar: calendar)
            .sorted(by: TaskSnapshot.dayOrderPrecedes)
        guard !counted.isEmpty else { return .nothing(messageID: AdaptationMessage.infoEmptyDay) }

        func isFlexible(_ task: TaskSnapshot) -> Bool {
            TaskClassifier.nature(of: task, on: day, calendar: calendar) == .flexible
        }
        let flexible = counted.filter(isFlexible)
        let commitmentMinutes = counted.filter { !isFlexible($0) }.reduce(0) { $0 + $1.minutes }
        let available = DayLoadGauge.availableMinutes(on: day, now: context.now, calendar: calendar, range: range)

        var selected: [(task: TaskSnapshot, reasonID: String)] = []
        switch request {
        case .tired:
            selected = flexible.filter { TaskClassifier.isDemanding($0, rules: rules) }
                .map { (task: $0, reasonID: AdaptationMessage.reasonTired) }

        case .lighten:
            let demanding = flexible.filter { TaskClassifier.isDemanding($0, rules: rules) }
            let pool = demanding.isEmpty ? flexible : demanding
            if let least = pool.sorted(by: TaskSnapshot.priorityPrecedes).last {
                selected = [(task: least, reasonID: AdaptationMessage.reasonLighten)]
            }

        case .shortOnTime(let availableMinutes):
            let capacity = availableMinutes.map { min($0, available) } ?? available
            selected = fit(
                flexible, capacity: capacity - commitmentMinutes, reasonID: AdaptationMessage.reasonShortOnTime)

        case .unexpected(let minutes, let start):
            let base = isToday ? max(nowMinute, range.startMinute) : range.startMinute
            let windowStart = start == .now
                ? base : PlannerLogic.roundedUpToQuarter(base + AdaptationLimits.laterOffsetMinutes)
            let windowEnd = windowStart + minutes
            // A task with a fixed hour inside the window is impacted, unless it has a deadline today.
            let overlapping = counted.filter { task in
                guard let begin = task.startMinute, let end = task.endMinute else { return false }
                return begin < windowEnd && windowStart < end
                    && !TaskClassifier.isDeadlineCommitment(task, on: day, calendar: calendar)
            }
            let overlappingIDs = Set(overlapping.map(\.id))
            let survivors = flexible.filter { !overlappingIDs.contains($0.id) }
            let keptCommitmentMinutes = counted.filter { !isFlexible($0) && !overlappingIDs.contains($0.id) }
                .reduce(0) { $0 + $1.minutes }
            let overlapMoves = overlapping.map { (task: $0, reasonID: AdaptationMessage.reasonUnexpectedOverlap) }
            selected = overlapMoves
                + fit(
                    survivors, capacity: max(0, available - minutes) - keptCommitmentMinutes,
                    reasonID: AdaptationMessage.reasonUnexpectedNoRoom)
        }

        guard !selected.isEmpty else {
            return .nothing(messageID: flexible.isEmpty
                ? AdaptationMessage.infoOnlyCommitments : AdaptationMessage.infoNothingToMove)
        }

        // Display order of the day, then a day for each task.
        let order = Dictionary(counted.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        selected.sort { (order[$0.task.id] ?? 0) < (order[$1.task.id] ?? 0) }
        guard let moves = assignDays(selected, from: day, tasks: tasks, context: context) else {
            return .nothing(messageID: AdaptationMessage.infoNothingToMove)
        }
        return .plan(ReorganizationPlan(
            request: request, day: day, before: counted.map(item), moves: moves))
    }

    private static func item(_ task: TaskSnapshot) -> ReorganizationPlan.Item {
        ReorganizationPlan.Item(id: task.id, title: task.title, minutes: task.minutes, startMinute: task.startMinute)
    }

    /// What does not fit in `capacity` minutes, most important first: the important ones are kept, a shorter one may
    /// still fit after a longer one was left out.
    private static func fit(
        _ candidates: [TaskSnapshot], capacity: Int, reasonID: String
    ) -> [(task: TaskSnapshot, reasonID: String)] {
        var remaining = max(0, capacity)
        var moved: [(task: TaskSnapshot, reasonID: String)] = []
        for task in candidates.sorted(by: TaskSnapshot.priorityPrecedes) {
            if task.minutes <= remaining {
                remaining -= task.minutes
            } else {
                moved.append((task: task, reasonID: reasonID))
            }
        }
        return moved
    }

    // MARK: Where the tasks go

    /// The day of `offset` days from today as a reference the assistant understands: tomorrow, the day after,
    /// or the next such weekday (up to 7 days). Nil beyond.
    static func reference(forOffset offset: Int, now: Date, calendar: Calendar) -> DayReference? {
        switch offset {
        case 1: return .tomorrow
        case 2: return .dayAfterTomorrow
        case 3...7:
            let today = calendar.startOfDay(for: now)
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return .weekday(calendar.component(.weekday, from: date))
        default: return nil
        }
    }

    /// The first following day with room takes the task (a day stays under 80 % of its available time). When none
    /// has room, the last of the three takes it. Nil when no following day can be named.
    private static func assignDays(
        _ selected: [(task: TaskSnapshot, reasonID: String)], from day: Date, tasks: [TaskSnapshot],
        context: ReorganizationContext
    ) -> [ReorganizationPlan.Move]? {
        let calendar = context.calendar
        let today = calendar.startOfDay(for: context.now)
        let offset = calendar.dateComponents([.day], from: today, to: day).day ?? 0

        var targets: [(reference: DayReference, free: Int)] = []
        for step in 1...AdaptationLimits.spillDays {
            guard let reference = reference(forOffset: offset + step, now: context.now, calendar: calendar) else { break }
            let date = reference.date(from: context.now, calendar: calendar)
            let planned = tasks.filter { task in
                guard task.isOpen, let when = task.plannedDate else { return false }
                return calendar.isDate(when, inSameDayAs: date)
            }.reduce(0) { $0 + $1.minutes }
            targets.append((reference: reference, free: DayLoadGauge.remainingBudget(
                availableMinutes: context.range.durationMinutes, plannedMinutes: planned)))
        }
        guard !targets.isEmpty else { return nil }

        var moves: [ReorganizationPlan.Move] = []
        for entry in selected {
            var chosen = targets.count - 1
            if let index = targets.firstIndex(where: { $0.free >= entry.task.minutes }) {
                chosen = index
                targets[index].free -= entry.task.minutes
            }
            moves.append(ReorganizationPlan.Move(
                id: entry.task.id, title: entry.task.title, minutes: entry.task.minutes,
                startMinute: entry.task.startMinute, reasonID: entry.reasonID, target: targets[chosen].reference))
        }
        return moves
    }
}

// MARK: Card for approval

/// The reorganisation as a proposal of the assistant: the cards are `planTask` cards, so approving, leaving a card
/// out, editing its day, cancelling and "undo the last action" are exactly those of every other proposal.
@MainActor
public struct ReorganizationProposal {
    public let proposal: Proposal
    public let plan: ReorganizationPlan
    /// The move behind each card.
    public let moveByCard: [UUID: ReorganizationPlan.Move]

    public init(plan: ReorganizationPlan, makeID: () -> UUID = UUID.init) {
        var cards: [ActionCard] = []
        var byCard: [UUID: ReorganizationPlan.Move] = [:]
        for move in plan.moves {
            let card = ActionCard(
                id: makeID(), kind: .planTask, title: move.title, day: move.target, taskID: move.id)
            cards.append(card)
            byCard[card.id] = move
        }
        self.plan = plan
        self.moveByCard = byCard
        self.proposal = Proposal(id: makeID(), introKey: plan.introMessageID, cards: cards)
    }

    /// Before / after as the person has edited the proposal: a card left out keeps its task on the day.
    public func preview() -> ReorganizationPlan.Preview {
        let leftOut = Set(proposal.cards.filter { !proposal.isIncluded($0.id) }.compactMap { moveByCard[$0.id]?.id })
        return plan.preview(excluding: leftOut)
    }

    /// The short reason of a card, as the id of a sentence of the bank.
    public func reasonID(of card: ActionCard) -> String? { moveByCard[card.id]?.reasonID }
}
