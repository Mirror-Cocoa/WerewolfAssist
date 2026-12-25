import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class BoardLayoutTests: XCTestCase {
    /// 広い画面でもペインが固定幅を維持し、狭い画面では利用可能幅を超えないことを検証する。
    func testCOInspectorWidthFitsAvailableSpaceWithoutGrowing() {
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 850), 350)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 450), 350)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 320), 320)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 0), 0)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: -10), 0)
    }

    func testSeatFramesSupportFourThroughSixteenPlayersWithoutOverlap() throws {
        let boards = [CGRect(x: 0, y: 0, width: 280, height: 210),
                      CGRect(x: 17, y: 29, width: 123.5, height: 92.625),
                      CGRect(x: 20, y: 60, width: 600, height: 400)]
        let tolerance: CGFloat = 0.0001
        for board in boards {
            XCTAssertTrue(TableDrawUtil.seatFrames(positionCount: 3, outerRect: board).isEmpty)
            XCTAssertTrue(TableDrawUtil.seatFrames(positionCount: 17, outerRect: board).isEmpty)
            for count in 4...16 {
                let frames = TableDrawUtil.seatFrames(positionCount: count, outerRect: board)
                XCTAssertEqual(frames.count, count, "seatCount=\(count), board=\(board)")
                let first = try XCTUnwrap(frames.first)
                XCTAssertEqual(first.midX, board.midX, accuracy: tolerance)
                XCTAssertEqual(first.maxY, board.maxY, accuracy: tolerance)
                for (i, frame) in frames.enumerated() {
                    XCTAssertGreaterThan(frame.width, 0)
                    XCTAssertGreaterThan(frame.height, 0)
                    XCTAssertGreaterThanOrEqual(frame.minX, board.minX - tolerance)
                    XCTAssertLessThanOrEqual(frame.maxX, board.maxX + tolerance)
                    XCTAssertGreaterThanOrEqual(frame.minY, board.minY - tolerance)
                    XCTAssertLessThanOrEqual(frame.maxY, board.maxY + tolerance)
                    for other in frames.dropFirst(i + 1) {
                        let overlap = frame.intersection(other)
                        XCTAssertTrue(overlap.isNull || overlap.width <= tolerance || overlap.height <= tolerance)
                    }
                }
            }
            let four = TableDrawUtil.seatFrames(positionCount: 4, outerRect: board)
            guard four.count == 4 else { XCTFail("Expected four seats"); return }
            XCTAssertEqual(four[1].minX, board.minX, accuracy: tolerance)
            XCTAssertEqual(four[2].minY, board.minY, accuracy: tolerance)
            XCTAssertEqual(four[3].maxX, board.maxX, accuracy: tolerance)
        }
        XCTAssertTrue(TableDrawUtil.seatFrames(positionCount: 4, outerRect: .zero).isEmpty)
    }

    func testDiscussionBoardHitTestingAndStatusFramesStayWithinBounds() {
        for count in 4...16 {
            let players = (0..<count).map { _ in UUID() }
            for size in [CGSize(width: 330, height: 220), CGSize(width: 270, height: 140),
                         CGSize(width: 650, height: 400)] {
                let layout = DiscussionBoardLayout(size: size, ids: players)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.001, dy: -0.001)
                XCTAssertEqual(layout.slots.map { $0.id }, players)
                for slot in layout.slots {
                    XCTAssertTrue(bounds.contains(slot.frame), "seatCount=\(count), size=\(size)")
                    XCTAssertTrue(bounds.contains(slot.statusFrame), "seatCount=\(count), size=\(size)")
                    XCTAssertEqual(layout.playerID(at: CGPoint(x: slot.frame.midX, y: slot.frame.midY)), slot.id)
                }
                XCTAssertNil(layout.playerID(at: CGPoint(x: layout.table.midX, y: layout.table.midY)))
                XCTAssertNil(layout.playerID(at: CGPoint(x: -1, y: -1)))
            }
        }
    }
}
