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
    nonisolated static let hasCarriedKey = "calendar.hasCarried"
    var grown: UUID?
    var folded: Set<DayPeriod> = []
    var composer: ComposerStart?
    /// The task held under the finger: the bar then becomes a bin.
    var carried: CarriedTask?
    /// A duration slides or a task is being put down: the day must not turn.
    @ObservationIgnored var isHeld = false
    private(set) var isPaused = false
    private(set) var completedAt: Date?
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
        let series = (try? agenda.allSeries()) ?? [:]
        byDay = ((try? agenda.tasksByDay()) ?? [:]).mapValues { tasks in
            tasks.map { AgendaTask($0, series: $0.seriesID.flatMap { series[$0] }) }
        }
        if let grown, !byDay.values.contains(where: { $0.contains { $0.id == grown } }) { self.grown = nil }
    }

    /// The task of the moment, or the free time before the next one.
    func now(at date: Date) -> GaugeState {
        let today = calendar.startOfDay(for: date)
        return gauge.state(tasks: (byDay[today] ?? []).compactMap { item(for: $0.id) }, at: date, calendar: calendar)
    }

    func reading(at date: Date) -> GaugeReading {
        let items = tasks(on: date).compactMap { item(for: $0.id) }
        return gauge.reading(tasks: items, at: date, calendar: calendar)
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
    func act<Result>(
        more: UndoCenter.More? = nil, _ change: (AgendaStore) throws -> Result, message: (Result) -> String?
    ) -> Result? {
        undo.run(
            copy: try? agenda.store.backup(), { try change(agenda) }, message: message, changed: { changed() },
            restore: { [weak self] copy in
                self?.completedAt = nil
                try? self?.agenda.store.restore(copy)
                self?.changed()
            }, more: more)
    }

    /// What was carried or stretched is seen where it is, and can be put back the same way: no message on the screen,
    /// only words for VoiceOver. UndoCenter clears the previous snapshot on a silent change.
    private func quietly(_ text: String) -> String? {
        AccessibilityNotification.Announcement(text).post()
        return nil
    }

    /// A change on a repeated task is for its day. The message offers the next ones.
    private func following(_ task: TaskItem) -> UndoCenter.More? {
        guard task.seriesID != nil else { return nil }
        let id = task.id
        return UndoCenter.More(
            label: L10n.string("undo.following"), done: L10n.string("undo.followingDone")
        ) { [weak self] in self?.keepForFollowing(id) }
    }

    private func keepForFollowing(_ id: UUID) {
        guard let task = item(for: id) else { return }
        try? agenda.applyToFollowing(task)
        changed()
    }

    private func changed() {
        reload()
        onChanged()
    }

    func toggleDone(_ id: UUID) {
        guard let task = item(for: id) else { return }
        let isDone = task.state == .done
        act { try $0.store.setState(task, isDone ? .todo : .done) } message: { _ in
            self.completedAt = isDone || self.mode != .day ? nil : Date()
            return isDone ? nil : String(localized: "undo.done \(task.title)")
        }
    }

    func rename(_ id: UUID, _ title: String) {
        guard let task = item(for: id), title != task.title,
              !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        act(more: following(task)) { try $0.rename(task, title) } message: { _ in
            task.seriesID == nil ? nil : String(localized: "undo.renamed \(task.title)")
        }
    }

    func setMinutes(_ id: UUID, _ minutes: Int) {
        guard let task = item(for: id), task.estimatedMinutes != minutes else { return }
        act { try $0.setMinutes(task, minutes) } message: { pushed in
            quietly(Self.pushedText(pushed) ?? "\(task.title), \(PlannerFormat.minutes(minutes))")
        }
    }

    func move(_ id: UUID, to period: DayPeriod, on date: Date? = nil, before next: UUID? = nil) {
        guard let task = item(for: id) else { return }
        let target = next.flatMap { item(for: $0) }
        act { try $0.move(task, to: period, on: date ?? day, before: target) } message: { pushed in
            quietly(Self.pushedText(pushed) ?? String(localized: "undo.moved \(L10n.string(period.nameKey))"))
        }
    }

    func move(_ id: UUID, toDay date: Date) {
        guard let task = item(for: id) else { return }
        act { try $0.move(task, toDay: date) } message: { _ in
            quietly(String(localized: "undo.moved \(date.formatted(.dateTime.weekday(.wide).day()))"))
        }
    }

    func delete(_ id: UUID) {
        guard let task = item(for: id) else { return }
        let title = task.title
        if grown == id { grown = nil }
        var more: UndoCenter.More?
        if let series = task.seriesID, let day = task.plannedDate {
            more = UndoCenter.More(
                label: L10n.string("undo.following"), done: L10n.string("undo.followingStopped")
            ) { [weak self] in
                try? self?.agenda.stopSeries(series, after: day)
                self?.changed()
            }
        }
        act(more: more) { try $0.store.delete(task) } message: { _ in String(localized: "undo.deleted \(title)") }
    }

    // MARK: Being late

    /// Something of today can still be moved.
    var hasRest: Bool { isToday && tasks(on: day).contains { !$0.isDone } }

    func delayRest(by minutes: Int) {
        act { try $0.delayRest(by: minutes) } message: { count in
            count == 0 ? L10n.string("undo.nothingToMove")
                : String(localized: "undo.delayed \(PlannerFormat.minutes(minutes))")
        }
    }

    func moveRestToTomorrow() {
        act { try $0.moveRestToTomorrow() } message: { count in
            switch count {
            case 0: return L10n.string("undo.nothingToMove")
            case 1: return L10n.string("undo.tomorrow.one")
            default: return String(localized: "undo.tomorrow \(count)")
            }
        }
    }

    /// For the reminders.
    var reminderTasks: [ReminderTask] {
        byDay.flatMap { day, tasks in
            tasks.map { ReminderTask(id: $0.id, title: $0.title, day: day, startMinute: $0.start, isDone: $0.isDone) }
        }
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
