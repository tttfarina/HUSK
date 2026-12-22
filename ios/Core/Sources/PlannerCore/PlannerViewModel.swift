import Foundation
import Observation
import TaskCore

/// State of the day planner screen. No UI code here; the clock and calendar are injected.
@MainActor
@Observable
public final class PlannerViewModel {
    /// Start of the day being shown.
    public private(set) var selectedDay: Date
    /// Blocks of the selected day, in chronological order (without a block waiting for its deletion).
    public private(set) var blocks: [PlannerBlock] = []
    /// Not done and not on the timeline yet: can be dropped on it.
    public private(set) var placeable: [TaskItem] = []
    /// Every task planned on the selected day (blocks and tasks without a start time), for the "Day" list view.
    public private(set) var dayTasks: [TaskItem] = []
    /// Blocks marked "to replan" on today or an earlier day.
    public private(set) var toReplan: [PlannerBlock] = []
    /// Set when "Les laisser" was chosen. Lasts until the app restarts.
    public private(set) var replanDismissed = false
    /// Block hidden for a few seconds so the deletion can be undone.
    public private(set) var pendingDeletionID: UUID?
    /// Hours from the profile (or the default). Widened automatically to show every block.
    public var baseRange: TimelineRange = .default
    public var saveFailed = false
    public private(set) var lastError: TaskError?

    public let store: TaskStore
    private let now: () -> Date
    private let calendar: Calendar
    private var tasksByID: [UUID: TaskItem] = [:]

    public init(store: TaskStore, now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.store = store
        self.now = now
        self.calendar = calendar
        self.selectedDay = calendar.startOfDay(for: now())
        reload()
    }

    // MARK: Derived values

    public var today: Date { calendar.startOfDay(for: now()) }
    public var isToday: Bool { selectedDay == today }

    public var visibleRange: TimelineRange { baseRange.covering(blocks) }

    /// Minute of the day for the "now" marker, only when the selected day is today.
    public func nowMinute(at date: Date) -> Int? {
        calendar.isDate(date, inSameDayAs: selectedDay) ? PlannerLogic.minuteOfDay(date, calendar: calendar) : nil
    }

    public func snapshot(at date: Date) -> NowSnapshot {
        guard let minute = nowMinute(at: date) else { return .empty }
        return PlannerLogic.snapshot(of: blocks, atMinute: minute)
    }

    public func status(of block: PlannerBlock, at date: Date) -> BlockStatus {
        PlannerLogic.status(of: block, atMinute: nowMinute(at: date))
    }

    /// Minutes since midnight of a date, with the model's calendar (used by the time field of the form).
    public func minute(of date: Date) -> Int {
        PlannerLogic.minuteOfDay(date, calendar: calendar)
    }

    public func date(atMinute minute: Int) -> Date {
        PlannerLogic.date(on: selectedDay, atMinute: minute, calendar: calendar)
    }

    public var overlappingIDs: Set<UUID> { ColumnLayout.overlappingIDs(blocks) }

    public var showsReplanList: Bool { !toReplan.isEmpty && !replanDismissed }

    public func task(for id: UUID) -> TaskItem? { tasksByID[id] }

    // MARK: Loading

    public func reload() {
        do {
            let all = try store.allTasks()
            var byID: [UUID: TaskItem] = [:]
            var dayBlocks: [PlannerBlock] = []
            var replan: [(day: Date, block: PlannerBlock)] = []
            var free: [TaskItem] = []
            var onSelectedDay: [TaskItem] = []
            let todayStart = today
            for task in all {
                byID[task.id] = task
                if task.id == pendingDeletionID { continue }
                if let planned = task.plannedDate, calendar.isDate(planned, inSameDayAs: selectedDay) {
                    onSelectedDay.append(task)
                }
                if let block = task.plannerBlock, let planned = task.plannedDate {
                    if calendar.isDate(planned, inSameDayAs: selectedDay) { dayBlocks.append(block) }
                    let day = calendar.startOfDay(for: planned)
                    if block.needsReplanning, !block.isDone, day <= todayStart { replan.append((day, block)) }
                } else if task.state != .done {
                    free.append(task)
                }
            }
            tasksByID = byID
            dayTasks = onSelectedDay
            blocks = PlannerLogic.sorted(dayBlocks)
            toReplan = replan
                .sorted { ($0.day, $0.block.startMinute) < ($1.day, $1.block.startMinute) }
                .map(\.block)
            placeable = free.sorted { $0.createdAt < $1.createdAt }
            if toReplan.isEmpty { replanDismissed = false }
        } catch {
            saveFailed = true
        }
    }

    // MARK: Navigation

    public func showNextDay() { select(PlannerLogic.nextDay(after: selectedDay, calendar: calendar)) }
    public func showPreviousDay() { select(PlannerLogic.previousDay(before: selectedDay, calendar: calendar)) }
    public func showToday() { select(today) }

    /// Shows any day (the week strip of the "Day" tab).
    public func show(day: Date) { select(day) }

    private func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
        reload()
    }

    // MARK: Create, edit, move

    /// Start proposed for a new block of `duration` minutes: the next free quarter of an hour.
    public func suggestedStart(duration: Int = PlannerLogic.defaultDuration, at date: Date) -> Int {
        PlannerLogic.defaultStart(existing: blocks, nowMinute: nowMinute(at: date), duration: duration, in: visibleRange)
    }

    @discardableResult
    public func addBlock(title: String, startMinute: Int, duration: Int, icon: BlockIcon, color: BlockColor) -> Bool {
        let planned = date(atMinute: startMinute)
        return run {
            try store.createBlock(
                title: title, plannedDate: planned, startMinute: startMinute, minutes: duration,
                iconRaw: icon.rawValue, colorRaw: color.rawValue)
        }
    }

    @discardableResult
    public func updateBlock(id: UUID, title: String, startMinute: Int, duration: Int, icon: BlockIcon, color: BlockColor) -> Bool {
        guard let task = tasksByID[id] else { return false }
        let planned = date(atMinute: startMinute)
        return run {
            try store.updateBlock(
                task, title: title, plannedDate: planned, startMinute: startMinute, minutes: duration,
                iconRaw: icon.rawValue, colorRaw: color.rawValue)
        }
    }

    /// Puts an existing task on the selected day, at the next free quarter, keeping its estimated duration.
    @discardableResult
    public func place(_ task: TaskItem, at date: Date) -> Bool {
        let duration = task.estimatedMinutes
        let start = suggestedStart(duration: duration, at: date)
        return updateBlock(
            id: task.id, title: task.title, startMinute: start, duration: duration,
            icon: task.blockIcon, color: task.blockColor)
    }

    /// Drag result: moves a block by `delta` minutes, snapped to 5 minutes and kept inside the visible hours.
    @discardableResult
    public func move(id: UUID, byMinutes delta: Int) -> Bool {
        guard let block = blocks.first(where: { $0.id == id }) else { return false }
        let start = PlannerLogic.movedStart(
            from: block.startMinute, byMinutes: delta, duration: block.durationMinutes, in: visibleRange)
        guard start != block.startMinute || block.needsReplanning else { return true }
        return updateBlock(
            id: id, title: block.title, startMinute: start, duration: block.durationMinutes,
            icon: block.icon, color: block.color)
    }

    // MARK: State

    public func toggleDone(id: UUID) {
        guard let task = tasksByID[id] else { return }
        let next: TaskState = task.state == .done ? .todo : .done
        run { try store.setState(task, next) }
    }

    /// "Not today": calm, no negative wording. The block waits in the replan list.
    public func skipToday(id: UUID) {
        guard let task = tasksByID[id] else { return }
        run { try store.setNeedsReplanning(task, true) }
    }

    /// Puts a "to replan" block back in the day.
    public func restore(id: UUID) {
        guard let task = tasksByID[id] else { return }
        run { try store.setNeedsReplanning(task, false) }
    }

    /// "Les remettre à demain": every block of the replan list goes to tomorrow, same start time, in one save.
    @discardableResult
    public func moveReplanListToTomorrow() -> Bool {
        let target = PlannerLogic.replanTargetDay(now: now(), calendar: calendar)
        let moves: [(task: TaskItem, plannedDate: Date)] = toReplan.compactMap { block in
            guard let task = tasksByID[block.id] else { return nil }
            return (task, PlannerLogic.date(on: target, atMinute: block.startMinute, calendar: calendar))
        }
        guard !moves.isEmpty else { return true }
        return run { try store.moveBlocks(moves) }
    }

    /// "Les laisser": hides the list until the app restarts. Nothing is changed or lost.
    public func dismissReplanList() { replanDismissed = true }

    // MARK: Deletion with undo

    /// Hides the block. It is really deleted by `commitPendingDeletion()` (the view calls it after a few seconds).
    public func requestDelete(id: UUID) {
        commitPendingDeletion()
        pendingDeletionID = id
        reload()
    }

    public func undoDelete() {
        pendingDeletionID = nil
        reload()
    }

    public func commitPendingDeletion() {
        guard let id = pendingDeletionID else { return }
        pendingDeletionID = nil
        if let task = tasksByID[id] {
            run { try store.delete(task) }
        } else {
            reload()
        }
    }

    // MARK: Plumbing

    @discardableResult
    private func run<T>(_ work: () throws -> T) -> Bool {
        lastError = nil
        var ok = false
        do {
            _ = try work()
            ok = true
        } catch let error as TaskError {
            lastError = error
        } catch {
            saveFailed = true
        }
        reload()
        return ok
    }
}
