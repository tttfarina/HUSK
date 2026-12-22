import XCTest
import SwiftData
import TaskCore
@testable import AdaptationCore

@MainActor
final class DurationHistoryStoreTests: XCTestCase {
    func testARecordKeepsWhatWasMeasured() throws {
        let stores = try Stores()
        let id = UUID()
        let record = try stores.history.record(taskID: id, category: .work, estimatedMinutes: 30, actualMinutes: 45)
        XCTAssertEqual(record.taskID, id)
        XCTAssertEqual(record.categoryRaw, "work")
        XCTAssertEqual(record.estimatedMinutes, 30)
        XCTAssertEqual(record.actualMinutes, 45)
        XCTAssertNil(record.feeling, "the question is optional")
        XCTAssertEqual(try stores.history.count(), 1)
    }

    func testInvalidDurationsAreRefusedAndNothingIsKept() throws {
        let stores = try Stores()
        for (estimated, actual) in [(0, 10), (10, 0), (601, 10), (10, 24 * 60 + 1), (-5, 10)] {
            XCTAssertThrowsError(
                try stores.history.record(taskID: nil, category: .other, estimatedMinutes: estimated, actualMinutes: actual)
            ) { XCTAssertEqual($0 as? AdaptationError, .invalidDuration) }
        }
        XCTAssertEqual(try stores.history.count(), 0)
    }

    func testTheFeelingIsKeptAndCanBeCleared() throws {
        let stores = try Stores()
        let record = try stores.history.record(taskID: nil, category: .other, estimatedMinutes: 30, actualMinutes: 30)
        for feeling in TaskFeeling.allCases {
            try stores.history.setFeeling(record, feeling)
            XCTAssertEqual(try XCTUnwrap(try stores.history.record(id: record.id)).feeling, feeling)
        }
        try stores.history.setFeeling(record, nil)
        XCTAssertNil(record.feeling)
    }

    func testNothingIsProposedBeforeThreeObservationsThenOneIs() throws {
        let stores = try Stores()
        for _ in 0..<2 {
            try stores.history.record(taskID: nil, category: .housework, estimatedMinutes: 30, actualMinutes: 45)
        }
        XCTAssertNil(stores.history.proposal(for: .housework, estimatedMinutes: 30))
        try stores.history.record(taskID: nil, category: .housework, estimatedMinutes: 30, actualMinutes: 45)
        let proposal = try XCTUnwrap(stores.history.proposal(for: .housework, estimatedMinutes: 30))
        XCTAssertEqual(proposal.minutes, 45)
        // It applies to a task of another estimate too: the ratio is what is learned.
        XCTAssertEqual(stores.history.proposal(for: .housework, estimatedMinutes: 20)?.minutes, 30)
    }

    func testEachKindOfTaskLearnsAlone() throws {
        let stores = try Stores()
        for _ in 0..<3 {
            try stores.history.record(taskID: nil, category: .work, estimatedMinutes: 30, actualMinutes: 60)
        }
        XCTAssertNotNil(stores.history.proposal(for: .work, estimatedMinutes: 30))
        XCTAssertNil(stores.history.proposal(for: .shopping, estimatedMinutes: 30))
        XCTAssertEqual(try stores.history.observations(for: .work).count, 3)
        XCTAssertTrue(try stores.history.observations(for: .other).isEmpty)
    }

    func testTheNewestObservationsComeLast() throws {
        let stores = try Stores()
        try stores.history.record(taskID: nil, category: .other, estimatedMinutes: 10, actualMinutes: 11)
        try stores.history.record(taskID: nil, category: .other, estimatedMinutes: 10, actualMinutes: 22)
        let list = try stores.history.observations(for: .other)
        XCTAssertEqual(list.map(\.actualMinutes), [11, 22])
    }

    func testClearingErasesTheHistoryAndOnlyTheHistory() throws {
        let stores = try Stores()
        let task = try stores.tasks.createOrganized(title: "Keep me", domain: .other)
        for _ in 0..<4 {
            try stores.history.record(taskID: task.id, category: .other, estimatedMinutes: 20, actualMinutes: 30)
        }
        try stores.history.clearAll()
        XCTAssertEqual(try stores.history.count(), 0)
        XCTAssertNil(stores.history.proposal(for: .other, estimatedMinutes: 20))
        XCTAssertEqual(try stores.tasks.allTasks().map(\.title), ["Keep me"])
        // And it learns again from zero.
        try stores.history.record(taskID: nil, category: .other, estimatedMinutes: 20, actualMinutes: 30)
        XCTAssertEqual(try stores.history.count(), 1)
    }
}
