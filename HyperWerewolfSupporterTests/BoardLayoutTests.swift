import XCTest
import Foundation
import SwiftUI
@testable import HyperWerewolfSupporter

final class BoardLayoutTests: XCTestCase {
    /// 新しい100%を基準に、倍率が文字サイズ・セル寸法をまとめて変えることを確認する。
    func testResultTableZoomScalesTextAndCellsTogether() {
        let standard = DiscussionResultTableMetrics(zoomPercent: 100)
        XCTAssertLessThan(standard.fontSize, 13)
        XCTAssertLessThan(standard.rowHeight, 36)
        XCTAssertLessThan(standard.cellWidth, 46)
        XCTAssertGreaterThanOrEqual(standard.titleWidth, standard.fontSize * 2)
        XCTAssertLessThanOrEqual(standard.titleWidth, standard.fontSize * 3)
        for percent in [80, 100, 120, 160] {
            let metrics = DiscussionResultTableMetrics(zoomPercent: percent)
            let scale = CGFloat(percent) / 100
            XCTAssertEqual(metrics.fontSize, standard.fontSize * scale, accuracy: 0.001)
            XCTAssertEqual(metrics.statusFontSize, standard.statusFontSize * scale, accuracy: 0.001)
            XCTAssertEqual(metrics.rowHeight, standard.rowHeight * scale, accuracy: 0.001)
            XCTAssertEqual(metrics.headerHeight, metrics.rowHeight)
            XCTAssertEqual(metrics.cellWidth, standard.cellWidth * scale, accuracy: 0.001)
            XCTAssertEqual(metrics.titleWidth, standard.titleWidth * scale, accuracy: 0.001)
        }
    }

    /// 壊れた保存値や連続操作でも安全な範囲を保ち、標準倍率に戻せることを検証する。
    func testResultTableZoomClampsAndStepsWithinAllowedRange() {
        typealias Settings = DiscussionResultDisplaySettings
        XCTAssertEqual(Settings.defaultZoom, 100)
        XCTAssertEqual(Settings.clampedZoom(Int.min), 80)
        XCTAssertEqual(Settings.clampedZoom(Int.max), 160)
        XCTAssertEqual(Settings.adjustedZoom(80, increasing: false), 80)
        XCTAssertEqual(Settings.adjustedZoom(160, increasing: true), 160)
        XCTAssertEqual(Settings.adjustedZoom(100, increasing: true), 110)
        XCTAssertEqual(Settings.adjustedZoom(110, increasing: false), 100)
        XCTAssertEqual(Settings.adjustedZoom(Int.max, increasing: true), 160)
        XCTAssertEqual(Settings.magnifiedZoom(100, factor: 1.25), 125)
        XCTAssertEqual(Settings.magnifiedZoom(125, factor: 0.8), 100)
        XCTAssertEqual(Settings.magnifiedZoom(100, factor: 0.01), 80)
        XCTAssertEqual(Settings.magnifiedZoom(100, factor: 100), 160)
        XCTAssertEqual(Settings.magnifiedZoom(100, factor: .nan), 100)
        XCTAssertEqual(Settings.magnifiedZoom(100, factor: .infinity), 100)
        XCTAssertEqual(DiscussionResultTableMetrics(zoomPercent: Int.min),
                       DiscussionResultTableMetrics(zoomPercent: 80))
    }

    /// 個人設定と同じAppStorageキーは、新しいビュー相当のインスタンスでも同じ値を復元する。
    @MainActor
    func testResultTableDisplaySettingsPersistInAppStorage() throws {
        typealias Settings = DiscussionResultDisplaySettings
        let suite = "ResultTableTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let zoom = AppStorage(wrappedValue: Settings.defaultZoom, Settings.zoomKey, store: defaults)
        XCTAssertEqual(zoom.wrappedValue, 100)

        zoom.wrappedValue = 120

        let reopened = try XCTUnwrap(UserDefaults(suiteName: suite))
        let restoredZoom = AppStorage(wrappedValue: Settings.defaultZoom, Settings.zoomKey, store: reopened)
        XCTAssertEqual(restoredZoom.wrappedValue, 120)
    }

    /// 占いが日付直下に固定され、次の霊能見出しに押し出されて切り替わることを検証する。
    func testStickyRoleHeadersFollowAndPushOff() {
        let metrics = DiscussionResultTableMetrics(zoomPercent: 100)
        let h = metrics.rowHeight
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 0, nextIndex: 3, scrollY: 0), 0)
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 0, nextIndex: 3, scrollY: h), h)
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 0, nextIndex: 3, scrollY: 2.5 * h), 2 * h)
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 3, nextIndex: nil, scrollY: 2.5 * h), 0)
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 3, nextIndex: nil, scrollY: 4 * h), h)
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 0, nextIndex: 1, scrollY: h), 0)
        XCTAssertEqual(metrics.stickyHeaderOffset(index: 0, nextIndex: 3, scrollY: -h), 0)
        // 固定レイヤーで実際に描画される位置を検証（補正量だけではない）。
        XCTAssertEqual(metrics.roleHeaderY(index: 0, nextIndex: 3, originY: -h), 0)
        XCTAssertEqual(metrics.roleHeaderY(index: 0, nextIndex: 3, originY: -2.5 * h), -0.5 * h)
        XCTAssertEqual(metrics.roleHeaderY(index: 3, nextIndex: nil, originY: -2.5 * h), 0.5 * h)
        XCTAssertEqual(metrics.roleHeaderY(index: 3, nextIndex: nil, originY: -4 * h), 0)
        XCTAssertEqual(metrics.roleHeaderY(index: 0, nextIndex: 3, originY: h), h)
    }

    /// 固定行列は画面の空き領域をすべて占有せず、最大倍率・狭小領域でも結果欄に余地を残す。
    func testResultTableFrozenRegionLeavesScrollableContent() {
        let metrics = DiscussionResultTableMetrics(zoomPercent: 160)
        for size in [CGSize(width: 320, height: 108), CGSize(width: 60, height: 32),
                     CGSize(width: 1024, height: 700), .zero] {
            let fixed = metrics.frozenSize(in: size)
            XCTAssertGreaterThanOrEqual(fixed.width, 0)
            XCTAssertGreaterThanOrEqual(fixed.height, 0)
            XCTAssertLessThanOrEqual(fixed.width, size.width * 0.45)
            XCTAssertLessThanOrEqual(fixed.height, size.height * 0.5)
            if size.width > 0 && size.height > 0 {
                XCTAssertGreaterThan(size.width - fixed.width, 0)
                XCTAssertGreaterThan(size.height - fixed.height, 0)
            }
        }
    }

    /// 広い画面でもペインが固定幅を維持し、狭い画面では利用可能幅を超えないことを検証する。
    func testCOInspectorWidthFitsAvailableSpaceWithoutGrowing() {
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 850), 350)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 450), 350)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 320), 320)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: 0), 0)
        XCTAssertEqual(DiscussionInspectorLayout.width(in: -10), 0)
    }

    /// 縦長の通常/小型画面で、固定フッターを含むSafe Areaの下端から机の下までを使うことを確認する。
    func testBottomInspectorFitsBelowBoardInPortrait() {
        for size in [CGSize(width: 320, height: 420), CGSize(width: 390, height: 730),
                     CGSize(width: 750, height: 950)] {
            // 本体は外側の余白とフッターを除いてレイアウトされる。実測境界を親の座標系に変換した状態。
            let dashboard = DiscussionDashboardLayout(size: CGSize(width: size.width - 16, height: size.height - 81))
            let board = CGRect(origin: CGPoint(x: 8, y: 8), size: dashboard.boardSize)
            let inspector = DiscussionInspectorLayout(size: size, boardFrame: board, sideBySide: dashboard.sideBySide)
            XCTAssertEqual(inspector.placement, .bottom)
            XCTAssertEqual(inspector.paneFrame.minY, board.maxY, accuracy: 0.001)
            XCTAssertEqual(inspector.paneFrame.maxY, size.height, accuracy: 0.001)
            XCTAssertEqual(inspector.paneFrame.width, size.width, accuracy: 0.001)
            XCTAssertGreaterThan(inspector.paneFrame.height, 0)
            XCTAssertTrue(board.intersection(inspector.paneFrame).isEmpty)
        }
    }

    /// 横長のiPhone/iPad相当の領域では、右ペインが盤面に重ならず、幅の上限も維持されることを確認する。
    func testTrailingInspectorFitsBesideBoardInLandscape() {
        for size in [CGSize(width: 460, height: 210), CGSize(width: 790, height: 310),
                     CGSize(width: 1180, height: 820)] {
            let dashboard = DiscussionDashboardLayout(size: CGSize(width: size.width - 16, height: size.height - 81))
            let board = CGRect(origin: CGPoint(x: 8, y: 8), size: dashboard.boardSize)
            let inspector = DiscussionInspectorLayout(size: size, boardFrame: board, sideBySide: dashboard.sideBySide)
            XCTAssertEqual(inspector.placement, .trailing)
            XCTAssertGreaterThanOrEqual(inspector.paneFrame.minX, board.maxX)
            XCTAssertEqual(inspector.paneFrame.maxX, size.width, accuracy: 0.001)
            XCTAssertEqual(inspector.paneFrame.height, size.height, accuracy: 0.001)
            XCTAssertGreaterThan(inspector.paneFrame.width, 0)
            XCTAssertLessThanOrEqual(inspector.paneFrame.width, DiscussionInspectorLayout.preferredWidth)
            XCTAssertTrue(board.intersection(inspector.paneFrame).isEmpty)
        }
    }

    /// 回転途中などで空き領域がない場合にも、負の幅や高さをSwiftUIに渡さないことを確認する。
    func testInspectorClampsTransientGeometry() {
        for sideBySide in [false, true] {
            let size = CGSize(width: 10, height: 10)
            let layout = DiscussionInspectorLayout(size: size,
                boardFrame: CGRect(x: 0, y: 0, width: 20, height: 20), sideBySide: sideBySide)
            XCTAssertTrue(layout.paneFrame.isEmpty)
            XCTAssertGreaterThanOrEqual(layout.paneFrame.width, 0)
            XCTAssertGreaterThanOrEqual(layout.paneFrame.height, 0)
            let empty = DiscussionInspectorLayout(size: .zero, boardFrame: .zero, sideBySide: sideBySide)
            XCTAssertEqual(empty.paneFrame, .zero)
        }
    }

    /// iPhoneの縦長領域では上下、iPad・iPhoneの横長領域では左右に分かれ、結果欄が残ることを確認する。
    func testDashboardChoosesPortraitAndLandscapeLayouts() {
        let portraitSize = CGSize(width: 374, height: 624)
        let portrait = DiscussionDashboardLayout(size: portraitSize)
        XCTAssertFalse(portrait.sideBySide)
        XCTAssertEqual(portrait.boardSize.width, portraitSize.width)
        XCTAssertEqual(portrait.boardSize.height + portrait.sectionSpacing + portrait.detailsSize.height,
                       portraitSize.height, accuracy: 0.001)
        XCTAssertGreaterThan(portrait.resultsHeight, 0)

        for size in [CGSize(width: 1050, height: 680), CGSize(width: 760, height: 210)] {
            let wide = DiscussionDashboardLayout(size: size)
            XCTAssertTrue(wide.sideBySide)
            XCTAssertEqual(wide.boardSize.height, size.height)
            XCTAssertEqual(wide.boardSize.width + wide.sectionSpacing + wide.detailsSize.width,
                           size.width, accuracy: 0.001)
            XCTAssertGreaterThan(wide.resultsHeight, 0)
        }
    }

    /// 端末・Split View・回転中の狭い領域でも寸法が負にならず、本体と操作/結果欄が領域に収まること。
    func testDashboardKeepsControlsAndResultsWithinAvailableSize() {
        let sizes = [CGSize(width: 304, height: 400), CGSize(width: 414, height: 695),
                     CGSize(width: 552, height: 144), CGSize(width: 750, height: 950),
                     CGSize(width: 1180, height: 820), CGSize(width: 140, height: 110),
                     CGSize(width: 5, height: 5), .zero]
        for size in sizes {
            let layout = DiscussionDashboardLayout(size: size)
            XCTAssertGreaterThanOrEqual(layout.boardSize.width, 0)
            XCTAssertGreaterThanOrEqual(layout.boardSize.height, 0)
            XCTAssertGreaterThanOrEqual(layout.detailsSize.width, 0)
            XCTAssertGreaterThanOrEqual(layout.detailsSize.height, 0)
            XCTAssertGreaterThanOrEqual(layout.controlsHeight, 0)
            XCTAssertGreaterThanOrEqual(layout.resultsHeight, 0)
            XCTAssertEqual(layout.controlsHeight + layout.detailsSpacing + layout.resultsHeight,
                           layout.detailsSize.height, accuracy: 0.001)
            XCTAssertLessThanOrEqual(layout.controlsHeight, DiscussionDashboardLayout.preferredControlsHeight)
            if size.width >= 140 && size.height >= 110 {
                XCTAssertGreaterThan(layout.boardSize.width, 0)
                XCTAssertGreaterThan(layout.boardSize.height, 0)
                XCTAssertGreaterThan(layout.resultsHeight, 0)
            }
            if layout.sideBySide {
                XCTAssertEqual(layout.boardSize.width + layout.sectionSpacing + layout.detailsSize.width,
                               size.width, accuracy: 0.001)
            } else {
                XCTAssertEqual(layout.boardSize.height + layout.sectionSpacing + layout.detailsSize.height,
                               size.height, accuracy: 0.001)
            }
        }
    }

    /// 4〜16名を縦長/横長の実際の盤面領域に配置しても、机の4:3比率と座席順・ヒット範囲を維持する。
    func testDashboardBoardPreservesTableAspectRatioAndSeats() {
        let sizes = [CGSize(width: 304, height: 400), CGSize(width: 374, height: 624),
                     CGSize(width: 760, height: 210), CGSize(width: 1050, height: 680)]
        for size in sizes {
            let dashboard = DiscussionDashboardLayout(size: size)
            for count in 4...16 {
                let ids = (0..<count).map { _ in UUID() }
                let board = DiscussionBoardLayout(size: dashboard.boardSize, ids: ids)
                let bounds = CGRect(origin: .zero, size: dashboard.boardSize).insetBy(dx: -0.001, dy: -0.001)
                XCTAssertGreaterThan(board.table.height, 0)
                XCTAssertEqual(board.table.width, board.table.height * 4 / 3, accuracy: 0.001)
                XCTAssertEqual(board.slots.map(\.id), ids)
                for slot in board.slots {
                    XCTAssertTrue(bounds.contains(slot.frame))
                    XCTAssertTrue(bounds.contains(slot.statusFrame))
                    XCTAssertEqual(board.playerID(at: CGPoint(x: slot.frame.midX, y: slot.frame.midY)), slot.id)
                }
            }
        }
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
