// Run the command in docs/discussion-swiftui.md on a Mac.
import Foundation
import Combine

@main
@MainActor
struct DiscussionViewModelSmokeTests {
    /// モデルとViewModelの主要操作・可変結果表・タイマーを手動スモーク用に確認する。
    /// 対戦画面の表示・操作とタイマーの回帰をCLIで確認する。
    static func main() {
        var registry = PlayerRegistry()
        for name in ["A", "B", "C", "D", "E", "F"] {
            precondition(registry.add(name: name))
        }
        let ids = registry.players.map { $0.id }
        registry.markYourself(id: ids[0])
        guard let session = GameSession(registry: registry, seatIDs: ids, seatCount: ids.count) else {
            fatalError("valid session")
        }
        var now = Date(timeIntervalSince1970: 0)
        let model = DiscussionViewModel(session: session, now: { now })
        precondition(model.currentDay == 1 && model.presentation.seats.map { $0.id } == ids)
        precondition(model.timer.mode == .elapsed && model.timer.seconds == 0 && !model.timer.isRunning)
        model.setTimerMode(.countdown)
        precondition(model.timer.seconds == 240 && !model.timer.isRunning)

        // CO制限、結果操作の有効化、占いの対象判定。
        model.selectRole(.fortune)
        model.selectAction(.white)
        precondition(model.roleInput.action == .co)
        for id in ids.prefix(3) { precondition(model.tapSeat(id) == .updated) }
        precondition(model.tapSeat(ids[3]) == .updated)
        precondition(model.resultsEnabled)
        model.selectAction(.white)
        precondition(model.canDrag(from: ids[0]) && !model.canDrag(from: ids[4]))
        precondition(!model.dropFortune(from: ids[0], to: ids[0]))
        precondition(!model.dropFortune(from: ids[4], to: ids[0]))
        precondition(model.dropFortune(from: ids[0], to: ids[3]))
        precondition(model.presentation.resultRows.first { $0.id == .claimant(.fortune, ids[0]) }?.values[2] == "白")
        model.selectRole(.spirit)
        precondition(model.tapSeat(ids[1]) == .updated)
        model.selectAction(.black)
        precondition(model.tapSeat(ids[1]) == .ignored)

        // 値型ドラフトのキャンセル、部分保存・不正重複での不変性を確認する。
        model.requestDay(2)
        precondition(model.deathDraft?.day == 1)
        model.cancelDayDeaths()
        precondition(model.currentDay == 1 && model.deathDraft == nil)
        model.requestDay(2)
        precondition(model.tapSeat(ids[1]) == .ignored)
        model.cancelDayDeaths()
        precondition(model.currentDay == 1 && session.state.players.allSatisfy { $0.isAlive })

        model.requestDay(2)
        precondition(!model.finishDayDeaths(DayDeathDraft(day: 1, hang: .player(ids[3]),
                                                         nightVictims: [ids[5], ids[5]]), advance: true))
        precondition(model.currentDay == 1 && model.deathDraft != nil)
        precondition(session.state.players.allSatisfy { $0.isAlive })
        model.cancelDayDeaths()

        // 吊りのみ保存したあとGJを追記して進行する。
        model.requestDay(2)
        precondition(model.finishDayDeaths(DayDeathDraft(day: 1, hang: .player(ids[3])), advance: false))
        precondition(model.currentDay == 1)
        model.beginDayDeaths()
        var draft = model.deathDraft!
        draft.nightVictims = []
        precondition(model.finishDayDeaths(draft, advance: true))
        precondition(model.currentDay == 2 && session.player(id: ids[3])?.death?.cause == .hang)
        precondition(model.tapSeat(ids[1]) == .updated)
        precondition(session.state.spiritResults.last?.to == ids[3])
        model.selectRole(.fortune)
        model.selectAction(.black)
        precondition(model.dropFortune(from: ids[0], to: ids[3]))
        model.selectRole(.hunter)
        precondition(model.tapSeat(ids[3]) == .updated)
        model.requestDay(3)
        precondition(model.finishDayDeaths(DayDeathDraft(day: 2, hang: .player(ids[5]), nightVictims: [ids[2], ids[4]]), advance: true))
        precondition(model.currentDay == 3)
        for index in [2, 4] { precondition(session.player(id: ids[index])?.death?.cause == .killed) }
        model.requestDay(1)
        precondition(model.currentDay == 1 && model.presentation.seats[3].deathCause == .hang)
        model.requestDay(2)
        model.requestDay(3)
        precondition(model.currentDay == 3 && model.deathDraft == nil)

        // 動的な行、最新日までの7論理列、結合セル。行IDから参照する。
        let grid = DiscussionGridProjection(rows: model.presentation.resultRows, latestDay: model.presentation.latestDay)
        precondition(grid.rows.count == 12) // 狩人の見出しとCO者行も含む
        precondition(grid.rows.allSatisfy { $0.cells.reduce(0) { $0 + $1.span } == 7 })
        /// 画面上の行番号ではなく行IDでセルを取り出す。
        func cell(_ id: DiscussionResultRowID, _ column: Int) -> DiscussionGridCell? {
            grid.rows.first { $0.id == id }?.cells.first { $0.column == column }
        }
        precondition(cell(.days, 1) == .init(column: 1, span: 2, text: "1日目"))
        precondition(cell(.hang, 1) == .init(column: 1, span: 2, text: "D"))
        precondition(cell(.killed, 1) == .init(column: 1, span: 2, text: "GJ") && cell(.killed, 2) == nil)
        precondition(cell(.killed, 3)?.text == "C" && cell(.killed, 4)?.text == "E")
        precondition(cell(.claimant(.fortune, ids[0]), 1)?.text == "D")
        precondition(cell(.claimant(.fortune, ids[0]), 2)?.text == "白")

        // レイアウト内の座席・死亡/役職欄、およびドラッグのヒットテスト。
        for count in 4...16 {
            let players = (0..<count).map { _ in UUID() }
            for size in [CGSize(width: 330, height: 220), CGSize(width: 270, height: 140),
                         CGSize(width: 650, height: 400)] {
                let layout = DiscussionBoardLayout(size: size, ids: players)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.001, dy: -0.001)
                precondition(layout.slots.map { $0.id } == players)
                for slot in layout.slots {
                    precondition(bounds.contains(slot.frame) && bounds.contains(slot.statusFrame))
                    precondition(layout.playerID(at: CGPoint(x: slot.frame.midX, y: slot.frame.midY)) == slot.id)
                }
                precondition(layout.playerID(at: CGPoint(x: layout.table.midX, y: layout.table.midY)) == nil)
                precondition(layout.playerID(at: CGPoint(x: -1, y: -1)) == nil)
            }
        }

        // 画面更新停止中もdeadlineを保持し、復帰時に残り時間を再計算。
        model.toggleTimer()
        model.suspendDisplayUpdates()
        now = now.addingTimeInterval(30)
        model.resumeDisplayUpdates()
        precondition(model.timer.seconds == 210 && model.timer.isRunning)
        model.setRemainingSeconds(1)
        model.toggleTimer()
        precondition(model.timer.seconds == 1 && !model.timer.isRunning)
        now = now.addingTimeInterval(10)
        model.toggleTimer()
        now = now.addingTimeInterval(1)
        model.resumeDisplayUpdates()
        precondition(model.timer.seconds == 0 && !model.timer.isRunning)
        model.endGame()
        precondition(model.timer.seconds == 0 && model.deathDraft == nil)
        print("DiscussionViewModelSmokeTests passed")
    }
}
