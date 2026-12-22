import XCTest
import TaskCore
@testable import PrioritizationCore

final class PriorityLevelTests: XCTestCase {
    func testEveryClassifiedQuadrantHasExactlyOneLevel() {
        for quadrant in PriorityQuadrant.classified {
            let owners = PriorityLevel.allCases.filter { $0.quadrants.contains(quadrant) }
            XCTAssertEqual(owners.count, 1, "\(quadrant)")
            XCTAssertEqual(PriorityLevel(quadrant: quadrant), owners.first)
        }
    }

    func testUnclassifiedHasNoLevel() {
        XCTAssertNil(PriorityLevel(quadrant: .unclassified))
        XCTAssertFalse(PriorityLevel.allCases.contains { $0.quadrants.contains(.unclassified) })
    }

    func testMappingIsHighMediumLow() {
        XCTAssertEqual(PriorityLevel(quadrant: .now), .high)
        XCTAssertEqual(PriorityLevel(quadrant: .plan), .medium)
        XCTAssertEqual(PriorityLevel(quadrant: .quick), .medium)
        XCTAssertEqual(PriorityLevel(quadrant: .later), .low)
    }

    func testDisplayOrderCoversAllLevels() {
        XCTAssertEqual(PriorityLevel.displayOrder, [.high, .medium, .low])
    }

    func testDefaultQuadrantBelongsToItsLevel() {
        for level in PriorityLevel.allCases {
            XCTAssertTrue(level.quadrants.contains(level.defaultQuadrant))
        }
    }
}
