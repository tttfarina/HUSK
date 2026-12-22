import Foundation
import SwiftData
import OnboardingCore
import PlannerCore
import TaskCore

public enum PlanError: Error, Equatable, Sendable {
    case nothingToPlan
    case notActive
    case notPaused
    case unreadablePlan
}

/// Creates, pauses, resumes and removes plans on the device (no network).
/// Same rule as the task store: nothing is written when an input is refused.
/// `context` must be the one the `TaskStore` uses, so a plan and its tasks are saved together.
@MainActor
public final class PlanStore {
    public let taskStore: TaskStore
    private let context: ModelContext
    private let calendar: Calendar
    private let now: () -> Date

    public init(context: ModelContext, taskStore: TaskStore, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.taskStore = taskStore
        self.calendar = calendar
        self.now = now
    }

    public var today: CalendarDay { CalendarDay(date: now(), calendar: calendar) }

    // MARK: Reading

    /// Active and paused plans, newest first.
    public func plans() throws -> [PlanRecord] {
        try context.fetch(FetchDescriptor<PlanRecord>())
            .filter { $0.state == .active || $0.state == .paused }
            .sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }

    /// Blocks already in the planner for `days` days from `from`, as plain values, by day.
    /// Used to place plan blocks without overlap.
    public func existingBlocks(from: CalendarDay, days: Int) throws -> [CalendarDay: [PlannerBlock]] {
        let last = from.adding(days: Swift.max(days, 0))
        var result: [CalendarDay: [PlannerBlock]] = [:]
        for task in try taskStore.allTasks() {
            guard let block = task.plannerBlock, let planned = task.plannedDate else { continue }
            let day = CalendarDay(date: planned, calendar: calendar)
            if day >= from && day <= last { result[day, default: []].append(block) }
        }
        return result
    }

    // MARK: Create

    /// Creates the plan and its blocks in the planner, in one save. `preview.program` holds only what was placed:
    /// what did not fit is left out (the person was told).
    @discardableResult
    public func commit(
        goalText: String, familyID: String, proposalIDs: [String], answers: PlanAnswers,
        templateID: String?, bankVersion: Int, preview: PlanPreview, language: OnboardingLanguage
    ) throws -> PlanRecord {
        let program = preview.program
        guard !program.occurrences.isEmpty else { throw PlanError.nothingToPlan }

        let record = PlanRecord(goalText: goalText, createdAt: now())
        record.familyID = familyID
        record.templateID = templateID
        record.bankVersion = bankVersion
        record.languageRaw = language.rawValue
        record.startDayISO = program.startDay.isoString
        record.endDayISO = program.endDay.isoString
        record.proposalIDs = proposalIDs
        record.answers = answers
        record.program = program
        context.insert(record)
        do {
            try taskStore.createPlanTasks(planID: record.id, drafts: drafts(for: program.occurrences, language: language))
        } catch {
            context.delete(record)
            throw error
        }
        return record
    }

    private func drafts(for occurrences: [PlannedOccurrence], language: OnboardingLanguage) -> [PlanTaskDraft] {
        occurrences.map { item in
            PlanTaskDraft(
                occurrenceKey: item.key, title: item.title[language], minutes: item.durationMinutes,
                plannedDate: item.day.startOfDay(calendar: calendar), startMinute: item.startMinute,
                iconRaw: item.icon.rawValue, colorRaw: item.color.rawValue)
        }
    }

    // MARK: Remove

    /// "Delete this plan": removes the blocks still to do from today on, keeps done ones and the past.
    /// Returns how many tasks were removed.
    @discardableResult
    public func removePlan(_ plan: PlanRecord) throws -> Int {
        let removed = try taskStore.deleteFuturePlanTasks(planID: plan.id, from: today.startOfDay(calendar: calendar))
        plan.state = .removed
        plan.pausedOnISO = nil
        plan.pausedKeys = []
        plan.modifiedAt = now()
        try context.save()
        return removed.count
    }

    // MARK: Pause and resume

    /// Takes the blocks still to do out of the planner and remembers them. Done blocks stay.
    public func pause(_ plan: PlanRecord) throws {
        guard plan.state == .active else { throw PlanError.notActive }
        let day = today
        let keys = try taskStore.deleteFuturePlanTasks(planID: plan.id, from: day.startOfDay(calendar: calendar))
        plan.pausedKeys = keys
        plan.pausedOnISO = day.isoString
        plan.state = .paused
        plan.modifiedAt = now()
        try context.save()
    }

    /// Puts the remembered items back, moved by the number of days the plan was paused:
    /// what was due the day it stopped is now due `day`. Returns what found no room.
    @discardableResult
    public func resume(_ plan: PlanRecord, on day: CalendarDay? = nil) throws -> [UnplacedOccurrence] {
        guard plan.state == .paused else { throw PlanError.notPaused }
        guard var program = plan.program, let pausedOn = plan.pausedOn else { throw PlanError.unreadablePlan }
        let restart = Swift.max(day ?? today, today)
        let shift = Swift.max(pausedOn.days(until: restart), 0)
        let keys = Set(plan.pausedKeys)

        var remaining: [PlannedOccurrence] = []
        var kept: [PlannedOccurrence] = []
        for item in program.occurrences {
            if keys.contains(item.key) {
                var moved = item
                moved.day = item.day.adding(days: shift)
                moved.startMinute = nil
                remaining.append(moved)
            } else {
                kept.append(item)
            }
        }
        let lastDay = remaining.map(\.day).max() ?? restart
        let existing = try existingBlocks(
            from: restart, days: Swift.max(restart.days(until: lastDay), 0) + PlanScheduler.suggestionDays + 1)
        let result = PlanScheduler.place(remaining, existing: existing)
        let language = plan.languageRaw.flatMap(OnboardingLanguage.init(rawValue:)) ?? .fr
        try taskStore.createPlanTasks(planID: plan.id, drafts: drafts(for: result.placed, language: language))

        program.occurrences = Program.ordered(kept + result.placed)
        if let last = program.occurrences.map(\.day).max(), last > program.endDay { program.endDay = last }
        plan.program = program
        plan.endDayISO = program.endDay.isoString
        plan.pausedKeys = []
        plan.pausedOnISO = nil
        plan.state = .active
        plan.modifiedAt = now()
        try context.save()
        return result.unplaced
    }
}
