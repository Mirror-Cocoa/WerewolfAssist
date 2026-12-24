import UIKit

func makeDiscussionLabel(text: String, frame: CGRect) -> UILabel {
    let label = UILabel(frame: frame)
    label.text = text
    label.textAlignment = .center
    label.textColor = .black
    label.adjustsFontSizeToFitWidth = true
    label.minimumScaleFactor = 0.3
    label.isUserInteractionEnabled = false
    return label
}

// 座席の生成・表示と UUID によるヒットテスト。ゲーム状態は変更しない。
final class DiscussionBoardRenderer {
    private var seatFrames: [CGRect] = []
    private var seatIDs: [UUID] = []
    private var seatViews: [UIView] = []
    private var statusViews: [UUID: UIView] = [:]
    private var deathViews: [UUID: UIImageView] = [:]

    func layout(seats: [DiscussionSeatPresentation], outerRect: CGRect, in root: UIView,
                willRebuild: () -> Void, configureGestures: (UIView) -> Void,
                roleImage: (Role) -> UIImage?) {
        let frames = TableDrawUtil.seatFrames(positionCount: seats.count, outerRect: outerRect)
        let ids = seats.map { $0.id }
        guard frames != seatFrames || ids != seatIDs else { return }
        willRebuild()
        seatFrames = frames
        seatIDs = ids
        seatViews.forEach { $0.removeFromSuperview() }
        statusViews.values.forEach { $0.removeFromSuperview() }
        deathViews.values.forEach { $0.removeFromSuperview() }
        seatViews.removeAll()
        statusViews.removeAll()
        deathViews.removeAll()

        for (seat, frame) in zip(seats, frames) {
            let table = UIView(frame: frame)
            table.backgroundColor = UIColor(red: 230/255, green: 1, blue: 230/255, alpha: 0.9)
            table.layer.borderColor = UIColor.black.cgColor
            table.layer.borderWidth = 1
            table.addSubview(makeDiscussionLabel(text: seat.name, frame: table.bounds))
            configureGestures(table)
            root.addSubview(table)
            seatViews.append(table)

            let status = UIView(frame: statusFrame(for: frame, outer: outerRect))
            status.isUserInteractionEnabled = false
            root.addSubview(status)
            statusViews[seat.id] = status

            let death = UIImageView(frame: frame)
            death.contentMode = .scaleAspectFit
            death.alpha = 0.7
            death.isUserInteractionEnabled = false
            root.addSubview(death)
            deathViews[seat.id] = death
        }
        render(seats: seats, roleImage: roleImage)
    }

    private func statusFrame(for table: CGRect, outer: CGRect) -> CGRect {
        let size: CGFloat = 35
        var origin = CGPoint(x: table.midX - size / 2, y: table.maxY)
        if abs(table.maxY - outer.maxY) < 1 {
            origin.y = table.maxY
        } else if abs(table.minY - outer.minY) < 1 {
            origin.y = table.minY - size
        } else if abs(table.minX - outer.minX) < 1 {
            origin = CGPoint(x: table.minX - size, y: table.midY - size / 2)
        } else if abs(table.maxX - outer.maxX) < 1 {
            origin = CGPoint(x: table.maxX, y: table.midY - size / 2)
        }
        return CGRect(origin: origin, size: CGSize(width: size, height: size))
    }

    func playerID(for table: UIView) -> UUID? {
        guard let index = seatViews.firstIndex(where: { $0 === table }),
              seatIDs.indices.contains(index) else { return nil }
        return seatIDs[index]
    }

    func playerID(at point: CGPoint) -> UUID? {
        guard let table = seatViews.first(where: { $0.frame.contains(point) }) else { return nil }
        return playerID(for: table)
    }

    func render(seats: [DiscussionSeatPresentation], roleImage: (Role) -> UIImage?) {
        for seat in seats {
            guard let status = statusViews[seat.id] else { continue }
            status.subviews.forEach { $0.removeFromSuperview() }
            let hasInfo = !seat.roles.isEmpty || !seat.resultSummary.isEmpty
            status.backgroundColor = hasInfo ? .white : .gray
            status.layer.borderWidth = hasInfo ? 1 : 0
            status.layer.borderColor = UIColor.black.cgColor
            let width = status.bounds.width
            let height = status.bounds.height
            let iconHeight = seat.roles.isEmpty ? 0 : height / 2
            for (index, role) in seat.roles.enumerated() {
                let icon = UIImageView(image: roleImage(role))
                icon.frame = CGRect(x: CGFloat(index) * width / 2, y: 0, width: width / 2, height: iconHeight)
                icon.contentMode = .scaleAspectFit
                status.addSubview(icon)
            }
            if !seat.resultSummary.isEmpty {
                let label = makeDiscussionLabel(text: seat.resultSummary,
                                                frame: CGRect(x: 0, y: iconHeight, width: width, height: height - iconHeight))
                label.font = .systemFont(ofSize: 10)
                label.numberOfLines = 2
                status.addSubview(label)
            }
            if let cause = seat.deathCause {
                deathViews[seat.id]?.image = UIImage(named: cause == .hang ? "ghost" : "knife")
            } else {
                deathViews[seat.id]?.image = nil
            }
        }
    }
}

// 既存の固定サイズ結果表。表示セルを生成して、値だけを更新する。
final class DiscussionResultRenderer {
    private let resultLen: CGFloat = 29
    private var resultLabels: [Int: UILabel] = [:]

    func build(in contentView: UIView) {
        guard resultLabels.isEmpty else { return }
        for (row, title) in DiscussionResultLayout.titles.enumerated() {
            makeCell(row: row, column: 0, width: resultLen, text: title, in: contentView)
            for day in 1...GameSession.maxDay {
                let column = day * 2 - 1
                if row == 0 || row == DiscussionResultLayout.hangRow {
                    makeCell(row: row, column: column, width: resultLen * 2,
                             text: row == 0 ? "\(day)日目" : "", in: contentView)
                } else {
                    let header = row == DiscussionResultLayout.fortuneRow || row == DiscussionResultLayout.spiritRow
                    makeCell(row: row, column: column, width: resultLen, text: header ? "対象" : "", in: contentView)
                    makeCell(row: row, column: column + 1, width: resultLen, text: header ? "結果" : "", in: contentView)
                }
            }
        }
    }

    private func makeCell(row: Int, column: Int, width: CGFloat, text: String, in contentView: UIView) {
        let frame = CGRect(x: CGFloat(column) * resultLen, y: CGFloat(row) * resultLen,
                           width: width, height: resultLen)
        let cell = UIView(frame: frame)
        cell.backgroundColor = .white
        cell.layer.borderColor = UIColor.gray.cgColor
        cell.layer.borderWidth = 0.5
        let label = makeDiscussionLabel(text: text, frame: cell.bounds)
        cell.addSubview(label)
        contentView.addSubview(cell)
        resultLabels[row * DiscussionResultLayout.columnCount + column] = label
    }

    func render(cells: [DiscussionResultCell]) {
        for row in DiscussionResultLayout.dataRows {
            for column in 0..<DiscussionResultLayout.columnCount {
                if column == 0 && (row == DiscussionResultLayout.hangRow || row == DiscussionResultLayout.killedRow) { continue }
                resultLabels[row * DiscussionResultLayout.columnCount + column]?.text = ""
            }
        }
        for cell in cells {
            resultLabels[cell.row * DiscussionResultLayout.columnCount + cell.column]?.text = cell.text
        }
    }
}
