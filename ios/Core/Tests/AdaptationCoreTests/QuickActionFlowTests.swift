import XCTest
import IntentCore
@testable import AdaptationCore

final class QuickActionFlowTests: XCTestCase {
    func testTiredHasNoQuestion() {
        let flow = QuickActionFlow(kind: .tired)
        XCTAssertEqual(flow.step, .ready(.tired))
        XCTAssertEqual(flow.request, .tired)
        XCTAssertNil(flow.questionMessageID)
    }

    func testShortOnTimeAsksHowMuchTimeIsLeft() {
        var flow = QuickActionFlow(kind: .shortOnTime)
        XCTAssertEqual(flow.step, .askTimeLeft)
        XCTAssertEqual(flow.questionMessageID, AdaptationMessage.askTimeLeft)
        XCTAssertNil(flow.request)
        flow.chooseTimeLeft(120)
        XCTAssertEqual(flow.request, .shortOnTime(availableMinutes: 120))
    }

    func testTheClosedChoicesAreOneTwoThreeHoursOrTheRestOfTheDay() {
        XCTAssertEqual(QuickActionFlow.timeLeftChoices.count, 4)
        for choice in QuickActionFlow.timeLeftChoices {
            var flow = QuickActionFlow(kind: .shortOnTime)
            flow.chooseTimeLeft(choice)
            XCTAssertEqual(flow.request, .shortOnTime(availableMinutes: choice))
        }
        XCTAssertEqual(QuickActionFlow.timeLeftChoices.compactMap { $0 }, [60, 120, 180])
    }

    func testAnAnswerOutsideTheClosedListIsIgnored() {
        var flow = QuickActionFlow(kind: .shortOnTime)
        flow.chooseTimeLeft(45)
        XCTAssertEqual(flow.step, .askTimeLeft)

        var other = QuickActionFlow(kind: .unexpected)
        other.chooseDuration(45)
        XCTAssertEqual(other.step, .askDuration)
        other.chooseStart(.now)
        XCTAssertEqual(other.step, .askDuration, "the start is only asked after the duration")
    }

    func testSomethingCameUpAsksTheDurationThenTheStart() {
        var flow = QuickActionFlow(kind: .unexpected)
        XCTAssertEqual(flow.step, .askDuration)
        XCTAssertEqual(flow.questionMessageID, AdaptationMessage.askDuration)
        flow.chooseDuration(60)
        XCTAssertEqual(flow.step, .askStart(minutes: 60))
        XCTAssertEqual(flow.questionMessageID, AdaptationMessage.askStart)
        flow.chooseStart(.later)
        XCTAssertEqual(flow.request, .unexpected(minutes: 60, start: .later))
        XCTAssertEqual(QuickActionFlow.unexpectedDurations, [30, 60, 120])
    }

    func testADurationReadInTheSentenceSkipsTheQuestion() {
        XCTAssertEqual(
            QuickActionFlow(kind: .shortOnTime, minutes: 90).request, .shortOnTime(availableMinutes: 90))
        XCTAssertEqual(QuickActionFlow(kind: .shortOnTime, minutes: 5).step, .askTimeLeft, "too short to be a time left")
        XCTAssertEqual(QuickActionFlow(kind: .unexpected, minutes: 45).step, .askStart(minutes: 45))
        XCTAssertEqual(QuickActionFlow(kind: .unexpected, minutes: 2).step, .askDuration)
        XCTAssertEqual(QuickActionFlow(kind: .tired, minutes: 30).step, .ready(.tired))
    }

    func testLabelKeysExistForEveryChoice() {
        XCTAssertEqual(QuickActionFlow.durationLabelKey(nil), "adaptation.duration.restOfDay")
        XCTAssertEqual(QuickActionFlow.durationLabelKey(60), "adaptation.duration.60")
        XCTAssertEqual(QuickActionFlow.startLabelKey(.now), "adaptation.start.now")
        XCTAssertEqual(QuickActionFlow.startLabelKey(.later), "adaptation.start.later")
    }
}
