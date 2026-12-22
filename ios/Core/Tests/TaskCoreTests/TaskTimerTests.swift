import XCTest
@testable import TaskCore

final class TaskTimerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 10_000)
    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func testIdleHasFullTime() {
        let timer = TaskTimer(minutes: 10)
        XCTAssertEqual(timer.phase(at: t0), .idle)
        XCTAssertEqual(timer.remaining(at: at(500)), 600)
        XCTAssertEqual(timer.remainingFraction(at: at(500)), 1)
    }

    func testRunningCountsDown() {
        var timer = TaskTimer(minutes: 10)
        timer.start(at: t0)
        XCTAssertEqual(timer.phase(at: at(1)), .running)
        XCTAssertEqual(timer.remaining(at: at(150)), 450)
        XCTAssertEqual(timer.remainingFraction(at: at(300)), 0.5, accuracy: 0.0001)
    }

    func testPauseFreezesTime() {
        var timer = TaskTimer(minutes: 10)
        timer.start(at: t0)
        timer.pause(at: at(100))
        XCTAssertEqual(timer.phase(at: at(5_000)), .paused)
        XCTAssertEqual(timer.remaining(at: at(5_000)), 500)
    }

    func testResumeContinuesFromPause() {
        var timer = TaskTimer(minutes: 10)
        timer.start(at: t0)
        timer.pause(at: at(100))
        timer.resume(at: at(1_000))
        XCTAssertEqual(timer.remaining(at: at(1_050)), 450)
        XCTAssertEqual(timer.phase(at: at(1_050)), .running)
    }

    func testMultiplePauses() {
        var timer = TaskTimer(minutes: 10)
        timer.start(at: t0)
        timer.pause(at: at(60))
        timer.resume(at: at(200))
        timer.pause(at: at(260))
        timer.resume(at: at(400))
        XCTAssertEqual(timer.remaining(at: at(430)), 600 - 60 - 60 - 30)
    }

    func testFinishesExactlyAtDuration() {
        var timer = TaskTimer(minutes: 1)
        timer.start(at: t0)
        XCTAssertEqual(timer.phase(at: at(59)), .running)
        XCTAssertEqual(timer.phase(at: at(60)), .finished)
        XCTAssertEqual(timer.remaining(at: at(60)), 0)
    }

    func testRemainingNeverNegative() {
        var timer = TaskTimer(minutes: 1)
        timer.start(at: t0)
        XCTAssertEqual(timer.remaining(at: at(10_000)), 0)
        XCTAssertEqual(timer.remainingFraction(at: at(10_000)), 0)
    }

    func testClockGoingBackwardsDoesNotAddTime() {
        var timer = TaskTimer(minutes: 10)
        timer.start(at: t0)
        XCTAssertEqual(timer.remaining(at: at(-50)), 600)
        timer.pause(at: at(-50))
        XCTAssertEqual(timer.remaining(at: at(0)), 600)
    }

    func testPauseWhenNotRunningIsIgnored() {
        var timer = TaskTimer(minutes: 10)
        timer.pause(at: at(10))
        XCTAssertEqual(timer.phase(at: at(10)), .idle)
        timer.start(at: at(20))
        timer.pause(at: at(30))
        timer.pause(at: at(500))
        XCTAssertEqual(timer.remaining(at: at(900)), 590)
    }

    func testStartTwiceDoesNotRestart() {
        var timer = TaskTimer(minutes: 10)
        timer.start(at: t0)
        timer.start(at: at(100))
        XCTAssertEqual(timer.remaining(at: at(100)), 500)
    }

    func testStartAfterFinishIsIgnoredUntilReset() {
        var timer = TaskTimer(minutes: 1)
        timer.start(at: t0)
        timer.start(at: at(100))
        XCTAssertEqual(timer.phase(at: at(100)), .finished)
        timer.reset()
        XCTAssertEqual(timer.phase(at: at(100)), .idle)
        XCTAssertEqual(timer.remaining(at: at(100)), 60)
    }

    func testResetWhileRunning() {
        var timer = TaskTimer(minutes: 5)
        timer.start(at: t0)
        timer.reset()
        XCTAssertEqual(timer.phase(at: at(10)), .idle)
        XCTAssertEqual(timer.remaining(at: at(10)), 300)
    }

    func testExtendAfterFinishWhileRunningKeepsRunning() {
        var timer = TaskTimer(minutes: 1)
        timer.start(at: t0)
        timer.extend(byMinutes: 5, at: at(70))
        XCTAssertEqual(timer.phase(at: at(70)), .running)
        XCTAssertEqual(timer.remaining(at: at(70)), 300)
        XCTAssertEqual(timer.remaining(at: at(130)), 240)
    }

    func testExtendWhilePausedStaysPaused() {
        var timer = TaskTimer(minutes: 1)
        timer.start(at: t0)
        timer.pause(at: at(30))
        timer.extend(byMinutes: 5, at: at(40))
        XCTAssertEqual(timer.phase(at: at(40)), .paused)
        XCTAssertEqual(timer.remaining(at: at(9_999)), 330)
    }

    func testExtendIgnoresNonPositive() {
        var timer = TaskTimer(minutes: 1)
        timer.extend(byMinutes: 0, at: t0)
        timer.extend(byMinutes: -3, at: t0)
        XCTAssertEqual(timer.duration, 60)
    }

    func testExtendIsCapped() {
        var timer = TaskTimer(minutes: 600)
        timer.extend(byMinutes: 100_000, at: t0)
        XCTAssertEqual(timer.duration, TaskTimer.maxDuration)
    }

    func testInitClampsMinutes() {
        XCTAssertEqual(TaskTimer(minutes: 0).duration, 60)
        XCTAssertEqual(TaskTimer(minutes: -4).duration, 60)
        XCTAssertEqual(TaskTimer(minutes: 9_999).duration, 600 * 60)
    }

    func testRemainingWholeMinutesRoundsUp() {
        var timer = TaskTimer(minutes: 2)
        timer.start(at: t0)
        XCTAssertEqual(timer.remainingWholeMinutes(at: t0), 2)
        XCTAssertEqual(timer.remainingWholeMinutes(at: at(60)), 1)
        XCTAssertEqual(timer.remainingWholeMinutes(at: at(61)), 1)
        XCTAssertEqual(timer.remainingWholeMinutes(at: at(119)), 1)
        XCTAssertEqual(timer.remainingWholeMinutes(at: at(120)), 0)
    }

    func testClockFormat() {
        XCTAssertEqual(TimerFormat.clock(0), "0:00")
        XCTAssertEqual(TimerFormat.clock(-5), "0:00")
        XCTAssertEqual(TimerFormat.clock(59), "0:59")
        XCTAssertEqual(TimerFormat.clock(60), "1:00")
        XCTAssertEqual(TimerFormat.clock(605), "10:05")
        XCTAssertEqual(TimerFormat.clock(3_599), "59:59")
        XCTAssertEqual(TimerFormat.clock(3_600), "1:00:00")
        XCTAssertEqual(TimerFormat.clock(36_000), "10:00:00")
    }

    func testClockFormatRoundsUp() {
        XCTAssertEqual(TimerFormat.clock(0.2), "0:01")
        XCTAssertEqual(TimerFormat.clock(59.1), "1:00")
    }
}
