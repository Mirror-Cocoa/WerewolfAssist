import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionViewModelTests: XCTestCase {
    /// 日付移動・訂正・撤回に追従し、座席・結果表・CO管理用の警告を同期する。
    func testContradictionPresentationUpdatesWithoutChangingResultValues() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let a = ids[0], b = ids[1], c = ids[2]
            let model = DiscussionViewModel(session: session)
            model.selectRole(.fortune)
            XCTAssertEqual(model.tapSeat(a), .updated)
            model.selectAction(.black)
            XCTAssertTrue(model.dropFortune(from: a, to: b))
            model.beginDayDeaths()
            XCTAssertTrue(model.finishDayDeaths(.init(day: 1, hang: .noDeath, nightVictims: [b]), advance: true))
            let rowID = DiscussionResultRowID.claimant(.fortune, a)
            XCTAssertEqual(model.presentation.seats.first { $0.id == a }?.contradictionLabel, "⚠要確認")
            XCTAssertNil(model.presentation.seats.first { $0.id == b }?.contradictionLabel)
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.status, "⚠要確認")
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.values[2], "黒")
            XCTAssertTrue(model.dropFortune(from: a, to: c))
            XCTAssertEqual(model.presentation.contradictions.count, 2)
            XCTAssertEqual(model.presentation.seats.first { $0.id == a }?.contradictionLabel, "⚠破綻")
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.status, "⚠破綻")
            model.requestDay(1)
            XCTAssertEqual(model.presentation.contradictions.count, 2, "過去日を表示しても最新日までの記録を評価する")
            model.beginDayDeaths()
            XCTAssertTrue(model.finishDayDeaths(.init(day: 1, hang: .noDeath, nightVictims: []), advance: false))
            XCTAssertEqual(model.presentation.contradictions.count, 1)
            XCTAssertTrue(model.withdrawCO(playerID: a, role: .fortune))
            XCTAssertTrue(model.presentation.contradictions.isEmpty)
            XCTAssertNil(model.presentation.seats.first { $0.id == a }?.contradictionLabel)
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.status, "撤回・1日目")
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.values[4], "黒")
            XCTAssertTrue(model.reactivateCO(playerID: a, role: .fortune))
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.status, "⚠破綻・再CO")
            model.requestDay(2)
            model.selectAction(.white)
            XCTAssertTrue(model.dropFortune(from: a, to: c))
            XCTAssertTrue(model.presentation.contradictions.isEmpty)
            XCTAssertEqual(model.presentation.resultRows.first { $0.id == rowID }?.status, "再CO")
        }
    }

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

    /// 部分保存・キャンセル・入力中の他操作の抑止を確認する。
    func testDayRecordingCancellationPreservesGameAndBlocksOtherInputs() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let model = DiscussionViewModel(session: session)
            model.selectRole(.spirit)
            XCTAssertEqual(model.tapSeat(ids[1]), .updated)
            model.selectAction(.black)
            XCTAssertEqual(model.tapSeat(ids[1]), .ignored)
            model.requestDay(2)
            XCTAssertEqual(model.deathDraft?.day, 1)
            XCTAssertEqual(model.tapSeat(ids[1]), .ignored)
            model.cancelDayDeaths()
            XCTAssertNil(model.deathDraft)
            XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })

            model.beginDayDeaths()
            var draft = try XCTUnwrap(model.deathDraft)
            draft.hang = .player(ids[3])
            XCTAssertTrue(model.finishDayDeaths(draft, advance: false))
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertNil(model.deathDraft)
            XCTAssertEqual(session.player(id: ids[3])?.death?.cause, .hang)

            model.beginDayDeaths()
            draft = try XCTUnwrap(model.deathDraft)
            XCTAssertEqual(draft.hang, .player(ids[3]))
            draft.nightVictims = [ids[5], ids[5]]
            XCTAssertFalse(model.finishDayDeaths(draft, advance: true))
            XCTAssertNotNil(model.deathDraft, "不正な入力では画面を閉じない")
            model.cancelDayDeaths()
            XCTAssertEqual(session.dayDeaths(for: 1).hang, .player(ids[3]))
            XCTAssertNil(session.dayDeaths(for: 1).nightVictims)
            XCTAssertEqual(model.currentDay, 1)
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
            XCTAssertTrue(model.finishDayDeaths(DayDeathDraft(day: 1, hang: .player(ids[3]), nightVictims: []), advance: true))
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
            XCTAssertTrue(model.finishDayDeaths(DayDeathDraft(day: 2, hang: .player(ids[5]), nightVictims: [ids[2], ids[4]]), advance: true))
            XCTAssertEqual(model.currentDay, 3)
            for index in [2, 4] { XCTAssertEqual(session.player(id: ids[index])?.death?.cause, .killed) }
            model.requestDay(1)
            XCTAssertEqual(model.currentDay, 1)
            XCTAssertEqual(model.presentation.seats.first(where: { $0.id == ids[3] })?.deathCause, .hang)
            let pastGrid = DiscussionGridProjection(rows: model.presentation.resultRows, latestDay: model.presentation.latestDay)
            XCTAssertEqual(pastGrid.dayCount, 3, "過去日を選択しても最新日までの列を維持する")
            model.requestDay(2)
            model.requestDay(3)
            XCTAssertEqual(model.currentDay, 3)
            XCTAssertNil(model.deathDraft)
            let grid = DiscussionGridProjection(rows: model.presentation.resultRows, latestDay: model.presentation.latestDay)
            XCTAssertEqual(grid.rows.map { $0.id }, [.days, .roleHeader(.fortune),
                .claimant(.fortune, ids[0]), .roleHeader(.spirit), .claimant(.spirit, ids[1]),
                .roleHeader(.hunter), .claimant(.hunter, ids[3]), .hang, .killed])
            XCTAssertEqual(grid.dayCount, 3)
            XCTAssertTrue(grid.rows.allSatisfy { $0.cells.reduce(0) { $0 + $1.span } == 7 })
            /// 行の意味と列からセルを参照し、CO人数に依存しない確認を行う。
            func cell(_ row: DiscussionResultRowID, _ column: Int) throws -> DiscussionGridCell {
                let cells = try XCTUnwrap(grid.rows.first { $0.id == row }?.cells)
                return try XCTUnwrap(cells.first(where: { $0.column == column }))
            }
            XCTAssertEqual(try cell(.days, 1), .init(column: 1, span: 2, text: "1日目"))
            XCTAssertEqual(try cell(.hang, 1), .init(column: 1, span: 2, text: "D"))
            XCTAssertEqual(try cell(.killed, 1), .init(column: 1, span: 2, text: "GJ"))
            XCTAssertNil(grid.rows.first { $0.id == .killed }?.cells.first { $0.column == 2 })
            XCTAssertEqual(try cell(.killed, 3).text, "C")
            XCTAssertEqual(try cell(.killed, 4).text, "E")
            XCTAssertEqual(try cell(.claimant(.fortune, ids[0]), 1).text, "D")
            XCTAssertEqual(try cell(.claimant(.fortune, ids[0]), 2).text, "白")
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
            let grid = DiscussionGridProjection(rows: model.presentation.resultRows, latestDay: model.presentation.latestDay)
            XCTAssertEqual(grid.rows.count, 37) // 5固定種別行 + 16占い + 16霊能
            XCTAssertEqual(Set(grid.rows.map { $0.id }).count, 37)
            XCTAssertEqual(grid.dayCount, 1)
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
    func testWithdrawalDisablesLastClaimantAndBlocksWhileDayRecordingIsOpen() async throws {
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
            model.cancelDayDeaths()
            XCTAssertTrue(model.withdrawCO(playerID: id, role: .fortune))
            XCTAssertFalse(model.resultsEnabled)
            XCTAssertEqual(model.roleInput.action, .co)
            XCTAssertTrue(model.reactivateCO(playerID: id, role: .fortune))
            XCTAssertTrue(model.resultsEnabled)
        }
    }

    /// 既存のカウントダウン期限処理、背景復帰、対戦終了時の片付けを確認する。
    func testTimerBackgroundResumeAndEndGame() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            var now = Date(timeIntervalSince1970: 0)
            let model = DiscussionViewModel(session: session, now: { now })
            defer { model.endGame() }
            model.setTimerMode(.countdown)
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
            XCTAssertNil(model.deathDraft)
        }
    }

    /// 日付入力の確定・過去日閲覧・役職変更・背景復帰で経過時間が失われないことを確認する。
    func testElapsedTimerIndependentOfGameProgress() async throws {
        try await MainActor.run {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let start = Date(timeIntervalSince1970: 0)
            var now = start
            let model = DiscussionViewModel(session: session, now: { now })
            defer { model.endGame() }
            XCTAssertEqual(model.timer.mode, .elapsed)
            XCTAssertEqual(model.timer.seconds, 0)
            model.toggleTimer()
            now = now.addingTimeInterval(25)
            model.requestDay(2)
            XCTAssertTrue(model.finishDayDeaths(DayDeathDraft(day: 1, hang: .player(ids[3]), nightVictims: []), advance: true))
            XCTAssertEqual(model.currentDay, 2)
            model.requestDay(1)
            model.selectRole(.spirit)
            model.suspendDisplayUpdates()
            now = now.addingTimeInterval(35)
            model.resumeDisplayUpdates()
            XCTAssertEqual(model.timer.seconds, 60)
            XCTAssertTrue(model.timer.isRunning)
            model.setTimerMode(.countdown)
            XCTAssertEqual(model.timer.seconds, 180)
            model.toggleTimer()
            model.suspendDisplayUpdates()
            now = now.addingTimeInterval(100)
            model.resumeDisplayUpdates()
            model.setTimerMode(.elapsed)
            XCTAssertEqual(model.timer.seconds, 60)
            XCTAssertFalse(model.timer.isRunning)
            model.endGame()
            XCTAssertEqual(model.timer.seconds, 0)
        }
    }
}
