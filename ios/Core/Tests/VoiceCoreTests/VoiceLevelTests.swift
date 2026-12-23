import XCTest
@testable import VoiceCore

final class VoiceLevelTests: XCTestCase {
    func testSilenceAndInvalidValuesAreZero() {
        for rms: Float in [0, -1, .nan, .infinity, 0.000_1] {
            XCTAssertEqual(VoiceLevelMeter.normalized(rms: rms), 0)
        }
    }

    func testLouderIsHigherAndNeverAboveOne() {
        let quiet = VoiceLevelMeter.normalized(rms: 0.01)
        let loud = VoiceLevelMeter.normalized(rms: 0.08)
        XCTAssertGreaterThan(quiet, 0)
        XCTAssertGreaterThan(loud, quiet)
        XCTAssertEqual(VoiceLevelMeter.normalized(rms: 1), 1)
    }

    func testRisesFasterThanItFalls() {
        var meter = VoiceLevelMeter()
        let risen = meter.add(1)
        let fallen = meter.add(0)
        XCTAssertGreaterThan(risen, 0.5)
        XCTAssertGreaterThan(fallen, risen / 2)
        XCTAssertLessThan(fallen, risen)
    }

    func testStaysInBounds() {
        var meter = VoiceLevelMeter()
        for value in [5, -3, .nan, .infinity, 1, 1, 1, 1] as [Double] { meter.add(value) }
        XCTAssertLessThanOrEqual(meter.level, 1)
        for _ in 0..<100 { meter.add(0) }
        XCTAssertEqual(meter.level, 0, accuracy: 0.001)
    }
}
