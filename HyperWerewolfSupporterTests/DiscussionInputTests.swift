import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionInputTests: XCTestCase {
    /// 同じ座席のタップ・長押し・ドラッグを区別し、ドラッグ後に元の位置へ戻ってもCOを登録しないことを検証する。
    func testSeatTouchDistinguishesTapLongPressAndDrag() {
        let start = ContinuousClock().now
        var tap = DiscussionSeatTouch(startedAt: start)
        XCTAssertEqual(tap.finish(at: start.advanced(by: .milliseconds(100)), translation: .zero), .tap)

        var hold = DiscussionSeatTouch(startedAt: start)
        hold.recordMovement(CGSize(width: 3, height: 4))
        XCTAssertFalse(hold.recognizeLongPress(at: start.advanced(by: .milliseconds(499))), "0.5秒未満では成立しないこと")
        XCTAssertTrue(hold.recognizeLongPress(at: start.advanced(by: .milliseconds(500))), "押下中に長押しが確定すること")
        XCTAssertFalse(hold.recognizeLongPress(at: start.advanced(by: .seconds(2))), "同じ押下で再度確定しないこと")
        XCTAssertEqual(hold.finish(at: start.advanced(by: .milliseconds(1200)),
                                   translation: CGSize(width: 20, height: 0)), .ignored)

        var drag = DiscussionSeatTouch(startedAt: start)
        drag.recordMovement(CGSize(width: 6, height: 8))
        XCTAssertTrue(drag.hasMoved)
        XCTAssertFalse(drag.recognizeLongPress(at: start.advanced(by: .seconds(2))), "移動後に長押しタスクが発火しても拒否すること")
        XCTAssertEqual(drag.finish(at: start.advanced(by: .milliseconds(200)), translation: .zero), .drag)

        var movedOnRelease = DiscussionSeatTouch(startedAt: start)
        XCTAssertEqual(movedOnRelease.finish(at: start.advanced(by: .milliseconds(700)),
                                             translation: CGSize(width: 20, height: 0)), .drag)
    }

    /// 待機が完了する前に押下を離した場合、期限を過ぎても遅れてペインを開いたりCOを登録したりしない。
    func testSeatTouchReleaseDoesNotTriggerLongPressAfterDeadline() {
        let start = ContinuousClock().now
        var touch = DiscussionSeatTouch(startedAt: start)
        XCTAssertEqual(touch.finish(at: start.advanced(by: .milliseconds(500)), translation: .zero), .ignored)
        XCTAssertFalse(touch.longPressRecognized)
    }

    /// 0.5秒未満の解放は通常タップになり、押下中に移動した場合は長押しを成立させない。
    func testSeatTouchAllowsFortuneDragBeforeHalfSecond() {
        let start = ContinuousClock().now
        XCTAssertEqual(DiscussionSeatTouch.longPressDuration, .milliseconds(500))
        var shortTouch = DiscussionSeatTouch(startedAt: start)
        XCTAssertEqual(shortTouch.finish(at: start.advanced(by: .milliseconds(300)), translation: .zero), .tap)
        var drag = DiscussionSeatTouch(startedAt: start)
        drag.recordMovement(CGSize(width: 12, height: 0))
        XCTAssertFalse(drag.recognizeLongPress(at: start.advanced(by: .seconds(2))))
        XCTAssertEqual(drag.finish(at: start.advanced(by: .milliseconds(1200)),
                                   translation: CGSize(width: 30, height: 0)), .drag)
    }

    /// 5秒を指定した際に0.5秒や4.999秒で誤発火せず、厳密な期限に到達して初めて成立すること。
    func testSeatTouchHonorsConfiguredDurationEvenIfTimerFiresEarly() {
        let start = ContinuousClock().now
        var touch = DiscussionSeatTouch(startedAt: start, holdDuration: .seconds(5))
        XCTAssertEqual(touch.deadline, start.advanced(by: .seconds(5)))
        XCTAssertFalse(touch.recognizeLongPress(at: start.advanced(by: .milliseconds(500))))
        XCTAssertFalse(touch.recognizeLongPress(at: start.advanced(by: .milliseconds(4999))))
        XCTAssertTrue(touch.recognizeLongPress(at: start.advanced(by: .seconds(5))))
    }

    /// 判定操作と、固定行番号に依存しない結果表への射影を検証する。
    func testRoleInputValidatesActionsAndProjectsResults() throws {
        let session = try TestFixtures.session(names: ["AliceLong", "Bob", "Carol", "David", "Eve", "Frank"])
        let ids = session.state.players.map { $0.id }
        let a = ids[0], b = ids[1], c = ids[2], d = ids[3], e = ids[4], f = ids[5]
        var input = DiscussionRoleInput()
        XCTAssertEqual(input.tap(playerID: a, in: session), .ignored)
        input.selectRole(.fortune)
        XCTAssertEqual(input.resultActions, [.white, .black, .melt])
        XCTAssertFalse(input.resultsEnabled(in: session))
        for id in [a, b, e] { XCTAssertEqual(input.tap(playerID: id, in: session), .updated) }
        XCTAssertEqual(input.tap(playerID: f, in: session), .updated)
        XCTAssertTrue(input.resultsEnabled(in: session))
        input.selectAction(.white)
        XCTAssertTrue(input.canStartFortune(from: a, in: session))
        XCTAssertFalse(input.canStartFortune(from: c, in: session))
        XCTAssertFalse(input.recordFortune(from: a, to: a, in: session))
        XCTAssertFalse(input.recordFortune(from: c, to: a, in: session))
        XCTAssertTrue(input.recordFortune(from: a, to: c, in: session))
        input.selectAction(.black)
        XCTAssertTrue(input.recordFortune(from: b, to: c, in: session))
        input.selectRole(.spirit)
        XCTAssertEqual(input.tap(playerID: d, in: session), .updated)
        input.selectAction(.white)
        XCTAssertEqual(input.tap(playerID: d, in: session), .ignored)
        input.selectAction(.melt)
        XCTAssertEqual(input.action, .white)
        XCTAssertTrue(session.advanceDay(hanged: c, killed: [f]))
        XCTAssertEqual(input.tap(playerID: d, in: session), .updated)
        input.selectRole(.hunter)
        XCTAssertEqual(input.tap(playerID: f, in: session), .updated)
        let presentation = DiscussionPresentation(session: session)
        XCTAssertEqual(presentation.seats.map { $0.id }, ids)
        XCTAssertEqual(presentation.seats.first?.name, "Ali…")
        let carol = try XCTUnwrap(presentation.seats.first(where: { $0.id == c }))
        XCTAssertEqual(carol.deathCause, .hang)
        XCTAssertTrue(carol.resultSummary.contains("A○"))
        XCTAssertTrue(carol.resultSummary.contains("B●"))
        XCTAssertTrue(carol.resultSummary.contains("D○"))
        let rows = presentation.resultRows
        XCTAssertEqual(rows.first { $0.id == .claimant(.fortune, a) }?.title, "Ali…")
        XCTAssertEqual(rows.first { $0.id == .claimant(.fortune, a) }?.values, [1: "Car…", 2: "白"])
        XCTAssertEqual(rows.first { $0.id == .claimant(.fortune, b) }?.values[2], "黒")
        XCTAssertEqual(rows.first { $0.id == .claimant(.spirit, d) }?.values[4], "白")
        XCTAssertEqual(rows.first { $0.id == .hang }?.values[1], "Car…")
        XCTAssertEqual(rows.first { $0.id == .killed }?.values[1], "Fra…")
        // Time Travel 未実装の現在仕様: 過去日を選んでも盤面・結果表は最新状態を保持。
        XCTAssertTrue(session.selectDay(1))
        let past = DiscussionPresentation(session: session)
        XCTAssertEqual(past.seats.first(where: { $0.id == c })?.deathCause, .hang)
        XCTAssertEqual(past.resultRows, rows)
    }

    /// 同じ頭文字の占い・霊能結果と、旧同名データの座席番号が履歴や結果表と一貫することを検証する。
    func testUniqueResultPrefixesSurviveWithdrawalDeathAndDayChanges() throws {
        let players = ["高木", "高橋", "佐藤", "同名", "同名", "対象"].map {
            Player(id: UUID(), name: $0, death: nil)
        }
        let ids = players.map { $0.id }
        // 新規登録経路は同名を拒否するため、既存の旧名簿を読み込んだ状態を再現する。
        let registry = PlayerRegistry(players: players, youPlayerId: ids[0])
        let session = try XCTUnwrap(GameSession(registry: registry, seatIDs: ids, seatCount: ids.count))
        for index in [0, 1, 3] { XCTAssertTrue(session.recordCO(playerID: ids[index], role: .fortune)) }
        XCTAssertTrue(session.recordCO(playerID: ids[2], role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: ids[4], role: .spirit))
        XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[5], result: .black))
        XCTAssertTrue(session.recordFortune(from: ids[1], to: ids[5], result: .white))
        XCTAssertTrue(session.recordFortune(from: ids[3], to: ids[5], result: .melt))
        XCTAssertTrue(session.advanceDay(hanged: ids[5], killed: [ids[0]]))
        XCTAssertTrue(session.recordSpirit(from: ids[2], result: .white))
        XCTAssertTrue(session.recordSpirit(from: ids[4], result: .black))
        XCTAssertTrue(session.withdrawCO(playerID: ids[1], role: .fortune))
        let presentation = DiscussionPresentation(session: session)
        let target = try XCTUnwrap(presentation.seats.first { $0.id == ids[5] })
        XCTAssertEqual(Set(target.resultSummary.split(separator: "/").map(String.init)),
                       Set(["高木●", "高橋○(撤)", "#4溶", "佐○", "#5●"]))
        XCTAssertEqual(presentation.seats[3].seatNumber, "#4")
        XCTAssertEqual(presentation.seats[3].name, "同名")
        XCTAssertEqual(presentation.seats[4].seatNumber, "#5")
        XCTAssertEqual(presentation.resultRows.first { $0.id == .claimant(.fortune, ids[3]) }?.title, "#4")
        XCTAssertEqual(presentation.resultRows.first { $0.id == .claimant(.spirit, ids[4]) }?.title, "#5")
        XCTAssertEqual(presentation.resultRows.first { $0.id == .hang }?.values[1], "対象")
        XCTAssertEqual(presentation.resultRows.first { $0.id == .killed }?.values[1], "高木")
        XCTAssertTrue(session.selectDay(1))
        XCTAssertEqual(DiscussionPresentation(session: session).seats[5].resultSummary, target.resultSummary)
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .fortune))
        XCTAssertTrue(DiscussionPresentation(session: session).seats[5].resultSummary.contains("高橋○"))
        XCTAssertFalse(DiscussionPresentation(session: session).seats[5].resultSummary.contains("高橋○(撤)"))
    }

    /// 未確定の編集・不正な入力・過去日の訂正が既存記録を変更しないことを確認する。
    func testDeathRecordingPartialAndInvalidInputsAreAtomic() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let initial = session.dayDeaths(for: 1)
        XCTAssertFalse(initial.hasRecordedPart)
        XCTAssertNil(initial.nightVictims)

        // 値型のドラフトだけ変更しても、まだゲームに死亡情報を反映しない。
        var draft = initial
        draft.hang = .player(ids[2])
        XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })
        XCTAssertFalse(session.recordDeaths(draft, advance: true), "片方が未記録なら翌日へ進めない")
        XCTAssertFalse(session.recordDeaths(DayDeathDraft(day: 1, hang: .player(ids[2]),
                                                          nightVictims: [ids[2]]), advance: false))
        XCTAssertFalse(session.recordDeaths(DayDeathDraft(day: 1, hang: .player(ids[2]),
                                                          nightVictims: [ids[5], ids[5]]), advance: false))
        XCTAssertFalse(session.recordDeaths(DayDeathDraft(day: 1, hang: .player(ids[2]),
                                                          nightVictims: [UUID()]), advance: false))
        XCTAssertEqual(session.dayDeaths(for: 1), initial)
        XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })

        XCTAssertTrue(session.recordDeaths(draft, advance: false))
        XCTAssertEqual(session.state.currentDay, 1)
        XCTAssertEqual(session.latestDay, 1)
        XCTAssertEqual(session.player(id: ids[2])?.death?.cause, .hang)
        XCTAssertNil(session.dayDeaths(for: 1).nightVictims)
        XCTAssertNil(DiscussionPresentation(session: session).resultRows.first { $0.id == .killed }?.values[1])

        // 先に保存した吊りを保持したまま、翌朝死亡だけを追記できる。
        draft = session.dayDeaths(for: 1)
        draft.nightVictims = [ids[5]]
        XCTAssertTrue(session.recordDeaths(draft, advance: false))
        XCTAssertEqual(session.state.currentDay, 1)
        XCTAssertEqual(session.player(id: ids[5])?.death?.day, 2)
        XCTAssertTrue(session.alivePlayerIDs(on: 1).contains(ids[5]))
        XCTAssertFalse(session.alivePlayerIDs(on: 2).contains(ids[5]))
        XCTAssertNil(DiscussionPresentation(session: session).seats[5].deathCause,
                     "先行記録した翌朝死亡者は進行前の盤面で生存表示")
        XCTAssertEqual(DiscussionPresentation(session: session).resultRows.first { $0.id == .killed }?.values[1], "F")

        XCTAssertTrue(session.recordDeaths(draft, advance: false), "同一記録の再保存は冪等")
        XCTAssertTrue(session.recordDeaths(draft, advance: true))
        XCTAssertFalse(session.recordDeaths(draft, advance: true), "二重進行を防止")
        XCTAssertEqual(session.latestDay, 2)
        XCTAssertEqual(DiscussionPresentation(session: session).seats[5].deathCause, .killed)
        XCTAssertTrue(session.selectDay(1))
        XCTAssertFalse(session.recordDeaths(DayDeathDraft(day: 1, hang: .unrecorded, nightVictims: nil), advance: false))
        XCTAssertEqual(session.dayDeaths(for: 1), draft)
    }

    /// 夜間死亡なし・1人・2人および結果表の結合セルを検証する。
    func testDayInputAdvancesWithGJOneVictimAndTwoVictims() throws {
        for victims in [[], [5], [4, 5]] as [[Int]] {
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            let draft = DayDeathDraft(day: 1, hang: .player(ids[2]),
                                     nightVictims: victims.map { ids[$0] })
            XCTAssertTrue(session.recordDeaths(draft, advance: true))
            XCTAssertEqual(session.state.currentDay, 2)
            XCTAssertEqual(session.player(id: ids[2])?.death?.cause, .hang)
            for index in [4, 5] {
                XCTAssertEqual(session.player(id: ids[index])?.isAlive, !victims.contains(index))
            }
            let presentation = DiscussionPresentation(session: session)
            let grid = DiscussionGridProjection(rows: presentation.resultRows, latestDay: presentation.latestDay)
            let killed = try XCTUnwrap(grid.rows.first { $0.id == .killed })
            let first = try XCTUnwrap(killed.cells.first { $0.column == 1 })
            XCTAssertEqual(first.span, victims.count == 2 ? 1 : 2)
            XCTAssertEqual(first.text, victims.first.map { session.name(of: ids[$0]) } ?? "GJ")
            XCTAssertEqual(killed.cells.first { $0.column == 2 }?.text,
                           victims.dropFirst().first.map { session.name(of: ids[$0]) })
            XCTAssertEqual(killed.cells.last?.span, 2, "未確定の最新日は1セル")
            XCTAssertTrue(session.selectDay(1))
        }
    }

    /// 噛みだけの先行保存、空配列の明示的なGJ、翌日霊能済みの吊り訂正拒否を検証する。
    func testNightFirstAndPastCorrectionWithoutLosingResults() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        XCTAssertTrue(session.recordDeaths(DayDeathDraft(day: 1, nightVictims: []), advance: false))
        XCTAssertEqual(session.dayDeaths(for: 1).hang, .unrecorded)
        XCTAssertEqual(session.dayDeaths(for: 1).nightVictims, [])
        XCTAssertEqual(DiscussionPresentation(session: session).resultRows.first { $0.id == .killed }?.values[1], "GJ")
        XCTAssertTrue(session.recordDeaths(DayDeathDraft(day: 1, hang: .player(ids[2]),
                                                          nightVictims: []), advance: true))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .spirit))
        XCTAssertTrue(session.recordSpirit(from: ids[1], result: .white))
        XCTAssertTrue(session.selectDay(1))
        XCTAssertFalse(session.recordDeaths(DayDeathDraft(day: 1, hang: .player(ids[3]),
                                                           nightVictims: []), advance: false))
        XCTAssertEqual(session.state.spiritResults.first?.to, ids[2])
        XCTAssertTrue(session.recordDeaths(DayDeathDraft(day: 1, hang: .player(ids[2]),
                                                          nightVictims: [ids[4]]), advance: false))
        XCTAssertEqual(session.latestDay, 2)
        XCTAssertEqual(session.state.currentDay, 1)
        XCTAssertEqual(session.player(id: ids[4])?.death?.day, 2)
        XCTAssertEqual(session.state.spiritResults.count, 1)
    }
}
