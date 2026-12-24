import SwiftUI

enum DiscussionRoleStyle {
    static let roles: [Role] = [.fortune, .spirit, .hunter, .sharer, .madman, .werewolf]

    static func symbol(_ role: Role) -> String {
        switch role {
        case .fortune: return "占"
        case .spirit: return "霊"
        case .hunter: return "狩"
        case .sharer: return "共"
        case .madman: return "狂"
        case .werewolf: return "狼"
        case .none: return ""
        }
    }

    static func name(_ role: Role) -> String {
        switch role {
        case .fortune: return "占い師"
        case .spirit: return "霊能者"
        case .hunter: return "狩人"
        case .sharer: return "共有者"
        case .madman: return "狂人"
        case .werewolf: return "人狼"
        case .none: return "未選択"
        }
    }

    static func color(_ role: Role) -> Color {
        switch role {
        case .fortune: return Color(red: 0.96, green: 0.81, blue: 0.96)
        case .spirit: return Color(red: 0.80, green: 0.97, blue: 0.98)
        case .hunter: return Color(red: 0.88, green: 0.98, blue: 0.70)
        case .sharer: return Color(red: 0.98, green: 0.98, blue: 0.69)
        case .madman: return Color(red: 0.95, green: 0.63, blue: 0.63)
        case .werewolf: return Color(red: 0.79, green: 0.63, blue: 0.96)
        case .none: return .clear
        }
    }
}

struct DiscussionRoleBadge: View {
    let role: Role
    var selected = false

    var body: some View {
        Text(DiscussionRoleStyle.symbol(role))
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(.black)
            .minimumScaleFactor(0.45)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DiscussionRoleStyle.color(role))
            .overlay(Rectangle().strokeBorder(selected ? Color.blue : Color.black.opacity(0.7),
                                               lineWidth: selected ? 2.5 : 0.7))
    }
}

@MainActor
struct DiscussionBoardView: View {
    @ObservedObject var viewModel: DiscussionViewModel
    let onResultLimit: () -> Void

    private struct DragPreview {
        let id: UUID
        let location: CGPoint
    }
    @GestureState private var drag: DragPreview? = nil

    var body: some View {
        GeometryReader { geometry in
            let seats = viewModel.presentation.seats
            let layout = DiscussionBoardLayout(size: geometry.size, ids: seats.map { $0.id })
            ZStack(alignment: .topLeading) {
                Rectangle()
                    .fill(Color(red: 0.85, green: 0.84, blue: 0.97))
                    .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 1))
                    .frame(width: layout.table.width, height: layout.table.height)
                    .position(x: layout.table.midX, y: layout.table.midY)
                    .accessibilityHidden(true)

                ForEach(layout.slots) { slot in
                    if let seat = seats.first(where: { $0.id == slot.id }) {
                        status(seat)
                            .frame(width: slot.statusFrame.width, height: slot.statusFrame.height)
                            .position(x: slot.statusFrame.midX, y: slot.statusFrame.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                        seatLabel(seat)
                            .frame(width: slot.frame.width, height: slot.frame.height)
                            .contentShape(Rectangle())
                            .gesture(seatGesture(slot: slot, layout: layout))
                            .position(x: slot.frame.midX, y: slot.frame.midY)
                            .accessibilityLabel(Text(viewModel.name(of: seat.id)))
                            .accessibilityValue(Text(statusDescription(seat)))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { tap(seat.id) }
                    }
                }
                if let preview = drag,
                   let seat = seats.first(where: { $0.id == preview.id }),
                   let slot = layout.slots.first(where: { $0.id == preview.id }) {
                    seatLabel(seat)
                        .frame(width: slot.frame.width, height: slot.frame.height)
                        .opacity(0.85)
                        .position(preview.location)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .coordinateSpace(name: "discussionBoard")
            .clipped()
        }
    }

    private func seatLabel(_ seat: DiscussionSeatPresentation) -> some View {
        ZStack {
            Rectangle()
                .fill(Color(red: 0.90, green: 1, blue: 0.90))
            Text(seat.name)
                .font(.system(size: 15))
                .foregroundColor(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .padding(.horizontal, 1)
            if let cause = seat.deathCause {
                Image(cause == .hang ? "ghost" : "knife")
                    .resizable()
                    .scaledToFit()
                    .opacity(0.7)
            }
        }
        .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 0.8))
    }

    private func status(_ seat: DiscussionSeatPresentation) -> some View {
        let hasInfo = !seat.roles.isEmpty || !seat.resultSummary.isEmpty
        return VStack(spacing: 1) {
            if !seat.roles.isEmpty {
                HStack(spacing: 1) {
                    ForEach(seat.roles.indices, id: \.self) { index in
                        DiscussionRoleBadge(role: seat.roles[index])
                    }
                }
            }
            if !seat.resultSummary.isEmpty {
                Text(seat.resultSummary)
                    .font(.system(size: 10))
                    .foregroundColor(.black)
                    .lineLimit(2)
                    .minimumScaleFactor(0.4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(hasInfo ? Color.white : Color.gray)
        .overlay(Rectangle().strokeBorder(hasInfo ? Color.black : Color.clear, lineWidth: 0.6))
    }

    private func statusDescription(_ seat: DiscussionSeatPresentation) -> String {
        var parts = seat.roles.map { DiscussionRoleStyle.name($0) + " CO" }
        if let cause = seat.deathCause { parts.append(cause == .hang ? "吊り" : "噛み") }
        if !seat.resultSummary.isEmpty { parts.append(seat.resultSummary) }
        return parts.joined(separator: "、")
    }

    private func tap(_ id: UUID) {
        if viewModel.tapSeat(id) == .resultLimit { onResultLimit() }
    }

    // 占いドラッグとタップを排他的に認識。プレビューは終了・中断で自動的に消える。
    private func seatGesture(slot: DiscussionBoardSlot, layout: DiscussionBoardLayout) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("discussionBoard"))
            .exclusively(before: TapGesture())
            .updating($drag) { value, state, _ in
                if case .first(let movement) = value, viewModel.canDrag(from: slot.id) {
                    state = DragPreview(id: slot.id, location: movement.location)
                }
            }
            .onEnded { value in
                switch value {
                case .first(let movement):
                    if let target = layout.playerID(at: movement.location) {
                        viewModel.dropFortune(from: slot.id, to: target)
                    }
                case .second:
                    tap(slot.id)
                }
            }
    }
}

struct DiscussionResultTableView: View, Equatable {
    let grid: DiscussionGridProjection
    private let cellWidth: CGFloat = 46
    private let cellHeight: CGFloat = 27

    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            VStack(spacing: 0) {
                ForEach(grid.rows.indices, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(grid.rows[row]) { cell in
                            let header = row == 0 || row == DiscussionResultLayout.fortuneRow
                                || row == DiscussionResultLayout.spiritRow || cell.column == 0
                            Text(cell.text)
                                .font(.system(size: 13, weight: header ? .semibold : .regular))
                                .foregroundColor(.black)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .frame(width: cellWidth * CGFloat(cell.span), height: cellHeight)
                                .background(header ? Color(red: 0.95, green: 0.95, blue: 0.98) : Color.white)
                                .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.75), lineWidth: 0.5))
                        }
                    }
                }
            }
        }
        .background(Color.white)
        .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.8), lineWidth: 1))
        .accessibilityLabel("議論の結果表")
    }
}
