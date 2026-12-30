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

// UIKit / SwiftUI に依存しない画面状態と操作の窓口。
// 対戦データの正本は既存 GameSession、ルールは既存 Input に委譲する。
@MainActor
final class DiscussionViewModel: ObservableObject {
    private let session: GameSession
    private let timerController: DiscussionTimerController

    @Published private(set) var presentation: DiscussionPresentation
    @Published private(set) var roleInput = DiscussionRoleInput()
    @Published private(set) var currentDay: Int
    @Published private(set) var deathDraft: DayDeathDraft? = nil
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
        guard deathDraft == nil, role != .none else { return }
        roleInput.selectRole(role)
    }

    func selectAction(_ action: DiscussionAction) {
        guard deathDraft == nil, roleInput.role != .none,
              action == .co || (resultsEnabled && roleInput.resultActions.contains(action)) else { return }
        roleInput.selectAction(action)
    }

    @discardableResult
    /// 選択中の操作をモデルに委譲し、変更時のみ盤面を再生成する。
    func tapSeat(_ id: UUID) -> DiscussionRoleInput.TapOutcome {
        guard deathDraft == nil else { return .ignored }
        let outcome = roleInput.tap(playerID: id, in: session)
        if outcome == .updated { refreshPresentation() }
        return outcome
    }

    /// 管理画面で選択できるCO。撤回済みも再CO・誤登録訂正の対象にする。
    func claims(for id: UUID) -> [RoleCO] { session.claims(for: id) }

    /// 座席順で全員を表示する。死亡者も証言上の対象として残す。
    var guardCandidates: [Player] { session.state.players }

    /// 同名・長名の識別を盤面と同じ規約で表示する。
    func guardCandidateName(_ id: UUID) -> String {
        PlayerNameDisplay.discussionNames(session.state.players)[id]?.displayName ?? name(of: id)
    }

    /// 報告者の選択夜の記録を表示する。
    func guardReport(from: UUID, nightDay: Int) -> GuardReport? {
        session.guardReport(from: from, nightDay: nightDay)
    }

    /// 編集中・保存後の警告を同じ判定ロジックで表示する。
    func guardWarnings(for report: GuardReport) -> [GuardWarning] {
        session.guardWarnings(for: report)
    }

    /// 構造的な不正だけをエラーとする。
    func guardReportError(_ report: GuardReport) -> String? {
        session.guardReportError(report)
    }

    /// 保存成功時のみ盤面と結果表を更新する。
    @discardableResult
    func saveGuardReport(_ report: GuardReport) -> Bool {
        guard deathDraft == nil, session.recordGuardReport(report) else { return false }
        refreshPresentation()
        return true
    }

    /// 指定のCOを撤回して盤面と結果表を更新する。結果は削除しない。
    @discardableResult
    func withdrawCO(playerID: UUID, role: Role) -> Bool {
        guard deathDraft == nil, session.withdrawCO(playerID: playerID, role: role) else { return false }
        refreshAfterCOChange()
        return true
    }

    /// 同じCOを再度有効にする。2役職の制約に反する場合は変更しない。
    @discardableResult
    func reactivateCO(playerID: UUID, role: Role) -> Bool {
        guard deathDraft == nil,
              session.claims(for: playerID).contains(where: { $0.role == role && !$0.isActive }),
              session.recordCO(playerID: playerID, role: role) else { return false }
        refreshAfterCOChange()
        return true
    }

    /// 確認済みの誤登録削除をモデルへ委譲し、その役職の結果だけを消す。
    @discardableResult
    func deleteCO(playerID: UUID, role: Role) -> Bool {
        guard deathDraft == nil, session.deleteCO(playerID: playerID, role: role) else { return false }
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
        deathDraft == nil && roleInput.canStartFortune(from: id, in: session)
    }

    @discardableResult
    func dropFortune(from: UUID, to: UUID) -> Bool {
        guard canDrag(from: from),
              roleInput.recordFortune(from: from, to: to, in: session) else { return false }
        refreshPresentation()
        return true
    }

    /// 最新日を超える操作は確定済みの進行ではなく、次の日の記録画面を開く。
    var lastSelectableDay: Int {
        session.latestDay + (session.canPrepareNextDay ? 1 : 0)
    }

    /// 過去日・最新日の選択は表示日だけを変更し、最新日の+のみ入力を開く。
    func requestDay(_ day: Int) {
        guard deathDraft == nil else { return }
        if session.selectDay(day) {
            currentDay = session.state.currentDay
        } else if day == lastSelectableDay && day > session.latestDay && currentDay == session.latestDay {
            beginDayDeaths()
        }
    }

    /// 日付を変えずに今日の記録、または表示中の過去日の訂正を開始する。
    func beginDayDeaths() {
        guard deathDraft == nil else { return }
        deathDraft = session.dayDeaths(for: currentDay)
    }

    /// 既存の同日記録も含め、死亡記録の候補として選択可能な参加者を返す。
    func deathCandidates(for day: Int) -> [Player] { session.deathCandidates(for: day) }

    /// 過去日の訂正では進行の選択を表示しない。
    func canAdvanceDeaths(for day: Int) -> Bool {
        day == session.latestDay && session.canPrepareNextDay
    }

    /// 画面に検証結果を提示し、保存時にも同じ検証をモデルで実行する。
    func deathRecordingError(_ draft: DayDeathDraft, advance: Bool) -> String? {
        session.deathRecordingError(draft, advance: advance)
    }

    /// 有効な入力だけ確定して表示を更新する。タイマー・他の入力データには影響させない。
    @discardableResult
    func finishDayDeaths(_ draft: DayDeathDraft, advance: Bool) -> Bool {
        guard deathDraft?.day == draft.day,
              session.recordDeaths(draft, advance: advance) else { return false }
        refreshPresentation()
        currentDay = session.state.currentDay
        deathDraft = nil
        return true
    }

    /// 今回の未確定入力を破棄する。既存の記録や個人設定は変更しない。
    func cancelDayDeaths() { deathDraft = nil }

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
        cancelDayDeaths()
    }
}
