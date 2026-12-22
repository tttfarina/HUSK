import Foundation
import PlannerCore

/// Everything the generation reads. No clock, no calendar, no randomness: `today` is given.
public struct ProgramInput: Sendable {
    public var bank: Bank
    public var familyID: String
    /// The chosen proposals, in the order they should get their time slots.
    public var proposalIDs: [String]
    public var answers: PlanAnswers
    public var today: CalendarDay
    public var templateID: String?
    public var adjustments: PlanAdjustments

    public init(
        bank: Bank, familyID: String, proposalIDs: [String], answers: PlanAnswers, today: CalendarDay,
        templateID: String? = nil, adjustments: PlanAdjustments = .none
    ) {
        self.bank = bank
        self.familyID = familyID
        self.proposalIDs = proposalIDs
        self.answers = answers
        self.today = today
        self.templateID = templateID
        self.adjustments = adjustments
    }
}

/// Builds the dated program from the chosen proposals and the answers. Deterministic and pure.
/// Times are not decided here: occurrences carry a preferred window, `PlanScheduler` places them.
public enum ProgramGenerator {
    /// Default horizon without a target date.
    public static let defaultWeeks = 8
    /// Longest horizon: a target date further away is covered by its first weeks only.
    public static let maxWeeks = 26

    /// The program with every safety rule enforced.
    public static func generate(_ input: ProgramInput) -> Program {
        Guardrails.enforce(generateUnchecked(input)).program
    }

    /// The program as the recipes build it, before the safety rules (tests and "was anything trimmed?").
    public static func generateUnchecked(_ input: ProgramInput) -> Program {
        let resolved = ResolvedAnswers(
            bank: input.bank, familyID: input.familyID, answers: input.answers, today: input.today)
        let context = GenerationContext(input: input, resolved: resolved)
        var builder = Builder(context: context, chosen: Set(input.proposalIDs))

        var restProposal: (Proposal, Int)?
        for (order, id) in input.proposalIDs.enumerated() {
            guard let proposal = input.bank.family(input.familyID)?.proposal(id) else { continue }
            let recipe = ProposalRecipes.recipe(for: proposal)
            if case .rest = recipe {
                restProposal = (proposal, order)   // needs the days of the other sessions first
                continue
            }
            builder.add(recipe, proposal: proposal, order: order)
        }
        if let (proposal, order) = restProposal { builder.addRestDays(proposal: proposal, order: order) }

        return Program(
            occurrences: Program.ordered(builder.occurrences),
            startDay: context.start, endDay: context.horizonEnd,
            weekCount: context.weeks, templateID: input.templateID)
    }
}

// MARK: - Context

struct GenerationContext {
    let resolved: ResolvedAnswers
    let adjustments: PlanAdjustments
    let profile: EngineProfile
    let start: CalendarDay
    let target: CalendarDay?
    let weeks: Int
    let horizonEnd: CalendarDay
    let dayStart: Int
    let dayEnd: Int
    let preferred: ClockWindow

    init(input: ProgramInput, resolved: ResolvedAnswers) {
        self.resolved = resolved
        self.adjustments = input.adjustments
        self.profile = TemplateProfiles.profile(for: input.templateID)

        // A plan never starts in the past. No start date given: next Monday (the bank's own rule).
        let asked = resolved.day("q.start_date") ?? input.today.next(.mon)
        let start = Swift.max(asked, input.today)
        self.start = start

        // A target date at or before the start cannot be planned for: it is ignored.
        var target: CalendarDay?
        if case .day(let day)? = resolved.explicit("q.target_date"), day > start { target = day }
        self.target = target

        let weeks: Int
        if let target {
            let days = start.days(until: target)
            weeks = Swift.min(Swift.max((days + 6) / 7, 1), ProgramGenerator.maxWeeks)
        } else {
            weeks = ProgramGenerator.defaultWeeks
        }
        self.weeks = weeks
        var end = start.adding(days: weeks * 7 - 1)
        if let target, target.adding(days: -1) < end { end = target.adding(days: -1) }
        self.horizonEnd = end

        // Waking hours: from the profile or the answers when known, else the planner's default 07:00 to 22:00.
        let wake = resolved.explicitTime("q.wake_time") ?? TimelineRange.default.startMinute
        var bed = resolved.explicitTime("q.bedtime") ?? TimelineRange.default.endMinute
        if bed < wake + 120 { bed = TimelineRange.default.endMinute }
        self.dayStart = Swift.min(wake, 1440 - 120)
        self.dayEnd = Swift.min(Swift.max(bed, self.dayStart + 120), 1440)

        let lower = self.dayStart
        let upper = self.dayEnd
        func clipped(_ a: Int, _ b: Int) -> ClockWindow {
            let s = Swift.max(a, lower)
            let e = Swift.min(b, upper)
            return e - s >= 60 ? ClockWindow(start: s, end: e) : ClockWindow(start: lower, end: upper)
        }
        switch resolved.choice("q.time_of_day") {
        case "morning": self.preferred = clipped(lower, 12 * 60)
        case "afternoon": self.preferred = clipped(12 * 60, 17 * 60)
        case "evening": self.preferred = clipped(18 * 60, upper)
        default: self.preferred = clipped(17 * 60, upper)   // "any time": after the usual day
        }
    }

    func inHorizon(_ day: CalendarDay) -> Bool { day >= start && day <= horizonEnd }

    /// Every day of the horizon whose weekday is in the set, with its week index.
    func days(on weekdays: Set<Weekday>) -> [(week: Int, day: CalendarDay)] {
        let count = start.days(until: horizonEnd) + 1
        guard count > 0 else { return [] }
        var result: [(week: Int, day: CalendarDay)] = []
        for offset in 0..<count {
            let day = start.adding(days: offset)
            if weekdays.contains(day.weekday) { result.append((offset / 7, day)) }
        }
        return result
    }

    /// A window that is sure to hold `minutes`, inside the day.
    func window(_ lower: Int, _ upper: Int, minutes: Int) -> ClockWindow {
        let low = Swift.max(0, Swift.min(lower, 1440 - minutes))
        let high = Swift.min(1440, Swift.max(upper, low + minutes))
        return ClockWindow(start: low, end: high)
    }

    func chosenDays() -> [Weekday]? {
        guard case .multi(let ids)? = resolved.explicit("q.days") else { return nil }
        let days = ids.compactMap(Weekday.init(optionID:))
        return days.isEmpty ? nil : Array(Set(days)).sorted()
    }
}

// MARK: - Builder

struct Builder {
    let context: GenerationContext
    let chosen: Set<String>
    private(set) var occurrences: [PlannedOccurrence] = []
    /// Weekdays already holding a session, so the next session recipe can avoid them.
    private var sessionWeekdays: Set<Weekday> = []

    init(context: GenerationContext, chosen: Set<String>) {
        self.context = context
        self.chosen = chosen
    }

    private var resolved: ResolvedAnswers { context.resolved }

    mutating func add(_ recipe: Recipe, proposal: Proposal, order: Int) {
        switch recipe {
        case .sessions(let kind): addSessions(kind, proposal: proposal, order: order)
        case .weekly(let config): addWeekly(config, proposal: proposal, order: order)
        case .daily(let kind): addDaily(kind, proposal: proposal, order: order)
        case .rotation(let onChosenDays): addRotation(onChosenDays: onChosenDays, proposal: proposal, order: order)
        case .once(let kind): addOnce(kind, proposal: proposal, order: order)
        case .gradualWake: addGradualWake(proposal: proposal, order: order)
        case .rest: addRestDays(proposal: proposal, order: order)
        }
    }

    private func make(
        _ proposal: Proposal, order: Int, key: String, day: CalendarDay, minutes: Int, window: ClockWindow?,
        title: BankText, kind: OccurrenceKind, week: Int, lighter: Bool = false, icon: BlockIcon, color: BlockColor
    ) -> PlannedOccurrence {
        PlannedOccurrence(
            key: "\(proposal.id)|\(key)", proposalID: proposal.id, proposalOrder: order, day: day,
            durationMinutes: minutes, window: window, title: title, kind: kind, weekIndex: week,
            isLighterWeek: lighter, icon: icon, color: color)
    }

    // MARK: Sessions with progression

    private static let extraDayPreference: [Weekday] = [.sat, .sun, .wed, .fri, .mon, .tue, .thu]

    private mutating func addSessions(_ kind: SessionsKind, proposal: Proposal, order: Int) {
        let r = resolved
        let asked = Swift.min(Swift.max(r.int("q.sessions_per_week") ?? 3, 1), 6)
        let restDays = Swift.min(Swift.max(r.int("q.rest_days_per_week") ?? Guardrails.minRestDaysPerWeek, 1), 3)
        let maxCount = Swift.min(Guardrails.maxSessionsPerWeek, 7 - restDays)
        let level = Swift.min(Swift.max(r.int("q.level") ?? 2, 1), 5)
        let sessionMinutes = r.int("q.session_minutes") ?? 45
        let typeQuestion = r.bank.question("q.session_types")
        let knownTypes = Set(typeQuestion?.options.map(\.id) ?? [])
        var typeLabels: [String: BankText] = [:]
        for option in typeQuestion?.options ?? [] { typeLabels[option.id] = option.label }

        // Days, session count and types depend on the kind.
        var allowed: [Weekday]
        var count: Int
        var types: [String] = []
        var genericTitle = proposal.label
        var icon = BlockIcon.sport
        var color = BlockColor.green
        var studyHoursLoad: Int?

        switch kind {
        case .training, .study:
            if let days = context.chosenDays() {
                allowed = days
                count = Swift.min(asked, days.count)
            } else {
                allowed = LocalDefaults.daysBySessionCount[asked] ?? [.tue, .thu, .sat]
                count = asked
            }
            if kind == .training {
                types = r.multi("q.session_types")
                if chosen.contains("p.sport.long_session") { types.removeAll { $0 == "long_session" } }
            } else {
                genericTitle = PlanTexts.studySession
                icon = .study
                color = .indigo
                if case .number(let hours)? = r.explicit("q.weekly_hours") { studyHoursLoad = Int(hours * 60) }
            }
        case .longSession:
            let base = context.chosenDays() ?? (LocalDefaults.daysBySessionCount[asked] ?? [.tue, .thu, .sat])
            let free = Self.extraDayPreference.filter { !sessionWeekdays.contains($0) }
            if chosen.contains("p.sport.training"), let day = free.first {
                allowed = [day]
            } else {
                allowed = [base.max() ?? .sat]
            }
            count = 1
            types = knownTypes.contains("long_session") ? ["long_session"] : []
        case .strength:
            let base = context.chosenDays() ?? (LocalDefaults.daysBySessionCount[asked] ?? [.tue, .thu, .sat])
            let fresh = base.filter { !sessionWeekdays.contains($0) }
            count = chosen.contains("p.sport.training") ? Swift.min(2, asked) : asked
            allowed = fresh.count >= count ? fresh : base
            count = Swift.min(count, allowed.count)
            types = knownTypes.contains("strength") ? ["strength"] : []
        }

        count += kind == .longSession ? 0 : context.adjustments.extraSessions
        count = Swift.max(Swift.min(count, maxCount), 1)
        allowed = Array(Set(allowed)).sorted()
        if allowed.count < count {
            let missing = Self.extraDayPreference.filter { !allowed.contains($0) }
            allowed = Array(Set(allowed + missing.prefix(count - allowed.count))).sorted()
        }
        let weekdays = Self.spread(allowed, count: count)

        // Weekly load to reach: sessions times their length, except a long session (longer than a usual one)
        // and revision hours given by the person (capped by the session length when both are given).
        var plateau = count * sessionMinutes
        if kind == .longSession {
            plateau = Swift.min(sessionMinutes * 3 / 2, Guardrails.maxSessionMinutes)
        } else if let hours = studyHoursLoad {
            plateau = r.explicit("q.session_minutes") == nil ? hours : Swift.min(hours, plateau)
        }
        let lighter = pow(0.85, Double(context.adjustments.lighter))
        plateau = Swift.max(Int(Double(plateau) * lighter), count * Guardrails.minSessionMinutes)
        let hasTarget = context.target != nil

        let weeks = SessionEngine.plan(SessionEngineInput(
            sessionCount: count, targetWeeklyMinutes: plateau, typeIDs: types, knownTypeIDs: knownTypes,
            level: level, weeks: context.weeks, hasTargetDate: hasTarget, profile: context.profile))

        for week in weeks {
            for (slot, weekday) in weekdays.enumerated() where slot < week.minutes.count {
                let offset = week.index * 7 + (weekday.rawValue - context.start.weekday.rawValue + 7) % 7
                let day = context.start.adding(days: offset)
                guard context.inHorizon(day) else { continue }
                let minutes = week.minutes[slot]
                let title = week.typeIDs[slot].flatMap { typeLabels[$0] } ?? genericTitle
                occurrences.append(make(
                    proposal, order: order, key: "w\(week.index)s\(slot)", day: day, minutes: minutes,
                    window: context.window(context.preferred.start, context.preferred.end, minutes: minutes),
                    title: title, kind: .session, week: week.index, lighter: week.isLighter,
                    icon: icon, color: color))
            }
        }
        sessionWeekdays.formUnion(weekdays)
    }

    /// `count` days out of `days`, evenly spread (days sorted, `count` at most `days.count`).
    static func spread(_ days: [Weekday], count: Int) -> [Weekday] {
        let sorted = Array(Set(days)).sorted()
        let n = Swift.min(Swift.max(count, 0), sorted.count)
        guard n > 0 else { return [] }
        return (0..<n).map { sorted[$0 * sorted.count / n] }
    }

    // MARK: Weekly blocks

    private mutating func addWeekly(_ config: WeeklyConfig, proposal: Proposal, order: Int) {
        let weekday = config.dayQuestion.flatMap { resolved.choice($0) }.flatMap(Weekday.init(optionID:)) ?? config.fixedDay
        for entry in context.days(on: [weekday]) {
            occurrences.append(make(
                proposal, order: order, key: "w\(entry.week)", day: entry.day, minutes: config.minutes,
                window: context.window(context.preferred.start, context.preferred.end, minutes: config.minutes),
                title: proposal.label, kind: config.kind, week: entry.week, icon: config.icon, color: config.color))
        }
    }

    // MARK: Daily blocks

    private mutating func addDaily(_ kind: DailyKind, proposal: Proposal, order: Int) {
        let r = resolved
        let wake = r.time("q.wake_time") ?? 7 * 60
        let bed = r.time("q.bedtime") ?? 22 * 60 + 30
        var weekdays = Set(Weekday.allCases)
        var minutes = 15
        var window = context.preferred
        var title = proposal.label
        var icon = BlockIcon.health
        var color = BlockColor.pink

        switch kind {
        case .wake:
            weekdays = chosenWeekdays() ?? weekdays
            minutes = 10
            window = context.window(wake, wake + 60, minutes: minutes)
        case .routineSteps:
            weekdays = chosenWeekdays() ?? weekdays
            minutes = Swift.min(Swift.max(r.int("q.routine_minutes") ?? 45, Guardrails.minSessionMinutes), Guardrails.maxSessionMinutes)
            window = context.window(wake, wake + 120, minutes: minutes)
            title = PlanTexts.morningRoutine
        case .bedtime:
            minutes = 15
            window = context.window(bed - 60, bed, minutes: minutes)
            icon = .rest
            color = .indigo
        case .eveningPrep:
            guard r.choice("q.evening_prep") != "no" else { return }
            minutes = 10
            window = context.window(bed - 120, bed - 45, minutes: minutes)
            icon = .home
            color = .indigo
        case .cleaning:
            minutes = Swift.min(Swift.max(r.int("q.session_minutes") ?? 20, Guardrails.minSessionMinutes), 30)
            icon = .home
            color = .orange
            switch r.choice("q.clean_rhythm") {
            case "weekly": weekdays = [.sat]
            case "one_off":
                occurrences.append(make(
                    proposal, order: order, key: "once", day: context.start, minutes: minutes,
                    window: context.window(context.preferred.start, context.preferred.end, minutes: minutes),
                    title: title, kind: .routine, week: 0, icon: icon, color: color))
                return
            default: break
            }
        }
        for entry in context.days(on: weekdays) {
            occurrences.append(make(
                proposal, order: order, key: "d\(entry.day.ordinal)", day: entry.day, minutes: minutes,
                window: window, title: title, kind: .routine, week: entry.week, icon: icon, color: color))
        }
    }

    private func chosenWeekdays() -> Set<Weekday>? {
        context.chosenDays().map { Set($0) }
    }

    /// Wake-up time moved earlier by 15 minutes a week, down to the wanted time.
    /// The current wake-up time is not known: the first week starts 45 minutes after the wanted time.
    private mutating func addGradualWake(proposal: Proposal, order: Int) {
        let wanted = resolved.time("q.wake_time") ?? 7 * 60
        let weekdays = chosenWeekdays() ?? Set(Weekday.allCases)
        for entry in context.days(on: weekdays) {
            let time = Swift.min(wanted + Swift.max(45 - 15 * entry.week, 0), 1440 - 70)
            occurrences.append(make(
                proposal, order: order, key: "d\(entry.day.ordinal)", day: entry.day, minutes: 10,
                window: context.window(time, time + 60, minutes: 10),
                title: proposal.label, kind: .routine, week: entry.week, icon: .health, color: .pink))
        }
    }

    // MARK: Rotation through rooms

    private mutating func addRotation(onChosenDays: Bool, proposal: Proposal, order: Int) {
        let r = resolved
        var rooms = r.multi("q.rooms")
        if rooms.isEmpty { rooms = r.bank.question("q.rooms")?.options.prefix(2).map(\.id) ?? [] }
        guard !rooms.isEmpty else { return }
        let weekdays: Set<Weekday> = onChosenDays ? (chosenWeekdays() ?? [.sat]) : [.sat]
        let minutes = Swift.min(Swift.max(r.int("q.session_minutes") ?? 45, Guardrails.minSessionMinutes), Guardrails.maxSessionMinutes)
        for (index, entry) in context.days(on: weekdays).enumerated() {
            let room = rooms[index % rooms.count]
            let roomLabel = r.optionLabel(question: "q.rooms", option: room) ?? proposal.label
            let title = onChosenDays ? roomLabel : PlanTexts.compound(proposal.label, roomLabel)
            occurrences.append(make(
                proposal, order: order, key: "n\(index)", day: entry.day, minutes: minutes,
                window: context.window(context.preferred.start, context.preferred.end, minutes: minutes),
                title: title, kind: .routine, week: entry.week, icon: .home, color: .orange))
        }
    }

    // MARK: One-off tasks

    private mutating func addOnce(_ kind: OnceKind, proposal: Proposal, order: Int) {
        let r = resolved
        let lastDay = context.horizonEnd
        func clamp(_ day: CalendarDay) -> CalendarDay { Swift.min(Swift.max(day, context.start), lastDay) }
        func task(_ key: String, _ day: CalendarDay, _ minutes: Int, _ title: BankText, icon: BlockIcon = .task) -> PlannedOccurrence {
            make(proposal, order: order, key: key, day: day, minutes: minutes, window: nil, title: title,
                 kind: .task, week: Swift.max(context.start.days(until: day), 0) / 7, icon: icon, color: .blue)
        }

        switch kind {
        case .task(let offset, let minutes):
            occurrences.append(task("t", clamp(context.start.adding(days: offset)), minutes, proposal.label))
        case .gear:
            let items = r.multi("q.equipment")
            if items.isEmpty {
                occurrences.append(task("t", clamp(context.start.adding(days: 1)), 15, proposal.label, icon: .shopping))
            }
            for (index, item) in items.enumerated() {
                let label = r.optionLabel(question: "q.equipment", option: item).map { PlanTexts.compound(proposal.label, $0) } ?? proposal.label
                occurrences.append(task("g\(index)", clamp(context.start.adding(days: 1 + index)), 15, label, icon: .shopping))
            }
        case .registration:
            guard r.choice("q.registration_status") != "done" else { return }
            occurrences.append(task("t", context.start, 15, proposal.label))
        case .mockExams:
            let minutes = Swift.min(Swift.max(r.int("q.session_minutes") ?? 60, Guardrails.minSessionMinutes), Guardrails.maxSessionMinutes)
            var days: [CalendarDay] = []
            if let target = context.target {
                days = [14, 7].map { target.adding(days: -$0) }.filter { $0 >= context.start }
            }
            if days.isEmpty { days = [clamp(context.start.adding(days: 14))] }
            for (index, day) in days.enumerated() {
                occurrences.append(task("m\(index)", clamp(day), minutes, proposal.label, icon: .study))
            }
        case .deepClean:
            var day = context.start.adding(days: 7)
            if case .day(let asked)? = r.explicit("q.target_date"), asked >= context.start { day = asked }
            guard day <= lastDay || context.target == nil else { return }
            let morning = context.window(context.dayStart, 12 * 60, minutes: 90)
            occurrences.append(make(
                proposal, order: order, key: "once", day: day, minutes: 90, window: morning,
                title: proposal.label, kind: .routine, week: Swift.max(context.start.days(until: day), 0) / 7,
                icon: .home, color: .orange))
        }
    }

    // MARK: Rest days

    /// Rest markers on the weekdays that hold no session, as many per week as asked (1 to 3).
    mutating func addRestDays(proposal: Proposal, order: Int) {
        let wanted = Swift.min(Swift.max(resolved.int("q.rest_days_per_week") ?? 1, 1), 3)
        var sessionDaysByWeek: [Int: Set<Weekday>] = [:]
        for item in occurrences where item.kind == .session {
            sessionDaysByWeek[item.weekIndex, default: []].insert(item.day.weekday)
        }
        for week in 0..<context.weeks {
            let used = sessionDaysByWeek[week] ?? []
            let free = context.days(on: Set(Weekday.allCases.filter { !used.contains($0) })).filter { $0.week == week }
            for entry in free.prefix(wanted) {
                occurrences.append(make(
                    proposal, order: order, key: "r\(entry.day.ordinal)", day: entry.day, minutes: 10, window: nil,
                    title: proposal.label, kind: .rest, week: week, icon: .rest, color: .teal))
            }
        }
    }
}
