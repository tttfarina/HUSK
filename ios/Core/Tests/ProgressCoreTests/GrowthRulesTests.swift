import XCTest
@testable import ProgressCore

final class GrowthRulesTests: XCTestCase {
    func testThereAreEightStagesAndEightThresholds() {
        XCTAssertEqual(GrowthStage.allCases.count, 8)
        XCTAssertEqual(GrowthRules.stageThresholds.count, 8)
        XCTAssertEqual(GrowthRules.stageThresholds.first, 0)
    }

    func testThresholdsStrictlyIncrease() {
        let values = GrowthRules.stageThresholds
        for index in 1..<values.count { XCTAssertGreaterThan(values[index], values[index - 1]) }
    }

    func testEachStageStartsExactlyAtItsThreshold() {
        for stage in GrowthStage.allCases {
            let threshold = GrowthRules.stageThresholds[stage.rawValue]
            XCTAssertEqual(GrowthRules.stage(forEnergy: threshold), stage, "at \(threshold)")
            if threshold > 0 {
                XCTAssertEqual(GrowthRules.stage(forEnergy: threshold - 1), GrowthStage(rawValue: stage.rawValue - 1), "below \(threshold)")
            }
        }
    }

    func testStageIsLastForHugeEnergy() {
        XCTAssertEqual(GrowthRules.stage(forEnergy: 10_000_000), .fullBloom)
    }

    func testNegativeEnergyIsTheSeed() {
        XCTAssertEqual(GrowthRules.stage(forEnergy: -5), .seed)
    }

    func testFirstActiveDayAlreadyShowsAGermination() {
        XCTAssertGreaterThanOrEqual(GrowthRules.energyPerActiveDay, GrowthRules.stageThresholds[1])
    }

    func testProgressToNextStage() {
        let start = GrowthRules.progress(energy: 0)
        XCTAssertEqual(start.stage, .seed)
        XCTAssertEqual(start.next, .sprout)
        XCTAssertEqual(start.fraction, 0, accuracy: 0.0001)
        XCTAssertEqual(start.energyToNext, 10)
        XCTAssertEqual(start.activeDaysToNext, 1)

        // Halfway between 10 (sprout) and 30 (shoot).
        let middle = GrowthRules.progress(energy: 20)
        XCTAssertEqual(middle.stage, .sprout)
        XCTAssertEqual(middle.fraction, 0.5, accuracy: 0.0001)
        XCTAssertEqual(middle.energyToNext, 10)
        XCTAssertEqual(GrowthRules.progress(energy: 11).activeDaysToNext, 2)
    }

    func testProgressOnTheLastStageIsFull() {
        let last = GrowthRules.progress(energy: 300)
        XCTAssertEqual(last.stage, .fullBloom)
        XCTAssertNil(last.next)
        XCTAssertNil(last.energyToNext)
        XCTAssertNil(last.activeDaysToNext)
        XCTAssertEqual(last.fraction, 1)
    }

    func testAStageAlreadyReachedIsNeverGivenBack() {
        // Energy says "sprout" but the person had reached "shrub": the stage stays.
        let progress = GrowthRules.progress(energy: 10, stage: .shrub)
        XCTAssertEqual(progress.stage, .shrub)
        XCTAssertEqual(progress.next, .fullBloom)
        XCTAssertGreaterThanOrEqual(progress.fraction, 0)
        XCTAssertLessThanOrEqual(progress.fraction, 1)
    }

    func testCosmeticsComeOnlyAfterTheLastStage() {
        XCTAssertTrue(GrowthRules.cosmetics(forEnergy: 299).isEmpty)
        XCTAssertTrue(GrowthRules.cosmetics(forEnergy: 300).isEmpty)
        XCTAssertEqual(GrowthRules.cosmetics(forEnergy: 300 + GrowthRules.cosmeticStep), [.butterfly])
        XCTAssertEqual(GrowthRules.cosmetics(forEnergy: 300 + 2 * GrowthRules.cosmeticStep), [.butterfly, .fruit])
        XCTAssertEqual(GrowthRules.cosmetics(forEnergy: 10_000_000).count, GrowthCosmetic.allCases.count)
    }

    func testThreeElementsToChooseFrom() {
        XCTAssertEqual(Set(GrowingElement.allCases.map(\.rawValue)), ["sprout", "tree", "garden"])
    }
}
