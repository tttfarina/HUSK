import SwiftUI
import TaskCore
import PlannerCore

enum CalendarMode: String, CaseIterable, Identifiable {
    case day, week, month
    var id: String { rawValue }
    var titleKey: LocalizedStringKey {
        switch self {
        case .day: return "cal.mode.day"
        case .week: return "cal.mode.week"
        case .month: return "cal.mode.month"
        }
    }
}

/// The state of the calendar: the day shown, its tasks, the open task and the clock of the hourglass.
/// Every gesture goes through `act`, which keeps a copy first so that "Annuler" puts everything back.
@Observable
@MainActor
final class AgendaModel {
    @ObservationIgnored let agenda: AgendaStore
    @ObservationIgnored let undo: UndoCenter
    /// Tells the other screens that tasks changed.
    @ObservationIgnored var onChanged: () -> Void = {}
    @ObservationIgnored private var gauge = TimeGauge()
    @ObservationIgnored let map = DropMap()
    private let calendar = Calendar.current

    var day: Date
    var mode: CalendarMode = .day
    var grown: UUID?
    var folded: Set<DayPeriod> = []
    var composer: ComposerStart?
    /// The task held under the finger: the bar then becomes a bin.
    var carried: CarriedTask?
    /// A duration slides or a task is being put down: the day must not turn.
    @ObservationIgnored var isHeld = false
    private(set) var isPaused = false
    private(set) var byDay: [Date: [AgendaTask]] = [:]

    struct ComposerStart: Identifiable {
        let id = UUID()
        let draft: TaskDraft
    }

    init(agenda: AgendaStore, undo: UndoCenter) {
        self.agenda = agenda
        self.undo = undo
        day = Calendar.current.startOfDay(for: Date())
        reload()
    }

    // MARK: Reading

    var isToday: Bool { calendar.isDateInToday(day) }

    func tasks(on date: Date) -> [AgendaTask] { byDay[calendar.startOfDay(for: date)] ?? [] }

    func reload() {
        let rules = (try? agenda.rules()) ?? [:]
        byDay = ((try? agenda.tasksByDay()) ?? [:]).mapValues { tasks in
            tasks.map { AgendaTask($0, rule: $0.seriesID.flatMap { rules[$0] }) }
        }
        if let grown, !byDay.values.contains(where: { $0.contains { $0.id == grown } }) { self.grown = nil }
    }

    /// The task of the moment, or the free time before the next one.
    func now(at date: Date) -> GaugeState {
        let today = calendar.startOfDay(for: date)
        return gauge.state(tasks: (byDay[today] ?? []).compactMap { item(for: $0.id) }, at: date, calendar: calendar)
    }

    private func item(for id: UUID) -> TaskItem? { try? agenda.store.task(id: id) }

    // MARK: Moving in time

    func show(_ date: Date) {
        day = calendar.startOfDay(for: date)
        grown = nil
        try? agenda.refreshSeries(through: calendar.date(byAdding: .day, value: 31, to: day))
        reload()
    }

    /// One day, one week or one month further.
    func step(_ direction: Int) {
        let unit: Calendar.Component = mode == .day ? .day : mode == .week ? .weekOfYear : .month
        if let next = calendar.date(byAdding: unit, value: direction, to: day) { show(next) }
    }

    /// The seven days of the strip, the chosen one in the middle.
    var strip: [Date] { (-3...3).compactMap { calendar.date(byAdding: .day, value: $0, to: day) } }

    // MARK: Gestures

    /// Runs a change. `message` receives its result; nil = nothing to say.
    @discardableResult
    func act<Result>(_ change: (AgendaStore) throws -> Result, message: (Result) -> String?) -> Result? {
        undo.run(
            copy: try? agenda.store.backup(), { try change(agenda) }, message: message, changed: { changed() },
            restore: { [weak self] copy in
                try? self?.agenda.store.restore(copy)
                self?.changed()
            })
    }

    private func changed() {
        reload()
        onChanged()
    }

    func toggleDone(_ id: UUID) {
        guard let task = item(for: id) else { return }
        let isDone = task.state == .done
        act { try $0.store.setState(task, isDone ? .todo : .done) } message: { _ in
            isDone ? nil : String(localized: "undo.done \(task.title)")
        }
    }

    func rename(_ id: UUID, _ title: String) {
        guard let task = item(for: id), title != task.title,
              !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        act { try $0.rename(task, title) } message: { _ in nil }
    }

    func setMinutes(_ id: UUID, _ minutes: Int) {
        guard let task = item(for: id), task.estimatedMinutes != minutes else { return }
        act { try $0.setMinutes(task, minutes) } message: { pushed in
            Self.pushedText(pushed) ?? "\(task.title), \(PlannerFormat.minutes(minutes))"
        }
    }

    func toggleWeekday(_ task: AgendaTask, _ weekday: Int) {
        guard let item = item(for: task.id) else { return }
        var days = task.rule?.weekdays ?? []
        if days.contains(weekday) { days.remove(weekday) } else { days.insert(weekday) }
        let kept = task.rule?.frequency.usesWeekdays == true ? task.rule?.frequency : nil
        act { try $0.setRule(item, RepeatRule(kept ?? .weekly, weekdays: days).valid) } message: { _ in nil }
    }

    func move(_ id: UUID, to period: DayPeriod, on date: Date? = nil, before next: UUID? = nil) {
        guard let task = item(for: id) else { return }
        let target = next.flatMap { item(for: $0) }
        act { try $0.move(task, to: period, on: date ?? day, before: target) } message: { pushed in
            Self.pushedText(pushed) ?? String(localized: "undo.moved \(L10n.string(period.nameKey))")
        }
    }

    func move(_ id: UUID, toDay date: Date) {
        guard let task = item(for: id) else { return }
        act { try $0.move(task, toDay: date) } message: { _ in
            String(localized: "undo.moved \(date.formatted(.dateTime.weekday(.wide).day()))")
        }
    }

    func delete(_ id: UUID) {
        guard let task = item(for: id) else { return }
        let title = task.title
        if grown == id { grown = nil }
        act { try $0.store.delete(task) } message: { _ in String(localized: "undo.deleted \(title)") }
    }

    func add(_ draft: TaskDraft) {
        act { try $0.add(draft) } message: { task in
            guard let date = task.plannedDate, !Calendar.current.isDate(date, inSameDayAs: self.day) else { return nil }
            return String(localized: "undo.added \(date.formatted(.dateTime.weekday(.wide).day()))")
        }
    }

    func startNow(title: String, minutes: Int) {
        act { try $0.startNow(title: title, minutes: minutes) } message: { _ in String(localized: "undo.started \(title)") }
        show(Date())
        mode = .day
    }

    // MARK: Hourglass

    func togglePause() {
        let date = Date()
        if gauge.isPaused {
            let minutes = gauge.resume(at: date)
            if minutes > 0, let id = gauge.taskID, let task = item(for: id) {
                act { try $0.setMinutes(task, task.estimatedMinutes + minutes) } message: { _ in nil }
            }
        } else {
            _ = now(at: date)
            gauge.pause(at: date)
        }
        isPaused = gauge.isPaused
    }

    /// The gauge forgets a pause when its task is over: the views follow.
    func syncPause() {
        if isPaused != gauge.isPaused { isPaused = gauge.isPaused }
    }

    func addTenMinutes(_ id: UUID) {
        guard let task = item(for: id) else { return }
        act { try $0.setMinutes(task, task.estimatedMinutes + 10) } message: { _ in L10n.string("undo.tenMore") }
    }

    func finish(_ id: UUID) {
        if gauge.isPaused { togglePause() }
        guard let task = byDay[calendar.startOfDay(for: Date())]?.first(where: { $0.id == id }), !task.isDone else { return }
        toggleDone(id)
    }

    // MARK: Composer

    func compose(in period: DayPeriod? = nil, on date: Date? = nil) {
        let wanted: DayPeriod
        if let period { wanted = period } else {
            wanted = isToday ? DayPeriod(startMinute: PlannerLogic.minuteOfDay(Date(), calendar: calendar)) : .anytime
        }
        composer = ComposerStart(draft: TaskDraft(period: wanted, day: date ?? day))
    }

    static func pushedText(_ count: Int) -> String? {
        switch count {
        case 0: return nil
        case 1: return L10n.string("undo.pushed.one")
        default: return String(localized: "undo.pushed \(count)")
        }
    }
}

extension DayPeriod {
    /// For a sentence: "n'importe quand", "matin"...
    var nameKey: String { "cal.period.\(rawValue).inline" }
}
