import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionViewModelTests: XCTestCase {
    /// 4人以上のCO登録と、許可されない占いドラッグ・結果表の更新を検証する。
    func testCOAndFortuneDragRulesUpdatePresentation() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let model = DiscussionViewModel(session: session)
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertEqual(model.presentation.seats.map { $0.id }, ids)
            model.selectRole(.fortune)
            model.selectAction(.white)
            XCTAssertEqual(model.roleInput.action, .co)
            for id in ids.prefix(3) { XCTAssertEqual(model.tapSeat(id), .updated) }
            XCTAssertEqual(model.tapSeat(ids[3]), .updated)
            XCTAssertTrue(model.resultsEnabled)
            model.selectAction(.white)
            XCTAssertTrue(model.canDrag(from: ids[0]))
            XCTAssertFalse(model.canDrag(from: ids[4]))
            XCTAssertFalse(model.dropFortune(from: ids[0], to: ids[0]))
            XCTAssertFalse(model.dropFortune(from: ids[4], to: ids[0]))
            XCTAssertTrue(model.dropFortune(from: ids[0], to: ids[3]))
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == .claimant(.fortune, ids[0]) }?.values[2], "白")
        }
    }

    func testDayPickerCancellationPreservesGameAndBlocksOtherInputs() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let model = DiscussionViewModel(session: session)
            model.selectRole(.spirit)
            XCTAssertEqual(model.tapSeat(ids[1]), .updated)
            model.selectAction(.black)
            XCTAssertEqual(model.tapSeat(ids[1]), .ignored)
            model.requestDay(2)
            XCTAssertEqual(model.dayPicker?.componentCount, 1)
            model.cancelDayPicker()
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertNil(model.dayPicker)
            model.requestDay(2)
            model.finishDayPicker([4])
            XCTAssertEqual(model.dayPicker?.componentCount, 2)
            XCTAssertEqual(model.dayPicker?.choices.contains("D"), false)
            XCTAssertEqual(model.tapSeat(ids[1]), .ignored)
            model.cancelDayPicker()
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })
            model.requestDay(2)
            model.finishDayPicker([4])
            model.finishDayPicker([6, 6])
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertNil(model.dayPicker)
            XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })
        }
    }

    /// 日付・死亡情報と意味を持つ行IDから生成した結合セルの整合性を検証する。
    func testAdvanceDayPosthumousResultsAndGridProjection() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let model = DiscussionViewModel(session: session)
            model.selectRole(.fortune)
            XCTAssertEqual(model.tapSeat(ids[0]), .updated)
            model.selectAction(.white)
            XCTAssertTrue(model.dropFortune(from: ids[0], to: ids[3]))
            model.selectRole(.spirit)
            XCTAssertEqual(model.tapSeat(ids[1]), .updated)
            model.selectAction(.black)
            model.requestDay(2)
            model.finishDayPicker([4])
            model.finishDayPicker([1, 0])
            XCTAssertEqual(model.currentDay, 2)
            XCTAssertEqual(session.player(id: ids[3])?.death?.cause, .hang)
            XCTAssertEqual(model.tapSeat(ids[1]), .updated)
            XCTAssertEqual(session.state.spiritResults.last?.to, ids[3])
            model.selectRole(.fortune)
            model.selectAction(.black)
            XCTAssertTrue(model.dropFortune(from: ids[0], to: ids[3]))
            model.selectRole(.hunter)
            XCTAssertEqual(model.tapSeat(ids[3]), .updated)
            model.requestDay(3)
            model.finishDayPicker([5])
            model.finishDayPicker([4, 5])
            XCTAssertEqual(model.currentDay, 3)
            for index in [2, 4] { XCTAssertEqual(session.player(id: ids[index])?.death?.cause, .killed) }
            model.requestDay(1)
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertEqual(model.presentation.seats.first(where: { $0.id == ids[3] })?.deathCause, .hang)
            model.requestDay(2)
            model.requestDay(3)
            XCTAssertEqual(model.currentDay, 3)
            XCTAssertNil(model.dayPicker)
            let grid = DiscussionGridProjection(rows: model.presentation.resultRows)
            XCTAssertEqual(grid.rows.map { $0.id }, [.days, .roleHeader(.fortune),
                .claimant(.fortune, ids[0]), .roleHeader(.spirit), .claimant(.spirit, ids[1]), .hang, .killed])
            XCTAssertTrue(grid.rows.allSatisfy { $0.cells.reduce(0) { $0 + $1.span } == 7 })
            /// 行の意味と列からセルを参照し、CO人数に依存しない確認を行う。
            func cell(_ row: DiscussionResultRowID, _ column: Int) throws -> DiscussionGridCell {
                let cells = try XCTUnwrap(grid.rows.first { $0.id == row }?.cells)
                return try XCTUnwrap(cells.first(where: { $0.column == column }))
            }
            XCTAssertEqual(try cell(.days, 1), .init(column: 1, span: 2, text: "1日目"))
            XCTAssertEqual(try cell(.hang, 1), .init(column: 1, span: 2, text: "D"))
            XCTAssertEqual(try cell(.killed, 1).text, "-")
            XCTAssertEqual(try cell(.killed, 2).text, "-")
            XCTAssertEqual(try cell(.killed, 3).text, "C")
            XCTAssertEqual(try cell(.killed, 4).text, "E")
            XCTAssertEqual(try cell(.claimant(.fortune, ids[0]), 1).text, "D")
            XCTAssertEqual(try cell(.claimant(.fortune, ids[0]), 2).text, "白")
        }
    }

    /// 15日目の境界を越え、最新日・過去日の表・最後の生存者の進行が整合することを検証する。
    func testDaysExtendBeyondFifteenWithoutLosingHistory() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session(names: (1...16).map { "参加者\($0)" })
            let ids = session.state.players.map { $0.id }
            let model = DiscussionViewModel(session: session)
            model.selectRole(.fortune)
            XCTAssertEqual(model.tapSeat(ids[0]), .updated)
            model.selectAction(.white)
            XCTAssertTrue(model.dropFortune(from: ids[0], to: ids[1]))

            /// 判定結果を含め、最新日までの見出しと全行の論理列数を確認する。
            @MainActor
            func checkGrid(day: Int) throws -> DiscussionGridProjection {
                let grid = DiscussionGridProjection(rows: model.presentation.resultRows)
                let days = try XCTUnwrap(grid.rows.first { $0.id == .days })
                XCTAssertEqual(days.cells.last?.text, "\(day)日目")
                XCTAssertTrue(grid.rows.allSatisfy { $0.cells.reduce(0) { $0 + $1.span } == 1 + day * 2 })
                return grid
            }
            _ = try checkGrid(day: 1)
            XCTAssertEqual(model.maximumSelectableDay, 2)
            model.requestDay(3)
            XCTAssertNil(model.dayPicker)

            // 各日1名を吊り、夜の襲撃なしで16日目まで進める。
            for nextDay in 2...16 {
                model.requestDay(nextDay)
                XCTAssertEqual(model.dayPicker?.componentCount, 1)
                model.finishDayPicker([1])
                XCTAssertEqual(model.dayPicker?.componentCount, 2)
                model.finishDayPicker([1, 0])
                XCTAssertEqual(model.currentDay, nextDay)
                XCTAssertNil(model.dayPicker)
                _ = try checkGrid(day: nextDay)
            }
            XCTAssertEqual(model.maximumSelectableDay, 17)
            XCTAssertTrue(model.dropFortune(from: ids[0], to: ids[1]))
            let latest = try checkGrid(day: 16)
            let row = try XCTUnwrap(latest.rows.first { $0.id == .claimant(.fortune, ids[0]) })
            XCTAssertEqual(row.cells.first { $0.column == 2 }?.text, "白")
            XCTAssertEqual(row.cells.first { $0.column == 32 }?.text, "白")

            model.requestDay(1)
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertEqual(try checkGrid(day: 16), latest)
            model.requestDay(17)
            XCTAssertNil(model.dayPicker)
            model.requestDay(16)
            model.requestDay(17)
            model.finishDayPicker([1])
            model.finishDayPicker([1, 0])
            XCTAssertEqual(model.currentDay, 17)
            XCTAssertEqual(session.latestDay, 17)
            XCTAssertEqual(model.maximumSelectableDay, 17)
            XCTAssertTrue(session.state.players.allSatisfy { !$0.isAlive })
            _ = try checkGrid(day: 17)
            model.requestDay(18)
            XCTAssertNil(model.dayPicker)
            XCTAssertEqual(model.currentDay, 17)
        }
    }

    /// 撤回・再CO・削除で画面と操作可否が同期し、多人数でも表の行が衝突しないことを検証する。
    func testDynamicResultRowsAndCOManagement() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session(names: (1...16).map { "参加者\($0)" })
            let ids = session.state.players.map { $0.id }
            let model = DiscussionViewModel(session: session)
            let a = ids[0], b = ids[1]
            XCTAssertEqual(model.presentation.resultRows.count, 5)
            model.selectRole(.fortune)
            for id in ids { XCTAssertEqual(model.tapSeat(id), .updated) }
            model.selectAction(.white)
            XCTAssertTrue(model.dropFortune(from: a, to: b))
            XCTAssertTrue(model.withdrawCO(playerID: a, role: .fortune))
            XCTAssertFalse(model.canDrag(from: a))
            XCTAssertFalse(model.dropFortune(from: a, to: b))
            let rowID = DiscussionResultRowID.claimant(.fortune, a)
            let retained = try XCTUnwrap(model.presentation.resultRows.first { $0.id == rowID })
            XCTAssertTrue(retained.isWithdrawn)
            XCTAssertEqual(retained.status, "撤回・1日目")
            XCTAssertEqual(retained.values[2], "白")
            XCTAssertEqual(model.presentation.seats.first { $0.id == a }?.withdrawnRoles, [.fortune])
            XCTAssertTrue(model.presentation.seats.first { $0.id == b }?.resultSummary.contains("(撤)") == true)
            model.selectRole(.spirit)
            for id in ids { XCTAssertEqual(model.tapSeat(id), .updated) }
            let grid = DiscussionGridProjection(rows: model.presentation.resultRows)
            XCTAssertEqual(grid.rows.count, 37) // 5固定種別行 + 16占い + 16霊能
            XCTAssertEqual(Set(grid.rows.map { $0.id }).count, 37)
            XCTAssertTrue(grid.rows.allSatisfy { $0.cells.reduce(0) { $0 + $1.span } == 3 })
            XCTAssertEqual(grid.rows.suffix(2).map { $0.id }, [.hang, .killed])
            XCTAssertTrue(model.reactivateCO(playerID: a, role: .fortune))
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.status, "再CO")
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.values[2], "白")
            XCTAssertTrue(model.deleteCO(playerID: a, role: .fortune))
            XCTAssertFalse(model.presentation.resultRows.contains { $0.id == rowID })
            XCTAssertTrue(model.presentation.resultRows.contains { $0.id == .claimant(.spirit, a) })
            XCTAssertEqual(model.presentation.resultRows.count, 36)
        }
    }

    /// 最後の現役COを撤回すると結果モードが解除され、日付選択中の管理操作は拒否される。
    func testWithdrawalDisablesLastClaimantAndBlocksWhileDayPickerIsOpen() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let id = try XCTUnwrap(session.state.players.first?.id)
            let model = DiscussionViewModel(session: session)
            model.selectRole(.fortune)
            XCTAssertEqual(model.tapSeat(id), .updated)
            model.selectAction(.white)
            model.requestDay(2)
            XCTAssertFalse(model.withdrawCO(playerID: id, role: .fortune))
            XCTAssertFalse(model.deleteCO(playerID: id, role: .fortune))
            model.cancelDayPicker()
            XCTAssertTrue(model.withdrawCO(playerID: id, role: .fortune))
            XCTAssertFalse(model.resultsEnabled)
            XCTAssertEqual(model.roleInput.action, .co)
            XCTAssertTrue(model.reactivateCO(playerID: id, role: .fortune))
            XCTAssertTrue(model.resultsEnabled)
        }
    }

    func testTimerBackgroundResumeAndEndGame() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            var now = Date(timeIntervalSince1970: 0)
            let model = DiscussionViewModel(session: session, now: { now })
            defer { model.endGame() }
            XCTAssertEqual(model.timer.seconds, 240)
            XCTAssertFalse(model.timer.isRunning)
            model.toggleTimer()
            model.suspendDisplayUpdates()
            now = now.addingTimeInterval(30)
            model.resumeDisplayUpdates()
            XCTAssertEqual(model.timer.seconds, 210)
            XCTAssertTrue(model.timer.isRunning)
            model.setRemainingSeconds(1)
            model.toggleTimer()
            XCTAssertEqual(model.timer.seconds, 1)
            XCTAssertFalse(model.timer.isRunning)
            now = now.addingTimeInterval(10)
            model.toggleTimer()
            now = now.addingTimeInterval(1)
            model.resumeDisplayUpdates()
            XCTAssertEqual(model.timer.seconds, 0)
            XCTAssertFalse(model.timer.isRunning)
            model.requestDay(2)
            model.endGame()
            XCTAssertEqual(model.timer.seconds, 0)
            XCTAssertNil(model.dayPicker)
        }
    }
}
