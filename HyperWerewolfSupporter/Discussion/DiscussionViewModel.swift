import Foundation
import Combine

/// 画面の再描画に必要な時刻情報だけをまとめる。
struct DiscussionTimerDisplay: Equatable {
    let mode: DiscussionTimerMode
    let seconds: Int
    let isRunning: Bool

    /// 1時間以上の経過は時:分:秒で表示し、600秒を超える時間も読み取れるようにする。
    var text: String {
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    /// モードを短く示し、狭い横幅でも計測値を表示する。
    var shortText: String { (mode == .elapsed ? "経過 " : "残り ") + text }
}

struct DiscussionDayPickerPresentation {
    let selectingKilled: Bool
    let choices: [String]
    var title: String { selectingKilled ? "噛まれた人を選択" : "吊られた人を選択" }
    /// 実際の参加者だけが2人目になれる。先に選んだ人とGJは候補に含めない。
    func secondVictimIndices(first: Int) -> [Int] {
        guard selectingKilled, first >= 2, choices.indices.contains(first) else { return [] }
        return choices.indices.filter { $0 >= 2 && $0 != first }
    }
}

// UIKit / SwiftUI に依存しない画面状態と操作の窓口。
// 対戦データの正本は既存 GameSession、ルールは既存 Input に委譲する。
@MainActor
final class DiscussionViewModel: ObservableObject {
    private let session: GameSession
    private let timerController: DiscussionTimerController
    private var dayInput = DiscussionDayInput()

    @Published private(set) var presentation: DiscussionPresentation
    @Published private(set) var roleInput = DiscussionRoleInput()
    @Published private(set) var currentDay: Int
    @Published private(set) var dayPicker: DiscussionDayPickerPresentation? = nil
    @Published private(set) var timer = DiscussionTimerDisplay(mode: .defaultMode, seconds: 0, isRunning: false)

    /// セッションとテスト可能な時計を保持し、個人設定は画面から同期する。
    init(session: GameSession, now: @escaping () -> Date = { Date() }) {
        self.session = session
        presentation = DiscussionPresentation(session: session)
        currentDay = session.state.currentDay
        timerController = DiscussionTimerController(now: now)
        timerController.onUpdate = { [weak self] mode, seconds, running in
            guard let self = self else { return }
            let display = DiscussionTimerDisplay(mode: mode, seconds: seconds, isRunning: running)
            if self.timer != display { self.timer = display }
        }
        timerController.refresh()
    }

    func name(of id: UUID) -> String { session.name(of: id) }

    var resultsEnabled: Bool { roleInput.resultsEnabled(in: session) }

    func selectRole(_ role: Role) {
        guard dayPicker == nil, role != .none else { return }
        roleInput.selectRole(role)
    }

    func selectAction(_ action: DiscussionAction) {
        guard dayPicker == nil, roleInput.role != .none,
              action == .co || (resultsEnabled && roleInput.resultActions.contains(action)) else { return }
        roleInput.selectAction(action)
    }

    @discardableResult
    /// 選択中の操作をモデルに委譲し、変更時のみ盤面を再生成する。
    func tapSeat(_ id: UUID) -> DiscussionRoleInput.TapOutcome {
        guard dayPicker == nil else { return .ignored }
        let outcome = roleInput.tap(playerID: id, in: session)
        if outcome == .updated { refreshPresentation() }
        return outcome
    }

    /// 管理画面で選択できるCO。撤回済みも再CO・誤登録訂正の対象にする。
    func claims(for id: UUID) -> [RoleCO] { session.claims(for: id) }

    /// 指定のCOを撤回して盤面と結果表を更新する。結果は削除しない。
    @discardableResult
    func withdrawCO(playerID: UUID, role: Role) -> Bool {
        guard dayPicker == nil, session.withdrawCO(playerID: playerID, role: role) else { return false }
        refreshAfterCOChange()
        return true
    }

    /// 同じCOを再度有効にする。2役職の制約に反する場合は変更しない。
    @discardableResult
    func reactivateCO(playerID: UUID, role: Role) -> Bool {
        guard dayPicker == nil,
              session.claims(for: playerID).contains(where: { $0.role == role && !$0.isActive }),
              session.recordCO(playerID: playerID, role: role) else { return false }
        refreshAfterCOChange()
        return true
    }

    /// 確認済みの誤登録削除をモデルへ委譲し、その役職の結果だけを消す。
    @discardableResult
    func deleteCO(playerID: UUID, role: Role) -> Bool {
        guard dayPicker == nil, session.deleteCO(playerID: playerID, role: role) else { return false }
        refreshAfterCOChange()
        return true
    }

    /// 最後の有効COが消えた場合に判定入力をCOモードへ戻し、表示と操作可否を同期する。
    private func refreshAfterCOChange() {
        if roleInput.action != .co && !resultsEnabled && roleInput.role != .none {
            roleInput.selectAction(.co)
        }
        refreshPresentation()
    }

    func canDrag(from id: UUID) -> Bool {
        dayPicker == nil && roleInput.canStartFortune(from: id, in: session)
    }

    @discardableResult
    func dropFortune(from: UUID, to: UUID) -> Bool {
        guard canDrag(from: from),
              roleInput.recordFortune(from: from, to: to, in: session) else { return false }
        refreshPresentation()
        return true
    }

    /// 生存者がいる場合のみ、最新日の次の1日を入力候補に含める。
    var lastSelectableDay: Int {
        session.latestDay + (session.state.players.contains { $0.isAlive } ? 1 : 0)
    }

    /// 過去日・最新日の選択と翌日への入力を区別し、確定前は表示日を変更しない。
    func requestDay(_ day: Int) {
        guard dayPicker == nil else { return }
        switch dayInput.request(day: day, in: session) {
        case .selected: currentDay = session.state.currentDay
        case .showPicker: publishDayPicker()
        case .ignored: break
        }
    }

    /// 吊りは1欄、噛みは追加の有無に応じて1欄または2欄で確定する。
    func finishDayPicker(_ rows: [Int]) {
        guard let picker = dayPicker,
              rows.count == 1 || (picker.selectingKilled && rows.count == 2) else { return }
        switch dayInput.finish(selection: rows, in: session) {
        case .showKilledPicker: publishDayPicker()
        case .advanced:
            refreshPresentation()
            currentDay = session.state.currentDay
            dayPicker = nil
        case .cancelled: dayPicker = nil
        }
    }

    func cancelDayPicker() {
        dayInput.cancel()
        dayPicker = nil
    }

    private func publishDayPicker() {
        dayPicker = DiscussionDayPickerPresentation(
            selectingKilled: dayInput.selectingKilled,
            choices: dayInput.choices.map { dayInput.title(for: $0, in: session) }
        )
    }

    private func refreshPresentation() {
        presentation = DiscussionPresentation(session: session)
    }

    /// 計測の開始と一時停止を切り替える。
    func toggleTimer() { timerController.toggle() }
    /// 現在の計測をリセットする。対戦・モード設定には触れない。
    func stopTimer() { timerController.stop() }
    /// 保存済みの表示モードを同期する。日付と役職の入力状態には触れない。
    func setTimerMode(_ mode: DiscussionTimerMode) { timerController.setMode(mode) }
    /// カウントダウンだけの残り時間調整をタイマーに委譲する。
    func setRemainingSeconds(_ seconds: Int) { timerController.setRemainingSeconds(seconds) }
    /// 可視状態への復帰で実時刻を反映する。
    func resumeDisplayUpdates() { timerController.resumeDisplayUpdates() }
    /// 画面の表示更新だけを休止する。
    func suspendDisplayUpdates() { timerController.suspendDisplayUpdates() }

    /// 終了時は計測と表示更新を停止し、未確定の日付入力を破棄する。
    func endGame() {
        timerController.stop()
        timerController.suspendDisplayUpdates()
        cancelDayPicker()
    }
}
