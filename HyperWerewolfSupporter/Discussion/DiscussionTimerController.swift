import Foundation

/// タイマーの経過時間管理とUI更新通知。UIKitに依存せず、時刻を注入して検証できる。
final class DiscussionTimerController {
    private var state: DiscussionTimerState
    private var displayTimer: Timer?
    private var displayActive = false
    private let now: () -> Date

    // 呼び出しはメインスレッド上。画面は表示に必要な値だけを受け取る。
    var onUpdate: ((DiscussionTimerMode, Int, Bool) -> Void)?

    /// 対戦ごとの計測状態と時計を初期化する。保存されるのは画面側のモード設定だけ。
    init(mode: DiscussionTimerMode = .defaultMode, now: @escaping () -> Date = { Date() }) {
        state = DiscussionTimerState(mode: mode)
        self.now = now
    }

    /// 現在時刻で表示を更新する。バックグラウンドからの復帰時も同じ経路を使う。
    func refresh() {
        refresh(at: now())
    }

    /// 期限を確定してから表示値を通知する。Timerは稼働中かつ可視のときだけ保持する。
    private func refresh(at time: Date) {
        state.expireIfNeeded(at: time)
        onUpdate?(state.mode, state.displayedSeconds(at: time), state.isRunning)

        guard displayActive, state.isRunning else {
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

    /// 開始と一時停止を切り替える。未表示中に期限へ達した場合も先に確定する。
    func toggle() {
        let time = now()
        state.expireIfNeeded(at: time)
        if state.isRunning {
            state.pause(at: time)
        } else {
            state.start(at: time)
        }
        refresh(at: time)
    }

    /// 現在の対戦の計測をリセットし、表示更新タイマーも停止する。
    func stop() {
        state.stop()
        refresh()
    }

    /// 表示形式だけを切り替え、共通の経過時間を保持する。
    func setMode(_ mode: DiscussionTimerMode) {
        let time = now()
        state.setMode(mode, at: time)
        refresh(at: time)
    }

    /// カウントダウンの残り時間を調整する。時刻を一度だけ取得して期限計算と表示を揃える。
    func setRemainingSeconds(_ seconds: Int) {
        let time = now()
        state.setRemainingSeconds(seconds, at: time)
        refresh(at: time)
    }

    /// 画面復帰時、実時刻から再計算し必要なら表示タイマーを再開する。
    func resumeDisplayUpdates() {
        displayActive = true
        refresh()
    }

    /// 計測状態は保持したまま画面更新だけを止め、バックグラウンドの経過を失わない。
    func suspendDisplayUpdates() {
        displayActive = false
        invalidateDisplayTimer()
    }

    /// 同じ表示タイマーが重複して残らないように解放する。
    private func invalidateDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    /// 画面が破棄された場合はRunLoopにタイマーを残さない。
    deinit { displayTimer?.invalidate() }
}
