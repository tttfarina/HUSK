import XCTest
import SwiftData
import CaptureCore
import PlannerCore
import ShoppingCore
import TaskCore
import IntentCore
@testable import AdaptationCore

/// UTC calendar, so the tests give the same result on every machine.
let testCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// Friday 2024-03-15 10:00 UTC.
let friday10 = Date(timeIntervalSince1970: 1_710_496_800)

/// The start of the day `offset` days after `base`.
func day(_ offset: Int, from base: Date = friday10) -> Date {
    let start = testCalendar.startOfDay(for: base)
    return testCalendar.date(byAdding: .day, value: offset, to: start)!
}

/// `hours` after Friday 10:00.
func friday(hoursAfter10 hours: Int) -> Date { friday10.addingTimeInterval(TimeInterval(hours * 3600)) }

/// A stable identifier made of the title, so that order ties do not depend on a random UUID.
func stableID(_ title: String) -> UUID {
    var bytes = Array(title.utf8.prefix(16))
    while bytes.count < 16 { bytes.append(0) }
    return UUID(uuid: (
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
        bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
}

let testRules = DemandingRules(minutes: 45, domainRaws: ["work"])

/// A task of the rules, planned `dayOffset` days after Friday by default.
func snap(
    _ title: String, minutes: Int = 30, start: Int? = nil, quadrant: PriorityQuadrant = .unclassified,
    domain: TaskDomain = .other, due: Date? = nil, dayOffset: Int? = 0, state: TaskState = .todo,
    replan: Bool = false, created: Int = 0
) -> TaskSnapshot {
    TaskSnapshot(
        id: stableID(title), title: title, minutes: minutes, state: state,
        plannedDate: dayOffset.map { day($0) }, startMinute: start, quadrant: quadrant,
        domainRaw: domain.rawValue, dueDate: due, needsReplanning: replan,
        createdAt: Date(timeIntervalSince1970: TimeInterval(created)))
}

func context(now: Date = friday10, dayOffset: Int = 0, range: TimelineRange = .default) -> ReorganizationContext {
    ReorganizationContext(now: now, calendar: testCalendar, day: day(dayOffset), range: range, rules: testRules)
}

func plan(
    _ request: QuickActionRequest, _ tasks: [TaskSnapshot], now: Date = friday10, dayOffset: Int = 0
) -> ReorganizationResult {
    ReorganizationPlanner.plan(for: request, tasks: tasks, context: context(now: now, dayOffset: dayOffset))
}

/// The plan of a result, or a test failure that shows what came back instead.
func expectPlan(
    _ result: ReorganizationResult, file: StaticString = #filePath, line: UInt = #line
) throws -> ReorganizationPlan {
    guard case .plan(let plan) = result else {
        XCTFail("expected a plan, got \(result)", file: file, line: line)
        throw TestFailure.unexpected
    }
    return plan
}

enum TestFailure: Error { case unexpected }

func loadAdaptationBank() throws -> AdaptationBank { try AdaptationBank.loadBundled() }

/// Real stores on an in-memory container and a clock the test controls.
@MainActor
final class Stores {
    let container: ModelContainer
    let tasks: TaskStore
    let shopping: ShoppingStore
    let notes: NoteStore
    let history: DurationHistoryStore
    var current = friday10

    init() throws {
        container = try ModelContainer(
            for: Note.self, TaskItem.self, TaskStep.self, ShoppingItem.self, DurationRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        // The stores read the clock through closures that do not outlive this object in the tests.
        var clock = friday10
        let tick: () -> Date = { clock = clock.addingTimeInterval(1); return clock }
        tasks = TaskStore(context: context, now: tick)
        shopping = ShoppingStore(context: context, now: tick)
        notes = NoteStore(context: context, now: tick)
        history = DurationHistoryStore(context: context, now: tick)
    }

    func engine() throws -> AssistantEngine {
        let resolver = IntentResolver(bank: try IntentBank.loadBundled())
        return AssistantEngine(
            resolver: resolver, taskStore: tasks, shoppingStore: shopping, noteStore: notes,
            now: { [unowned self] in self.current }, calendar: testCalendar)
    }

    func snapshots() throws -> [TaskSnapshot] { try tasks.allTasks().map(TaskSnapshot.init) }

    func task(_ title: String) throws -> TaskItem {
        try XCTUnwrap(try tasks.allTasks().first { $0.title == title })
    }
}
