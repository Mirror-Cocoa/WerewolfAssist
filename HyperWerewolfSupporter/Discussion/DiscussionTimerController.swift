import Foundation

// タイマーの経過時間管理と UI 更新通知。UIKit に依存しない。
final class DiscussionTimerController {
    private var countdown = DiscussionCountdown()
    private var displayTimer: Timer?
    private var displayActive = false
    private let now: () -> Date

    // 呼び出しはメインスレッド上。画面は値を表示するだけ。
    var onUpdate: ((Int, Bool) -> Void)?

    init(now: @escaping () -> Date = { Date() }) {
        self.now = now
    }

    func refresh() {
        refresh(at: now())
    }

    private func refresh(at time: Date) {
        countdown.expireIfNeeded(at: time)
        onUpdate?(countdown.remainingSeconds(at: time), countdown.isRunning)

        guard displayActive, countdown.isRunning else {
            invalidateDisplayTimer()
            return
        }
        guard displayTimer == nil else { return }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        displayTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func toggle() {
        let time = now()
        countdown.expireIfNeeded(at: time)
        if countdown.isRunning {
            countdown.pause(at: time)
        } else {
            countdown.start(at: time)
        }
        refresh(at: time)
    }

    func stop() {
        countdown.stop()
        refresh()
    }

    func setRemainingSeconds(_ seconds: Int) {
        let time = now()
        countdown.setRemainingSeconds(seconds, at: time)
        refresh(at: time)
    }

    func resumeDisplayUpdates() {
        displayActive = true
        refresh()
    }

    func suspendDisplayUpdates() {
        // 予定時刻は保持し、画面更新だけを停止する。
        displayActive = false
        invalidateDisplayTimer()
    }

    private func invalidateDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    deinit { displayTimer?.invalidate() }
}
