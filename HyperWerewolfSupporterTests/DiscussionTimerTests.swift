import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionTimerTests: XCTestCase {
    func testCountdownDeadlinePauseResumeAndLastSecond() {
        let start = Date(timeIntervalSince1970: 1_000)
        func time(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var timer = DiscussionCountdown(seconds: 240)
        XCTAssertEqual(timer.remainingSeconds(at: start), 240)
        XCTAssertFalse(timer.isRunning)
        timer.start(at: start)
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(30)), 210)
        timer.start(at: time(50))
        XCTAssertEqual(timer.remainingSeconds(at: time(50)), 190)
        timer.pause(at: time(100.25))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(180)), 140)
        timer.start(at: time(200))
        XCTAssertEqual(timer.remainingSeconds(at: time(339)), 1)
        timer.pause(at: time(339))
        XCTAssertEqual(timer.remainingSeconds(at: time(500)), 1)
        timer.start(at: time(500))
        timer.expireIfNeeded(at: time(500.5))
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(500.5)), 1)
        timer.expireIfNeeded(at: time(501))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(501)), 0)
        timer.start(at: time(502))
        XCTAssertFalse(timer.isRunning)
    }

    func testSetRemainingSecondsClampsAndUpdatesDeadline() {
        let start = Date(timeIntervalSince1970: 1_000)
        func time(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var timer = DiscussionCountdown(seconds: 60)
        XCTAssertFalse(timer.isRunning)
        timer.start(at: start)
        timer.setRemainingSeconds(90, at: time(10))
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(40)), 60)
        timer.setRemainingSeconds(0, at: time(46))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(47)), 0)
        timer.setRemainingSeconds(999, at: time(48))
        XCTAssertEqual(timer.remainingSeconds(at: time(49)), 600)
        timer.start(at: time(50))
        timer.stop()
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: time(51)), 0)
        timer.setRemainingSeconds(-3, at: time(52))
        XCTAssertEqual(timer.remainingSeconds(at: time(52)), 0)
    }

    func testControllerResumesUsingInjectedClockAndStopsAtDeadline() async {
        await MainActor.run {
            var now = Date(timeIntervalSince1970: 1_000)
            let timer = DiscussionTimerController(now: { now })
            defer { timer.suspendDisplayUpdates() }
            var seconds = -1
            var running = false
            timer.onUpdate = { remaining, active in seconds = remaining; running = active }
            timer.refresh()
            XCTAssertEqual(seconds, 240)
            XCTAssertFalse(running)
            timer.toggle()
            XCTAssertTrue(running)
            timer.suspendDisplayUpdates()
            now = now.addingTimeInterval(30)
            timer.resumeDisplayUpdates()
            XCTAssertEqual(seconds, 210)
            XCTAssertTrue(running)
            timer.suspendDisplayUpdates()
            now = now.addingTimeInterval(220)
            timer.resumeDisplayUpdates()
            XCTAssertEqual(seconds, 0)
            XCTAssertFalse(running)
            timer.setRemainingSeconds(60)
            XCTAssertEqual(seconds, 60)
            timer.toggle()
            now = now.addingTimeInterval(5)
            timer.toggle()
            XCTAssertEqual(seconds, 55)
            XCTAssertFalse(running)
            timer.stop()
            XCTAssertEqual(seconds, 0)
            XCTAssertFalse(running)
        }
    }
}
