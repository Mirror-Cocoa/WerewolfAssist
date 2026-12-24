import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class DiscussionViewModelTests: XCTestCase {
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
            XCTAssertEqual(model.tapSeat(ids[3]), .resultLimit)
            XCTAssertTrue(model.resultsEnabled)
            model.selectAction(.white)
            XCTAssertTrue(model.canDrag(from: ids[0]))
            XCTAssertFalse(model.canDrag(from: ids[3]))
            XCTAssertFalse(model.dropFortune(from: ids[0], to: ids[0]))
            XCTAssertFalse(model.dropFortune(from: ids[3], to: ids[0]))
            XCTAssertTrue(model.dropFortune(from: ids[0], to: ids[3]))
            XCTAssertTrue(model.presentation.resultCells.contains(.init(row: 2, column: 2, text: "白")))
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
            let grid = DiscussionGridProjection(cells: model.presentation.resultCells)
            XCTAssertEqual(grid.rows.count, 11)
            XCTAssertTrue(grid.rows.allSatisfy { $0.reduce(0) { $0 + $1.span } == 31 })
            func cell(_ row: Int, _ column: Int) throws -> DiscussionGridCell {
                let cells = try XCTUnwrap(grid.rows.indices.contains(row) ? grid.rows[row] : nil)
                return try XCTUnwrap(cells.first(where: { $0.column == column }))
            }
            XCTAssertEqual(try cell(0, 1), .init(column: 1, span: 2, text: "1日目"))
            XCTAssertEqual(try cell(9, 1), .init(column: 1, span: 2, text: "D"))
            XCTAssertEqual(try cell(10, 1).text, "-")
            XCTAssertEqual(try cell(10, 2).text, "-")
            XCTAssertEqual(try cell(10, 3).text, "C")
            XCTAssertEqual(try cell(10, 4).text, "E")
            XCTAssertEqual(try cell(2, 1).text, "D")
            XCTAssertEqual(try cell(2, 2).text, "白")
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
