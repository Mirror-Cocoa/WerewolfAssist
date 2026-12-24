import Foundation

struct DiscussionBoardSlot: Identifiable {
    let id: UUID
    let frame: CGRect
    let statusFrame: CGRect
}

// 描画とヒットテストの座標を一つにする。座席順は従来の TableDrawUtil。
struct DiscussionBoardLayout {
    let table: CGRect
    let slots: [DiscussionBoardSlot]

    init(size: CGSize, ids: [UUID]) {
        let margin = max(0, min(35, size.width / 9, size.height / 7))
        let width = max(0, min(size.width - margin * 2, (size.height - margin * 2) * 4 / 3))
        let height = width * 3 / 4
        let rect = CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2,
                          width: width, height: height)
        table = rect
        let frames = TableDrawUtil.seatFrames(positionCount: ids.count, outerRect: rect)
        // 16人でも隣の状態欄と重ならない寸法にする。
        let statusWidth = min(margin, width / 7)
        let statusHeight = min(margin, height / 6)
        slots = zip(ids, frames).map { id, frame in
            var origin = CGPoint(x: frame.midX - statusWidth / 2, y: frame.maxY)
            if abs(frame.maxY - rect.maxY) < 0.01 {
                origin.y = frame.maxY
            } else if abs(frame.minY - rect.minY) < 0.01 {
                origin.y = frame.minY - statusHeight
            } else if abs(frame.minX - rect.minX) < 0.01 {
                origin = CGPoint(x: frame.minX - statusWidth, y: frame.midY - statusHeight / 2)
            } else {
                origin = CGPoint(x: frame.maxX, y: frame.midY - statusHeight / 2)
            }
            return DiscussionBoardSlot(id: id, frame: frame,
                statusFrame: CGRect(origin: origin, size: CGSize(width: statusWidth, height: statusHeight)))
        }
    }

    func playerID(at point: CGPoint) -> UUID? {
        slots.first(where: { $0.frame.contains(point) })?.id
    }
}

struct DiscussionGridCell: Identifiable, Equatable {
    let column: Int
    let span: Int
    let text: String
    var id: Int { column }
}

// 旧結果表と同じ行・列・結合セルを値として生成する。
struct DiscussionGridProjection: Equatable {
    let rows: [[DiscussionGridCell]]

    init(cells: [DiscussionResultCell]) {
        let values = Dictionary(cells.map {
            ($0.row * DiscussionResultLayout.columnCount + $0.column, $0.text)
        }, uniquingKeysWith: { _, new in new })
        rows = DiscussionResultLayout.titles.enumerated().map { row, title in
            func cell(_ column: Int, _ span: Int = 1, _ fallback: String = "") -> DiscussionGridCell {
                DiscussionGridCell(column: column, span: span,
                    text: values[row * DiscussionResultLayout.columnCount + column] ?? fallback)
            }
            var result = [cell(0, 1, title)]
            for day in 1...GameSession.maxDay {
                let column = day * 2 - 1
                if row == 0 || row == DiscussionResultLayout.hangRow {
                    result.append(cell(column, 2, row == 0 ? "\(day)日目" : ""))
                } else {
                    let header = row == DiscussionResultLayout.fortuneRow || row == DiscussionResultLayout.spiritRow
                    result.append(cell(column, 1, header ? "対象" : ""))
                    result.append(cell(column + 1, 1, header ? "結果" : ""))
                }
            }
            return result
        }
    }
}
