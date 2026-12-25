import Foundation

/// CO管理ペインの幅を独立して決める。議論画面の幅計算には影響を与えない。
enum DiscussionInspectorLayout {
    static let preferredWidth: CGFloat = 350

    /// 原則350ptを確保し、利用可能な幅が小さい場合だけペインを画面内に収める。
    static func width(in availableWidth: CGFloat) -> CGFloat {
        min(preferredWidth, max(0, availableWidth))
    }
}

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

struct DiscussionGridRow: Identifiable, Equatable {
    let id: DiscussionResultRowID
    let cells: [DiscussionGridCell]
    let status: String?
    let isWithdrawn: Bool

    /// 日付と役職区切りの行だけをヘッダーとして描画する。
    var isHeader: Bool {
        switch id {
        case .days, .roleHeader: return true
        default: return false
        }
    }
}

// 意味を持つ動的な行から日付列と結合セルを生成する。
struct DiscussionGridProjection: Equatable {
    let rows: [DiscussionGridRow]

    /// 行IDと由来を維持し、固定行番号や行数に依存しない表へ変換する。
    init(rows: [DiscussionResultRow]) {
        self.rows = rows.map { row in
            /// 同じ行内の値を取得し、未入力の場合は既定の文字を返す。
            func cell(_ column: Int, _ span: Int = 1, _ fallback: String = "") -> DiscussionGridCell {
                DiscussionGridCell(column: column, span: span, text: row.values[column] ?? fallback)
            }
            var result = [cell(0, 1, row.title)]
            for day in 1...GameSession.maxDay {
                let column = day * 2 - 1
                switch row.id {
                case .days:
                    result.append(cell(column, 2, "\(day)日目"))
                case .hang:
                    result.append(cell(column, 2))
                case .roleHeader:
                    result.append(cell(column, 1, "対象"))
                    result.append(cell(column + 1, 1, "結果"))
                default:
                    result.append(cell(column))
                    result.append(cell(column + 1))
                }
            }
            return DiscussionGridRow(id: row.id, cells: result, status: row.status, isWithdrawn: row.isWithdrawn)
        }
    }
}
