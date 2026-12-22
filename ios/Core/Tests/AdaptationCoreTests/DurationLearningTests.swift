import XCTest
@testable import AdaptationCore

final class DurationLearningTests: XCTestCase {
    private func observations(_ pairs: [(Int, Int)]) -> [DurationObservation] {
        pairs.map { DurationObservation(estimatedMinutes: $0.0, actualMinutes: $0.1) }
    }

    // MARK: Ratios

    func testTheRatioIsAnIntegerInThousandths() {
        XCTAssertEqual(DurationLearning.ratioMilli(DurationObservation(estimatedMinutes: 30, actualMinutes: 45)), 1500)
        XCTAssertEqual(DurationLearning.ratioMilli(DurationObservation(estimatedMinutes: 20, actualMinutes: 10)), 500)
        XCTAssertEqual(DurationLearning.ratioMilli(DurationObservation(estimatedMinutes: 7, actualMinutes: 10)), 1429)
        XCTAssertEqual(DurationLearning.ratioMilli(DurationObservation(estimatedMinutes: 0, actualMinutes: 3)), 3000,
                       "a zero estimate never divides by zero")
    }

    // MARK: Fewer than 3 observations = nothing

    func testNothingIsLearnedFromFewerThanThreeObservations() {
        XCTAssertNil(DurationLearning.learnedRatioMilli([]))
        XCTAssertNil(DurationLearning.learnedRatioMilli(observations([(30, 45)])))
        XCTAssertNil(DurationLearning.learnedRatioMilli(observations([(30, 45), (30, 45)])))
        XCTAssertEqual(DurationLearning.learnedRatioMilli(observations([(30, 45), (30, 45), (30, 45)])), 1500)
        XCTAssertNil(DurationLearning.proposal(forEstimated: 30, observations: observations([(30, 45), (30, 45)])))
    }

    // MARK: An atypical point is ignored

    func testAnAtypicalPointIsIgnored() {
        // Three ratios of 1.0 and one of 3.0: the 3.0 does not count, the median stays 1.0.
        let list = observations([(30, 30), (30, 30), (30, 30), (30, 90)])
        XCTAssertEqual(DurationLearning.keptRatios(list), [1000, 1000, 1000])
        XCTAssertEqual(DurationLearning.learnedRatioMilli(list), 1000)
    }

    func testAnAtypicalPointDoesNotCountTowardsTheMinimum() {
        // Two usable ratios and one atypical: still nothing to learn.
        let list = observations([(30, 30), (30, 30), (30, 90)])
        XCTAssertEqual(DurationLearning.keptRatios(list), [1000, 1000])
        XCTAssertNil(DurationLearning.learnedRatioMilli(list))
    }

    func testARegularHistoryKeepsASmallGap() {
        // 1.0, 1.0, 1.1: the 0.1 gap is within the floor of the spread, so it stays.
        let list = observations([(100, 100), (100, 100), (100, 110)])
        XCTAssertEqual(DurationLearning.keptRatios(list).count, 3)
        XCTAssertEqual(DurationLearning.learnedRatioMilli(list), 1000)
    }

    func testTheMedianOfAnEvenCountIsTheMeanOfTheMiddleValues() {
        let list = observations([(100, 100), (100, 110), (100, 120), (100, 130)])
        XCTAssertEqual(DurationLearning.learnedRatioMilli(list), 1150)
    }

    // MARK: Bounds

    func testTheRatioIsBoundedBetweenHalfAndThree() {
        XCTAssertEqual(DurationLearning.learnedRatioMilli(observations([(10, 40), (10, 40), (10, 40)])), 3000)
        XCTAssertEqual(DurationLearning.learnedRatioMilli(observations([(100, 30), (100, 30), (100, 30)])), 500)
    }

    func testOnlyTheMostRecentObservationsCount() {
        // 5 old ratios of 3.0 then 20 recent ratios of 1.0 (oldest first): only the recent ones are read.
        var pairs = Array(repeating: (10, 30), count: 5)
        pairs += Array(repeating: (10, 10), count: AdaptationLimits.maxObservations)
        XCTAssertEqual(DurationLearning.keptRatios(observations(pairs)).count, AdaptationLimits.maxObservations)
        XCTAssertEqual(DurationLearning.learnedRatioMilli(observations(pairs)), 1000)
    }

    // MARK: Proposal

    func testTheSuggestedDurationIsRoundedToFiveMinutes() {
        XCTAssertEqual(DurationLearning.suggestedMinutes(forEstimated: 30, ratioMilli: 1500), 45)
        XCTAssertEqual(DurationLearning.suggestedMinutes(forEstimated: 20, ratioMilli: 1250), 25)
        XCTAssertEqual(DurationLearning.suggestedMinutes(forEstimated: 8, ratioMilli: 1500), 10)
        XCTAssertEqual(DurationLearning.suggestedMinutes(forEstimated: 6, ratioMilli: 1500), 9, "under 10 minutes: not rounded")
        XCTAssertEqual(DurationLearning.suggestedMinutes(forEstimated: 1, ratioMilli: 500), 1)
        XCTAssertEqual(DurationLearning.suggestedMinutes(forEstimated: 600, ratioMilli: 3000), 600, "never above the maximum")
    }

    func testAProposalNeedsARealGap() throws {
        let slower = observations(Array(repeating: (30, 45), count: 3))
        let proposal = try XCTUnwrap(DurationLearning.proposal(forEstimated: 30, observations: slower))
        XCTAssertEqual(proposal.minutes, 45)
        XCTAssertEqual(proposal.ratioMilli, 1500)

        // 30 -> 32 minutes: rounds back to 30, nothing to say.
        let close = observations(Array(repeating: (30, 32), count: 3))
        XCTAssertNil(DurationLearning.proposal(forEstimated: 30, observations: close))

        // 120 -> 130: 10 minutes but under 20 % of the estimate.
        let small = observations(Array(repeating: (120, 132), count: 3))
        XCTAssertNil(DurationLearning.proposal(forEstimated: 120, observations: small))
    }

    func testTheSamePointsGiveTheSameAnswer() {
        let list = observations([(30, 40), (30, 50), (30, 45), (30, 44), (30, 46)])
        let first = DurationLearning.proposal(forEstimated: 30, observations: list)
        for _ in 0..<3 { XCTAssertEqual(DurationLearning.proposal(forEstimated: 30, observations: list), first) }
    }
}
