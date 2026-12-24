// Run the command in docs/discussion-swiftui.md on a Mac.
import Foundation
import Combine

@main
@MainActor
struct DiscussionViewModelSmokeTests {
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
        precondition(model.timer.seconds == 240 && !model.timer.isRunning)

        // CO制限、結果操作の有効化、占いの対象判定。
        model.selectRole(.fortune)
        model.selectAction(.white)
        precondition(model.roleInput.action == .co)
        for id in ids.prefix(3) { precondition(model.tapSeat(id) == .updated) }
        precondition(model.tapSeat(ids[3]) == .resultLimit)
        precondition(model.resultsEnabled)
        model.selectAction(.white)
        precondition(model.canDrag(from: ids[0]) && !model.canDrag(from: ids[3]))
        precondition(!model.dropFortune(from: ids[0], to: ids[0]))
        precondition(!model.dropFortune(from: ids[3], to: ids[0]))
        precondition(model.dropFortune(from: ids[0], to: ids[3]))
        precondition(model.presentation.resultCells.contains(.init(row: 2, column: 2, text: "白")))
        model.selectRole(.spirit)
        precondition(model.tapSeat(ids[1]) == .updated)
        model.selectAction(.black)
        precondition(model.tapSeat(ids[1]) == .ignored)

        // 1段階目でキャンセル / 2段階目でキャンセル / 重複噛み。
        model.requestDay(2)
        precondition(model.dayPicker?.componentCount == 1)
        model.cancelDayPicker()
        precondition(model.currentDay == 1 && model.dayPicker == nil)
        model.requestDay(2)
        model.finishDayPicker([4]) // D を吊る予定
        precondition(model.dayPicker?.componentCount == 2)
        precondition(model.dayPicker?.choices.contains("D") == false)
        precondition(model.tapSeat(ids[1]) == .ignored)
        model.cancelDayPicker()
        precondition(model.currentDay == 1 && session.state.players.allSatisfy { $0.isAlive })

        model.requestDay(2)
        model.finishDayPicker([4])
        model.finishDayPicker([6, 6]) // Fを2回指定
        precondition(model.currentDay == 1 && model.dayPicker == nil)
        precondition(session.state.players.allSatisfy { $0.isAlive })

        // GJで進む。死亡者に後から占い・CO登録でき、霊能は前日の吊り対象。
        model.requestDay(2)
        model.finishDayPicker([4])
        model.finishDayPicker([1, 0])
        precondition(model.currentDay == 2 && session.player(id: ids[3])?.death?.cause == .hang)
        precondition(model.tapSeat(ids[1]) == .updated)
        precondition(session.state.spiritResults.last?.to == ids[3])
        model.selectRole(.fortune)
        model.selectAction(.black)
        precondition(model.dropFortune(from: ids[0], to: ids[3]))
        model.selectRole(.hunter)
        precondition(model.tapSeat(ids[3]) == .updated)
        model.requestDay(3)
        model.finishDayPicker([5]) // F を吊る
        model.finishDayPicker([4, 5]) // C・E を噛む
        precondition(model.currentDay == 3)
        for index in [2, 4] { precondition(session.player(id: ids[index])?.death?.cause == .killed) }
        model.requestDay(1)
        precondition(model.currentDay == 1 && model.presentation.seats[3].deathCause == .hang)
        model.requestDay(2)
        model.requestDay(3)
        precondition(model.currentDay == 3 && model.dayPicker == nil)

        // 11行、31論理列、結合セル。既存結果を上書きせず射影する。
        let grid = DiscussionGridProjection(cells: model.presentation.resultCells)
        precondition(grid.rows.count == 11)
        precondition(grid.rows.allSatisfy { $0.reduce(0) { $0 + $1.span } == 31 })
        precondition(grid.rows[0][1] == .init(column: 1, span: 2, text: "1日目"))
        precondition(grid.rows[9][1] == .init(column: 1, span: 2, text: "D"))
        precondition(grid.rows[10][1].text == "-" && grid.rows[10][2].text == "-")
        precondition(grid.rows[10][3].text == "C" && grid.rows[10][4].text == "E")
        precondition(grid.rows[2][1].text == "D" && grid.rows[2][2].text == "白")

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
        precondition(model.timer.seconds == 0 && model.dayPicker == nil)
        print("DiscussionViewModelSmokeTests passed")
    }
}
