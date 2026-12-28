import Foundation
import Combine

struct DiscussionTimerDisplay: Equatable {
    let seconds: Int
    let isRunning: Bool

    var text: String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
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
    @Published private(set) var timer = DiscussionTimerDisplay(seconds: 240, isRunning: false)

    init(session: GameSession, now: @escaping () -> Date = { Date() }) {
        self.session = session
        presentation = DiscussionPresentation(session: session)
        currentDay = session.state.currentDay
        timerController = DiscussionTimerController(now: now)
        timerController.onUpdate = { [weak self] seconds, running in
            guard let self = self else { return }
            let display = DiscussionTimerDisplay(seconds: seconds, isRunning: running)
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

    func toggleTimer() { timerController.toggle() }
    func stopTimer() { timerController.stop() }
    func setRemainingSeconds(_ seconds: Int) { timerController.setRemainingSeconds(seconds) }
    func resumeDisplayUpdates() { timerController.resumeDisplayUpdates() }
    func suspendDisplayUpdates() { timerController.suspendDisplayUpdates() }

    func endGame() {
        timerController.stop()
        timerController.suspendDisplayUpdates()
        cancelDayPicker()
    }
}
