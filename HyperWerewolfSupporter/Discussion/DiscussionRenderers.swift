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

/// 結果表だけのピンチ倍率を保存し、左上のヘルプから操作方法を確認できるようにする。
struct DiscussionResultPanel: View {
    let grid: DiscussionGridProjection
    let selectedDay: Int
    @Binding var zoomPercent: Int
    let identifierPrefix: String
    @GestureState private var pinchScale: CGFloat = 1
    @State private var showsHelp = false

    /// 保存された倍率設定を親画面と共有する。ヘルプやピンチの途中状態は表のみに保持する。
    init(grid: DiscussionGridProjection, selectedDay: Int, zoomPercent: Binding<Int>, identifierPrefix: String) {
        self.grid = grid
        self.selectedDay = selectedDay
        self._zoomPercent = zoomPercent
        self.identifierPrefix = identifierPrefix
    }

    /// ジェスチャー途中も文字とセルを同じ倍率で再計算し、確定時だけ保存する。
    private var zoom: Int {
        DiscussionResultDisplaySettings.magnifiedZoom(zoomPercent, factor: pinchScale)
    }

    /// 1本指の縦横スクロールを残し、2本指のピンチを同時認識する。
    var body: some View {
        DiscussionResultTableView(
            grid: grid,
            selectedDay: selectedDay,
            metrics: DiscussionResultTableMetrics(zoomPercent: zoom),
            identifierPrefix: identifierPrefix
        ) {
            helpButton
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            MagnificationGesture()
                .updating($pinchScale) { scale, state, _ in state = scale }
                .onEnded { scale in
                    zoomPercent = DiscussionResultDisplaySettings.magnifiedZoom(zoomPercent, factor: scale)
                }
        )
        .onAppear {
            zoomPercent = DiscussionResultDisplaySettings.clampedZoom(zoomPercent)
        }
        .alert("結果表の操作方法", isPresented: $showsHelp) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text("2本指を広げると拡大、つまむと縮小できます。倍率は次の対戦にも引き継がれます。")
        }
    }

    /// 青い丸の？はヘルプ専用。VoiceOverでも拡大縮小できるよう追加操作を提供する。
    private var helpButton: some View {
        Button {
            showsHelp = true
        } label: {
            Image(systemName: "questionmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.blue)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("結果表の操作方法")
        .accessibilityValue("\(zoom)パーセント")
        .accessibilityHint("2本指で拡大縮小できます")
        .accessibilityIdentifier(identifierPrefix + ".help")
        .accessibilityAction(named: Text("拡大")) {
            zoomPercent = DiscussionResultDisplaySettings.adjustedZoom(zoomPercent, increasing: true)
        }
        .accessibilityAction(named: Text("縮小")) {
            zoomPercent = DiscussionResultDisplaySettings.adjustedZoom(zoomPercent, increasing: false)
        }
    }
}

/// スクロール内容の実測原点を、スクロール外に置く固定レイヤーへ伝える。
private struct DiscussionResultScrollOriginKey: PreferenceKey {
    static var defaultValue = CGPoint.zero

    static func reduce(value: inout CGPoint, nextValue: () -> CGPoint) {
        value = nextValue()
    }
}

/// 日付と左端列はスクロールの外側に描画する。役職見出しも同じ固定レイヤーで
/// スクロール原点から表示位置を求め、次の見出しが来たら押し出す。
struct DiscussionResultTableView<Corner: View>: View {
    let grid: DiscussionGridProjection
    let selectedDay: Int
    let metrics: DiscussionResultTableMetrics
    let identifierPrefix: String
    let corner: Corner
    @State private var scrollOrigin = CGPoint.zero
    @Namespace private var viewportSpace

    init(grid: DiscussionGridProjection, selectedDay: Int, metrics: DiscussionResultTableMetrics,
         identifierPrefix: String, @ViewBuilder corner: () -> Corner) {
        self.grid = grid
        self.selectedDay = selectedDay
        self.metrics = metrics
        self.identifierPrefix = identifierPrefix
        self.corner = corner()
    }

    private var dateRow: DiscussionGridRow? { grid.rows.first { $0.id == .days } }
    private var resultRows: [DiscussionGridRow] { grid.rows.filter { $0.id != .days } }
    private var daysWidth: CGFloat { metrics.cellWidth * CGFloat(grid.dayCount * 2) }

    var body: some View {
        GeometryReader { geometry in
            let fixed = metrics.frozenSize(in: geometry.size)
            let width = max(geometry.size.width, fixed.width + daysWidth)
            ZStack(alignment: .topLeading) {
                trackedScroll(fixed: fixed, viewport: geometry.size, width: width)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .accessibilityLabel("議論の結果表")
                    .accessibilityIdentifier(identifierPrefix)

                // ScrollViewの子ではなく兄弟Viewとして重ねるため、
                // スクロール自身のクリッピングや描画順序に固定見出しが影響されない。
                frozenRows(fixed: fixed, viewport: geometry.size)
                    .allowsHitTesting(false)
                frozenDate(fixed: fixed, viewport: geometry.size)
                    .allowsHitTesting(false)
                corner
                    .frame(width: fixed.width, height: fixed.height)
                    .background(Color(red: 0.95, green: 0.95, blue: 0.98))
                    .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5))
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .coordinateSpace(name: viewportSpace)
            .clipped()
        }
        .background(Color.white)
        .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.35), lineWidth: 0.5)
            .allowsHitTesting(false))
    }

    /// iOS 18以降はScrollView自身が通知するcontentOffsetを使用する。
    /// 旧OSでは従来どおりビューの座標を測る。固定レイヤーはどちらも同じ原点を参照する。
    @ViewBuilder
    private func trackedScroll(fixed: CGSize, viewport: CGSize, width: CGFloat) -> some View {
        if #available(iOS 18.0, *) {
            ScrollView([.horizontal, .vertical]) {
                scrollContent(fixed: fixed, viewport: viewport, width: width)
            }
            .onScrollGeometryChange(for: CGPoint.self) { geometry in
                CGPoint(x: -geometry.contentOffset.x - geometry.contentInsets.leading,
                        y: -geometry.contentOffset.y - geometry.contentInsets.top)
            } action: { _, origin in
                scrollOrigin = origin
            }
        } else {
            ScrollView([.horizontal, .vertical]) {
                scrollContent(fixed: fixed, viewport: viewport, width: width)
                    .background(GeometryReader { content in
                        Color.clear.preference(key: DiscussionResultScrollOriginKey.self,
                            value: content.frame(in: .named(viewportSpace)).origin)
                    })
            }
            .onPreferenceChange(DiscussionResultScrollOriginKey.self) { scrollOrigin = $0 }
        }
    }

    /// 実スクロールの内容には通常の結果セルだけを描画し、見出しの分の空間を確保する。
    private func scrollContent(fixed: CGSize, viewport: CGSize, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(width: width, height: fixed.height)
            ForEach(Array(resultRows.enumerated()), id: \.element.id) { index, row in
                HStack(spacing: 0) {
                    Color.clear.frame(width: fixed.width, height: metrics.rowHeight)
                    if !row.isHeader {
                        dayCells(row, height: metrics.rowHeight, bodyRowIndex: index)
                    }
                }
                .frame(width: width, height: metrics.rowHeight, alignment: .leading)
            }
        }
        .frame(width: width, height: max(viewport.height,
                fixed.height + CGFloat(resultRows.count) * metrics.rowHeight), alignment: .topLeading)
        .contentShape(Rectangle())
    }

    /// 通常の判定者列は縦だけ追従。役職行は横だけ追従する日付部分と、
    /// 左端に固定した役職名を同じ縦位置に描画する。
    private func frozenRows(fixed: CGSize, viewport: CGSize) -> some View {
        let rows = resultRows
        return ZStack(alignment: .topLeading) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                let naturalY = fixed.height + CGFloat(index) * metrics.rowHeight + scrollOrigin.y
                if !row.isHeader, let title = row.cells.first,
                   naturalY + metrics.rowHeight > fixed.height, naturalY < viewport.height {
                    resultCell(row, cell: title, width: fixed.width, height: metrics.rowHeight)
                        .accessibilityIdentifier(identifierPrefix + ".title.\(index)")
                        .position(x: fixed.width / 2, y: naturalY + metrics.rowHeight / 2)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if row.isHeader {
                    let nextIndex = rows.indices.dropFirst(index + 1).first { rows[$0].isHeader }
                    let y = fixed.height + metrics.roleHeaderY(index: index, nextIndex: nextIndex,
                                                               originY: scrollOrigin.y)
                    if y + metrics.rowHeight > fixed.height, y < viewport.height {
                        ZStack(alignment: .topLeading) {
                            Color.white
                            dayCells(row, height: metrics.rowHeight)
                                .position(x: fixed.width + scrollOrigin.x + daysWidth / 2,
                                          y: metrics.rowHeight / 2)
                            if let title = row.cells.first {
                                resultCell(row, cell: title, width: fixed.width, height: metrics.rowHeight)
                                    .accessibilityIdentifier(identifierPrefix + ".role.\(title.text)")
                            }
                        }
                        .frame(width: viewport.width, height: metrics.rowHeight, alignment: .topLeading)
                        .clipped()
                        .position(x: viewport.width / 2, y: y + metrics.rowHeight / 2)
                    }
                }
            }
        }
        .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
        .clipped()
    }

    /// 日付は縦位置を固定し、横スクロールだけ反映。ヘルプは別レイヤーで固定する。
    private func frozenDate(fixed: CGSize, viewport: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Color.white
            if let row = dateRow {
                dayCells(row, height: fixed.height)
                    .position(x: fixed.width + scrollOrigin.x + daysWidth / 2,
                              y: fixed.height / 2)
            }
        }
        .frame(width: viewport.width, height: fixed.height, alignment: .topLeading)
        .clipped()
    }

    private func dayCells(_ row: DiscussionGridRow, height: CGFloat, bodyRowIndex: Int? = nil) -> some View {
        HStack(spacing: 0) {
            ForEach(row.cells.filter { $0.column > 0 }) { cell in
                resultCell(row, cell: cell, width: metrics.cellWidth * CGFloat(cell.span), height: height)
                    .accessibilityIdentifier(cellIdentifier(row, cell: cell, bodyRowIndex: bodyRowIndex))
            }
        }
        .frame(width: daysWidth, height: height, alignment: .leading)
    }

    private func cellIdentifier(_ row: DiscussionGridRow, cell: DiscussionGridCell,
                                bodyRowIndex: Int?) -> String {
        if let index = bodyRowIndex { return identifierPrefix + ".body.\(index).\(cell.column)" }
        if row.id == .days { return identifierPrefix + ".day.\((cell.column + 1) / 2)" }
        return identifierPrefix + ".cell.\(row.id).\(cell.column)"
    }

    /// 日付・役職名・結果・撤回状態を文字でも識別できるようにし、役職色は視覚補助として利用する。
    private func resultCell(_ row: DiscussionGridRow, cell: DiscussionGridCell,
                            width: CGFloat, height: CGFloat) -> some View {
        let header = row.isHeader || cell.column == 0
        let selected = cell.column > 0 && (cell.column + 1) / 2 == selectedDay
        return VStack(spacing: 1) {
            Text(cell.text)
                .font(.system(size: metrics.fontSize, weight: header ? .semibold : .regular))
                .lineLimit(cell.column == 0 && row.status == nil ? 2 : 1)
                .minimumScaleFactor(0.5)
            if cell.column == 0, let status = row.status {
                Text(status)
                    .font(.system(size: metrics.statusFontSize))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
            }
        }
        .foregroundColor(row.isWithdrawn ? Color(white: 0.25) : .black)
        .frame(width: width, height: height)
        .background {
            ZStack {
                Color.white
                cellTint(row, header: header)
                if selected { Color.blue.opacity(row.id == .days ? 0.15 : 0.07) }
            }
        }
        .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    /// 役職スタイルの色を共通参照し、白に重ねて淡くする。撤回履歴を優先表示する。
    private func cellTint(_ row: DiscussionGridRow, header: Bool) -> Color {
        if row.isWithdrawn { return Color.gray.opacity(0.15) }
        guard header else { return .clear }
        switch row.id {
        case .roleHeader(let role), .claimant(let role, _):
            return DiscussionRoleStyle.color(role).opacity(0.60)
        case .hang: return Color.red.opacity(0.10)
        case .killed: return DiscussionRoleStyle.color(.werewolf).opacity(0.30)
        case .days: return Color(red: 0.95, green: 0.95, blue: 0.98)
        }
    }
}
