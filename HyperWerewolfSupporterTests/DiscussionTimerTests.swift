import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionTimerTests: XCTestCase {
    /// 旧カウントダウンの一時停止・再開・端数処理を共通タイマーでも維持する。
    func testCountdownDeadlinePauseResumeAndLastSecond() {
        let start = Date(timeIntervalSince1970: 1_000)
        /// 実時間を進めずに期限境界を再現する。
        func time(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var timer = DiscussionTimerState(mode: .countdown, seconds: 240)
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

    /// 残り時間変更だけが600秒に制限され、0秒停止と負数の補正を維持する。
    func testSetRemainingSecondsClampsAndUpdatesDeadline() {
        let start = Date(timeIntervalSince1970: 1_000)
        /// 実時間を進めずに期限境界を再現する。
        func time(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var timer = DiscussionTimerState(mode: .countdown, seconds: 60)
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

    /// 従来の期限方式と同様、背景復帰時の期限切れ・秒指定・再開を確認する。
    func testControllerResumesUsingInjectedClockAndStopsAtDeadline() async {
        await MainActor.run {
            var now = Date(timeIntervalSince1970: 1_000)
            let timer = DiscussionTimerController(mode: .countdown, now: { now })
            defer { timer.suspendDisplayUpdates() }
            var seconds = -1
            var running = false
            timer.onUpdate = { _, remaining, active in seconds = remaining; running = active }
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

    /// 経過時間は既定0秒、600秒を超えても継続し、小数秒は一時停止中も保持する。
    func testElapsedDefaultLongDurationPauseAndReset() {
        let start = Date(timeIntervalSince1970: 0)
        var timer = DiscussionTimerState()
        XCTAssertEqual(timer.mode, .elapsed)
        XCTAssertEqual(timer.displayedSeconds(at: start), 0)
        timer.start(at: start)
        timer.pause(at: start.addingTimeInterval(3600.75))
        XCTAssertEqual(timer.elapsedSeconds(at: start.addingTimeInterval(4000)), 3600)
        XCTAssertFalse(timer.isRunning)
        timer.start(at: start.addingTimeInterval(4000))
        XCTAssertEqual(timer.elapsedSeconds(at: start.addingTimeInterval(4000.5)), 3601)
        timer.expireIfNeeded(at: start.addingTimeInterval(5000))
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(5000.5)), 4601)
        timer.stop()
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(6000)), 0)
        XCTAssertFalse(timer.isRunning)
    }

    /// モード変更と残り時間調整でも計測済みの時間を失わず、稼働・一時停止状態を維持する。
    func testModeSwitchAndRemainingAdjustmentPreserveElapsed() {
        let start = Date(timeIntervalSince1970: 0)
        var timer = DiscussionTimerState()
        timer.start(at: start)
        timer.setMode(.countdown, at: start.addingTimeInterval(30.5))
        XCTAssertTrue(timer.isRunning)
        XCTAssertEqual(timer.remainingSeconds(at: start.addingTimeInterval(30.5)), 210)
        timer.setRemainingSeconds(90, at: start.addingTimeInterval(40.5))
        XCTAssertEqual(timer.remainingSeconds(at: start.addingTimeInterval(40.5)), 90)
        timer.setMode(.elapsed, at: start.addingTimeInterval(50.5))
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(50.5)), 50)
        XCTAssertTrue(timer.isRunning)
        timer.pause(at: start.addingTimeInterval(60.5))
        timer.setMode(.countdown, at: start.addingTimeInterval(100))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(100)), 70)
        timer.setMode(.elapsed, at: start.addingTimeInterval(150))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(150)), 60)
    }

    /// 期限を超えた後のモード変更でも経過時間を減らさず、0秒からの誤開始を防ぐ。
    func testExpiredCountdownAndOverLimitSwitch() {
        let start = Date(timeIntervalSince1970: 0)
        var timer = DiscussionTimerState(mode: .countdown, seconds: 60)
        timer.start(at: start)
        timer.setMode(.elapsed, at: start.addingTimeInterval(120))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.elapsedSeconds(at: start.addingTimeInterval(120)), 60)
        timer.start(at: start.addingTimeInterval(120))
        timer.setMode(.countdown, at: start.addingTimeInterval(200))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(200)), 0)
        timer.start(at: start.addingTimeInterval(220))
        XCTAssertFalse(timer.isRunning)
        timer.setMode(.elapsed, at: start.addingTimeInterval(240))
        XCTAssertEqual(timer.displayedSeconds(at: start.addingTimeInterval(240)), 140)
    }

    /// 時:分:秒表示への境界と日本語ラベルを検証する。
    func testTimerDisplayFormatting() {
        XCTAssertEqual(DiscussionTimerDisplay(mode: .elapsed, seconds: 3599, isRunning: true).shortText, "経過 59:59")
        XCTAssertEqual(DiscussionTimerDisplay(mode: .elapsed, seconds: 3601, isRunning: false).text, "1:00:01")
        XCTAssertEqual(DiscussionTimerDisplay(mode: .countdown, seconds: 240, isRunning: false).shortText, "残り 04:00")
    }
}
