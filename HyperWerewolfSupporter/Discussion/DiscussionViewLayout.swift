import Foundation

/// 盤面の実寸を避けて管理ペインの領域を決める、表示専用の値型。
struct DiscussionInspectorLayout: Equatable {
    enum Placement: Equatable { case bottom, trailing }

    static let preferredWidth: CGFloat = 350
    let placement: Placement
    let paneFrame: CGRect

    /// 盤面と同じ座標系のSafe Area内で、縦画面なら机より下、横画面なら机より右だけを使う。
    /// 机の領域を縮めず、足りない高さは管理コンテンツ側のスクロールで補う。
    init(size: CGSize, boardFrame: CGRect, sideBySide: Bool) {
        let width = max(0, size.width)
        let height = max(0, size.height)
        placement = sideBySide ? .trailing : .bottom
        if sideBySide {
            let boardEnd = min(width, max(0, boardFrame.maxX))
            let paneWidth = Self.width(in: width - boardEnd)
            paneFrame = CGRect(x: width - paneWidth, y: 0, width: paneWidth, height: height)
        } else {
            let boardEnd = min(height, max(0, boardFrame.maxY))
            paneFrame = CGRect(x: 0, y: boardEnd, width: width, height: height - boardEnd)
        }
    }

    /// 横長領域では従来の推奨幅を上限とし、盤面を除いた空き幅を超えないようにする。
    static func width(in availableWidth: CGFloat) -> CGFloat {
        min(preferredWidth, max(0, availableWidth))
    }
}

/// Safe Area とフッターを除いた利用可能領域から、盤面と情報欄の寸法を決定する。
/// CO人数・日付・選択役職は入力にしないため、対戦中の操作で盤面が移動しない。
struct DiscussionDashboardLayout: Equatable {
    static let spacing: CGFloat = 8
    static let preferredControlsHeight: CGFloat = 140

    let sideBySide: Bool
    let sectionSpacing: CGFloat
    let detailsSpacing: CGFloat
    let boardSize: CGSize
    let detailsSize: CGSize
    let controlsHeight: CGFloat
    let resultsHeight: CGFloat

    /// 縦長では机を上、横長で十分な幅がある場合は机を左に配置する。
    /// 操作欄の高さを必要に応じて縮め、結果表のスクロール領域も確保する。
    init(size: CGSize) {
        let width = max(0, size.width)
        let height = max(0, size.height)
        let wide = width >= 440 && width >= height
        sideBySide = wide
        // 画面が非常に狭い場合でも負のフレーム寸法を作らない。
        let gap = min(Self.spacing, wide ? width : height)
        sectionSpacing = gap
        let minimumResults = min(108, height * 0.22)
        if wide {
            let boardWidth = (width - gap) * 0.5
            boardSize = CGSize(width: boardWidth, height: height)
            detailsSize = CGSize(width: width - gap - boardWidth, height: height)
        } else {
            // 机そのものは BoardLayout の4:3。外側の状態表示用余白も確保する。
            let preferredBoardHeight = width * 0.90
            let reserveControls = min(Self.preferredControlsHeight, height * 0.30)
            let reserveGap = min(Self.spacing, max(0, height - gap))
            let availableBoardHeight = max(0, height - gap - reserveControls - minimumResults - reserveGap)
            let boardHeight = min(preferredBoardHeight, availableBoardHeight)
            boardSize = CGSize(width: width, height: boardHeight)
            detailsSize = CGSize(width: width, height: max(0, height - gap - boardHeight))
        }
        let detailsGap = min(Self.spacing, detailsSize.height)
        detailsSpacing = detailsGap
        controlsHeight = min(Self.preferredControlsHeight,
                             max(0, detailsSize.height - minimumResults - detailsGap))
        resultsHeight = max(0, detailsSize.height - controlsHeight - detailsGap)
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

/// 対戦の状態から独立した結果表の個人設定。100%は新しいコンパクトな標準寸法を表す。
enum DiscussionResultDisplaySettings {
    static let zoomKey = "discussion.results.zoomPercent"
    static let defaultZoom = 100
    static let zoomRange = 80...160
    static let zoomStep = 10

    /// 保存済みの不正な倍率も安全な範囲に補正し、負の寸法や極端な拡大を防ぐ。
    static func clampedZoom(_ percent: Int) -> Int {
        min(zoomRange.upperBound, max(zoomRange.lowerBound, percent))
    }

    /// ピンチ開始時の倍率に、ジェスチャー全体の倍率を適用する。途中値を累積しない。
    static func magnifiedZoom(_ percent: Int, factor: CGFloat) -> Int {
        guard factor.isFinite, factor > 0 else { return clampedZoom(percent) }
        let scaled = CGFloat(clampedZoom(percent)) * factor
        let safe = min(CGFloat(zoomRange.upperBound), max(CGFloat(zoomRange.lowerBound), scaled))
        return Int(safe.rounded())
    }

    /// VoiceOverの代替操作では一定間隔で増減し、上限・下限を超えない。
    static func adjustedZoom(_ percent: Int, increasing: Bool) -> Int {
        clampedZoom(clampedZoom(percent) + (increasing ? zoomStep : -zoomStep))
    }
}

/// 文字とセルの寸法を同じ倍率で変換する。盤面やタイマーの寸法はこの型に含めない。
struct DiscussionResultTableMetrics: Equatable {
    let scale: CGFloat

    /// 標準の値を基準に、読み取れる範囲で同一倍率を適用する。
    init(zoomPercent: Int) {
        scale = CGFloat(DiscussionResultDisplaySettings.clampedZoom(zoomPercent)) / 100
    }

    var cellWidth: CGFloat { 40 * scale }
    /// 11ptの全角文字約2文字と余白を基準に、判定者列をコンパクトにする。
    var titleWidth: CGFloat { 28 * scale }
    var rowHeight: CGFloat { 28 * scale }
    var fontSize: CGFloat { 11 * scale }
    var statusFontSize: CGFloat { 9 * scale }
    /// 日付行は他の行と同じ高さにする。
    var headerHeight: CGFloat { rowHeight }

    /// 日付の下に役職行を固定し、次の役職見出しが近づいたら押し出す。
    /// indexは日付行を除いた行番号。縦方向の移動量だけを補正し、横の列はそのまま揃える。
    func stickyHeaderOffset(index: Int, nextIndex: Int?, scrollY: CGFloat) -> CGFloat {
        let offset = max(0, scrollY - CGFloat(index) * rowHeight)
        guard let nextIndex else { return offset }
        return min(offset, max(0, CGFloat(nextIndex - index - 1) * rowHeight))
    }

    /// 固定レイヤーの実際のY位置（日付直下を0とする）。
    /// スクロールのバウンス時も自然な移動量を使い、見出し同士は重ねない。
    func roleHeaderY(index: Int, nextIndex: Int?, originY: CGFloat) -> CGFloat {
        CGFloat(index) * rowHeight + originY
            + stickyHeaderOffset(index: index, nextIndex: nextIndex, scrollY: -originY)
    }

    /// 小さな画面・回転途中では固定見出しが全領域を占有しないよう制限する。
    func frozenSize(in available: CGSize) -> CGSize {
        CGSize(width: min(titleWidth, max(0, available.width * 0.45)),
               height: min(headerHeight, max(0, available.height * 0.5)))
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
    let dayCount: Int

    /// 最新日までの列を生成する。過去の記録も欠落させず、対戦開始時は最低1日分を表示する。
    init(rows: [DiscussionResultRow], latestDay: Int) {
        let recordedDay = rows.flatMap { $0.values.keys }.filter { $0 > 0 }.map { ($0 + 1) / 2 }.max() ?? 1
        let days = max(1, latestDay, recordedDay)
        dayCount = days
        self.rows = rows.map { row in
            /// 同じ行内の値を取得し、未入力の場合は既定の文字を返す。
            func cell(_ column: Int, _ span: Int = 1, _ fallback: String = "") -> DiscussionGridCell {
                DiscussionGridCell(column: column, span: span, text: row.values[column] ?? fallback)
            }
            var result = [cell(0, 1, row.title)]
            for day in 1...days {
                let column = day * 2 - 1
                switch row.id {
                case .days:
                    result.append(cell(column, 2, "\(day)日目"))
                case .hang:
                    result.append(cell(column, 2))
                case .killed:
                    // GJ・1人・未確定は1セル、実際に2人の死亡記録がある日だけ分割する。
                    if row.values[column + 1] != nil {
                        result.append(cell(column))
                        result.append(cell(column + 1))
                    } else {
                        result.append(cell(column, 2))
                    }
                case .roleHeader(let role):
                    result.append(cell(column, 1, role == .hunter ? "護衛先" : "対象"))
                    result.append(cell(column + 1, 1, role == .hunter ? "メモ" : "結果"))
                default:
                    result.append(cell(column))
                    result.append(cell(column + 1))
                }
            }
            return DiscussionGridRow(id: row.id, cells: result, status: row.status, isWithdrawn: row.isWithdrawn)
        }
    }
}
