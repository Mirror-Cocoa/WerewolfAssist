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

    /// フッター専用の役職アイコン。盤面の短い漢字バッジとは分離し、選択操作を視覚的に識別しやすくする。
    static func toolbarIcon(_ role: Role) -> String {
        switch role {
        case .fortune: return "🔮"
        case .spirit: return "👻"
        case .hunter: return "🪓"
        case .sharer: return "🤝"
        case .madman: return "🤡"
        case .werewolf: return "🐺"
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
    let onManageCO: (UUID) -> Void

    private struct DragPreview {
        let id: UUID
        let location: CGPoint
    }
    @GestureState private var drag: DragPreview? = nil
    @GestureState private var pressedSeat: UUID? = nil

    // GestureState は中断時にもリセットされる。操作の経過は State に保持し、終了時に消去する。
    private struct ActiveTouch {
        let id: UUID
        let token = UUID()
        var touch: DiscussionSeatTouch

        /// 押下ごとの一意なID。移動・消費でnilに変わり、待機タスクを自動キャンセルする。
        var holdToken: UUID? {
            touch.hasMoved || touch.longPressRecognized ? nil : token
        }
    }
    @State private var activeTouch: ActiveTouch?
    // ジェスチャーのイベント時刻や端末の壁時計と混ぜず、押下・待機・解放を同一の単調時計で測る。
    private let holdClock = ContinuousClock()

    /// 座席の描画・状態表示・ジェスチャーをUUID単位で結び付ける。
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
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(seat.seatNumber.map { viewModel.name(of: seat.id) + "、" + $0 }
                                                     ?? viewModel.name(of: seat.id)))
                            .accessibilityValue(Text(statusDescription(seat)))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("discussion.seat.\(seat.id.uuidString)")
                            .accessibilityAction { tap(seat.id) }
                            .accessibilityAction(named: Text("COを管理")) { onManageCO(seat.id) }
                            // 座席サイズのアクセシビリティ要素を作ってから盤面上に配置する。
                            .position(x: slot.frame.midX, y: slot.frame.midY)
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
            .onChange(of: pressedSeat) { id in
                // OSによる入力中断など、onEndedが呼ばれない場合も操作をリセットする。
                if id == nil { activeTouch = nil }
            }
            .task(id: activeTouch?.holdToken) { [token = activeTouch?.holdToken] in
                await openCOWhenHeld(token: token)
            }
        }
    }

    /// 名前を保持しつつ、必要な座席には判定記号と共通の短い番号を表示する。
    private func seatLabel(_ seat: DiscussionSeatPresentation) -> some View {
        ZStack {
            Rectangle()
                .fill(Color(red: 0.90, green: 1, blue: 0.90))
            VStack(spacing: 0) {
                if let number = seat.seatNumber {
                    Text(number)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                Text(seat.name)
                    .font(.system(size: seat.seatNumber == nil ? 15 : 11))
                    .lineLimit(1)
                    .minimumScaleFactor(0.35)
            }
            .foregroundColor(.black)
            .padding(.horizontal, 1)
            .zIndex(seat.seatNumber == nil ? 0 : 1)
            if let cause = seat.deathCause {
                Image(cause == .hang ? "ghost" : "knife")
                    .resizable()
                    .scaledToFit()
                    .opacity(0.7)
            }
        }
        .overlay(Rectangle().strokeBorder(Color.black, lineWidth: 0.8))
    }

    /// 現役COと撤回済みCOを区別し、撤回済み判定を含む情報を表示する。
    private func status(_ seat: DiscussionSeatPresentation) -> some View {
        let hasInfo = !seat.roles.isEmpty || !seat.withdrawnRoles.isEmpty || !seat.resultSummary.isEmpty
        return VStack(spacing: 1) {
            if !seat.roles.isEmpty {
                HStack(spacing: 1) {
                    ForEach(seat.roles.indices, id: \.self) { index in
                        DiscussionRoleBadge(role: seat.roles[index])
                    }
                }
            }
            if !seat.withdrawnRoles.isEmpty {
                Text("撤:" + seat.withdrawnRoles.map { DiscussionRoleStyle.symbol($0) }.joined())
                    .font(.system(size: 10))
                    .foregroundColor(.gray)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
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

    /// 読み上げでも現役COと撤回済みCOを区別できるようにする。
    private func statusDescription(_ seat: DiscussionSeatPresentation) -> String {
        var parts = seat.roles.map { DiscussionRoleStyle.name($0) + " CO" }
        parts += seat.withdrawnRoles.map { DiscussionRoleStyle.name($0) + " 撤回済み" }
        if let cause = seat.deathCause { parts.append(cause == .hang ? "吊り" : "噛み") }
        if !seat.resultSummary.isEmpty { parts.append(seat.resultSummary) }
        return parts.joined(separator: "、")
    }

    /// 通常タップは従来どおり選択中の操作を実行する。
    private func tap(_ id: UUID) {
        viewModel.tapSeat(id)
    }

    /// 1つのジェスチャーでタップ・長押し・ドラッグを判定し、複数の認識器の競合を防ぐ。
    /// 長押しは押下中の非同期タスクで確定し、離した後はCOを二重登録しない。
    private func seatGesture(slot: DiscussionBoardSlot, layout: DiscussionBoardLayout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("discussionBoard"))
            .updating($pressedSeat) { _, state, _ in
                state = slot.id
            }
            .updating($drag) { value, state, _ in
                let moved = activeTouch?.touch.hasMoved == true
                    || hypot(value.translation.width, value.translation.height) >= DiscussionSeatTouch.movementThreshold
                if moved, activeTouch?.touch.longPressRecognized != true, viewModel.canDrag(from: slot.id) {
                    state = DragPreview(id: slot.id, location: value.location)
                }
            }
            .onChanged { value in
                var contact = activeTouch?.id == slot.id ? activeTouch : nil
                if contact == nil {
                    contact = ActiveTouch(id: slot.id, touch: DiscussionSeatTouch(startedAt: holdClock.now))
                }
                contact?.touch.recordMovement(value.translation)
                activeTouch = contact
            }
            .onEnded { value in
                guard var contact = activeTouch, contact.id == slot.id else { return }
                activeTouch = nil
                switch contact.touch.finish(at: holdClock.now, translation: value.translation) {
                case .tap:
                    tap(slot.id)
                case .ignored:
                    break
                case .drag:
                    if let target = layout.playerID(at: value.location) {
                        viewModel.dropFortune(from: slot.id, to: target)
                    }
                }
            }
    }

    /// 同じ指の押下が続き、移動しきい値を超えていなければ、設定された長押し時間（0.5秒）の経過時点で管理ペインを開く。
    /// task(id:) は指を離す・ドラッグする・画面が破棄されるとキャンセルされる。
    /// 待機完了時にも押下IDと現在のジェスチャー状態を確認し、古い入力による誤表示を防ぐ。
    private func openCOWhenHeld(token: UUID?) async {
        guard let token, let initial = activeTouch, initial.holdToken == token else { return }
        do {
            // 同一の単調時計の期限まで待つ。イベントのDateとDate()の差で待機値を計算しない。
            try await holdClock.sleep(until: initial.touch.deadline, tolerance: .zero)
        } catch {
            return
        }
        guard !Task.isCancelled, var contact = activeTouch, contact.holdToken == token,
              pressedSeat == contact.id, contact.touch.recognizeLongPress(at: holdClock.now) else { return }
        // 先に消費済みへ遷移し、ペイン表示による入力中断やその後の指の移動・解放で再実行しない。
        activeTouch = contact
        onManageCO(contact.id)
    }

}

struct DiscussionResultTableView: View, Equatable {
    let grid: DiscussionGridProjection
    private let cellWidth: CGFloat = 46
    private let titleWidth: CGFloat = 90
    private let cellHeight: CGFloat = 36

    /// 行IDで描画し、CO者の人数・撤回履歴に合わせて表を伸縮させる。
    /// 撤回済みの行はグレーと文言の両方で区別する。
    var body: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(spacing: 0) {
                ForEach(grid.rows) { row in
                    HStack(spacing: 0) {
                        ForEach(row.cells) { cell in
                            let header = row.isHeader || cell.column == 0
                            VStack(spacing: 1) {
                                Text(cell.text)
                                    .font(.system(size: 13, weight: header ? .semibold : .regular))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                if cell.column == 0, let status = row.status {
                                    Text(status)
                                        .font(.system(size: 10))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                }
                            }
                            .foregroundColor(row.isWithdrawn ? .secondary : .black)
                            .frame(width: cell.column == 0 ? titleWidth : cellWidth * CGFloat(cell.span),
                                   height: cellHeight)
                            .background(row.isWithdrawn ? Color.gray.opacity(0.15) :
                                         header ? Color(red: 0.95, green: 0.95, blue: 0.98) : Color.white)
                            .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5))
                        }
                    }
                }
            }
        }
        .background(Color.white)
        .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.35), lineWidth: 0.5))
        .accessibilityLabel("議論の結果表")
        .accessibilityIdentifier("discussion.results")
    }
}
