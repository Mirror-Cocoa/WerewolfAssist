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

/// 結果表の操作だけを受け持つ。倍率・操作欄の表示は親画面の個人設定へ反映する。
struct DiscussionResultPanel: View {
    let grid: DiscussionGridProjection
    let selectedDay: Int
    @Binding var zoomPercent: Int
    @Binding var showsZoomControls: Bool
    /// 通常表・全画面表は同時に階層へ存在しうるため、各表示の操作対象を区別する。
    let identifierPrefix: String
    let onExpand: (() -> Void)?

    /// 保存された不正な値も表示やボタンの有効判定には使用しない。
    private var zoom: Int { DiscussionResultDisplaySettings.clampedZoom(zoomPercent) }

    /// 操作欄を非表示にしても、固定された左上メニューから操作欄の表示と倍率変更ができる。
    /// 高さが足りない回転・小型画面では操作欄を一時省略し、表の閲覧を優先する。
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                if showsZoomControls && geometry.size.height >= 132 {
                    // 操作欄の候補を同時に生成せず、子要素固有の識別子を維持する。
                    Group {
                        if geometry.size.width >= 180 {
                            zoomControls
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) { zoomControls }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .frame(height: 44)
                }
                DiscussionResultTableView(
                    grid: grid,
                    selectedDay: selectedDay,
                    metrics: DiscussionResultTableMetrics(zoomPercent: zoom),
                    identifierPrefix: identifierPrefix
                ) {
                    resultsMenu
                }
            }
        }
        .onAppear {
            if zoomPercent != zoom { zoomPercent = zoom }
        }
    }

    /// 見た目は小さくし、各ボタンのタップ領域は44ptを確保する。
    private var zoomControls: some View {
        HStack(spacing: 0) {
            zoomButton("minus", label: "結果表を縮小", identifier: "zoomOut",
                       enabled: zoom > DiscussionResultDisplaySettings.zoomRange.lowerBound) {
                changeZoom(increasing: false)
            }
            Text("\(zoom)%")
                .font(.system(size: 12).monospacedDigit())
                .foregroundColor(.black)
                // 静的な表示は値属性ではなく、表示と同じ倍率を含む読み上げラベルで伝える。
                .accessibilityLabel("結果表の倍率 \(zoom)パーセント")
                .accessibilityIdentifier(identifierPrefix + ".zoom")
            zoomButton("plus", label: "結果表を拡大", identifier: "zoomIn",
                       enabled: zoom < DiscussionResultDisplaySettings.zoomRange.upperBound) {
                changeZoom(increasing: true)
            }
            zoomButton("arrow.counterclockwise", label: "結果表を標準倍率に戻す",
                       identifier: "resetZoom",
                       enabled: zoom != DiscussionResultDisplaySettings.defaultZoom) {
                zoomPercent = DiscussionResultDisplaySettings.defaultZoom
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// 大きなタップ領域と小さなアイコンを分離し、読み上げ時も操作が判別できるようにする。
    private func zoomButton(_ symbol: String, label: String, identifier: String,
                            enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(enabled ? .blue : .gray)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifierPrefix + "." + identifier)
    }

    /// 標準倍率から一定間隔で増減する。通常・全画面の両方が同じ保存値を使う。
    private func changeZoom(increasing: Bool) {
        zoomPercent = DiscussionResultDisplaySettings.adjustedZoom(zoom, increasing: increasing)
    }

    /// 操作欄を隠したときや高さが足りないときにも、ここで再表示・倍率変更・全画面化を行える。
    private var resultsMenu: some View {
        Menu {
            if let onExpand {
                Button(action: onExpand) {
                    Label("結果表を全画面表示", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .accessibilityIdentifier(identifierPrefix + ".expand")
            }
            Button {
                showsZoomControls.toggle()
            } label: {
                Label(showsZoomControls ? "倍率操作欄を非表示" : "倍率操作欄を表示",
                      systemImage: showsZoomControls ? "eye.slash" : "eye")
            }
            .accessibilityIdentifier(identifierPrefix + ".toggleZoomControls")
            Button { changeZoom(increasing: false) } label: {
                Label("縮小（\(zoom)%）", systemImage: "minus")
            }
            .disabled(zoom <= DiscussionResultDisplaySettings.zoomRange.lowerBound)
            Button { changeZoom(increasing: true) } label: {
                Label("拡大（\(zoom)%）", systemImage: "plus")
            }
            .disabled(zoom >= DiscussionResultDisplaySettings.zoomRange.upperBound)
            Button { zoomPercent = DiscussionResultDisplaySettings.defaultZoom } label: {
                Label("標準倍率に戻す", systemImage: "arrow.counterclockwise")
            }
            .disabled(zoom == DiscussionResultDisplaySettings.defaultZoom)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.blue)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("結果表の表示設定")
        .accessibilityIdentifier(identifierPrefix + ".menu")
    }
}

/// スクロール領域から読み取った内容の原点を見出しに伝える。座標はこの表の内部だけで共有する。
private struct DiscussionResultScrollOriginKey: PreferenceKey {
    static var defaultValue = CGPoint.zero

    /// 1つのスクロールコンテンツの最新の座標を使用する。
    static func reduce(value: inout CGPoint, nextValue: () -> CGPoint) {
        value = nextValue()
    }
}

/// 見出しを実際のスクロール領域から分けて固定する。
/// 右下の二方向スクロールだけが正本となり、日付列・判定者列は同じオフセットに追従する。
struct DiscussionResultTableView<Corner: View>: View {
    let grid: DiscussionGridProjection
    let selectedDay: Int
    let metrics: DiscussionResultTableMetrics
    let identifierPrefix: String
    let corner: Corner
    @State private var scrollOrigin = CGPoint.zero
    @Namespace private var scrollSpace

    /// 左上セルは操作メニューなどを受け取り、履歴のスクロールとは独立して表示する。
    /// 識別子は通常表と全画面表で分離し、読み上げ・テストから表示中の表を指定できるようにする。
    init(grid: DiscussionGridProjection, selectedDay: Int, metrics: DiscussionResultTableMetrics,
         identifierPrefix: String, @ViewBuilder corner: () -> Corner) {
        self.grid = grid
        self.selectedDay = selectedDay
        self.metrics = metrics
        self.identifierPrefix = identifierPrefix
        self.corner = corner()
    }

    /// 日付ヘッダーと結果行を分けて、同じ行を重複描画しない。
    private var dateRow: DiscussionGridRow? { grid.rows.first { $0.id == .days } }
    private var resultRows: [DiscussionGridRow] { grid.rows.filter { $0.id != .days } }

    /// 1回のスクロール操作で横・縦が同時に動き、日付と判定者の対応を見失わない。
    var body: some View {
        GeometryReader { geometry in
            let fixed = metrics.frozenSize(in: geometry.size)
            let contentWidth = max(0, geometry.size.width - fixed.width)
            let contentHeight = max(0, geometry.size.height - fixed.height)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    corner
                        .frame(width: fixed.width, height: fixed.height)
                        .background(Color(red: 0.95, green: 0.95, blue: 0.98))
                        .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.25), lineWidth: 0.5))
                    dateHeader(width: contentWidth, height: fixed.height)
                }
                HStack(spacing: 0) {
                    titleColumn(width: fixed.width, height: contentHeight)
                    scrollingResults(width: contentWidth, height: contentHeight)
                        .frame(width: contentWidth, height: contentHeight)
                }
            }
        }
        .background(Color.white)
        .overlay(Rectangle().strokeBorder(Color.gray.opacity(0.35), lineWidth: 0.5)
            .allowsHitTesting(false))
    }

    /// 日付ヘッダーは横方向にだけ結果欄の座標へ追従し、縦スクロールでは動かさない。
    private func dateHeader(width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            if let row = dateRow {
                ForEach(row.cells.filter { $0.column > 0 }) { cell in
                    resultCell(row, cell: cell, width: metrics.cellWidth * CGFloat(cell.span),
                               height: height)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .offset(x: scrollOrigin.x)
        .frame(width: width, height: height, alignment: .leading)
        .clipped()
        .accessibilityIdentifier(identifierPrefix + ".days")
    }

    /// 判定者の固定列は縦方向にだけ結果欄へ追従し、横スクロールでは動かさない。
    private func titleColumn(width: CGFloat, height: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(resultRows) { row in
                if let cell = row.cells.first {
                    resultCell(row, cell: cell, width: width, height: metrics.rowHeight)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .offset(y: scrollOrigin.y)
        .frame(width: width, height: height, alignment: .top)
        .clipped()
        .accessibilityIdentifier(identifierPrefix + ".claimants")
    }

    /// セルを共通の行高・列幅で描画し、固定見出しと同じ座標系に合わせる。
    private func scrollingResults(width: CGFloat, height: CGFloat) -> some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(spacing: 0) {
                ForEach(resultRows) { row in
                    HStack(spacing: 0) {
                        ForEach(row.cells.filter { $0.column > 0 }) { cell in
                            resultCell(row, cell: cell, width: metrics.cellWidth * CGFloat(cell.span),
                                       height: metrics.rowHeight)
                        }
                    }
                }
            }
            // 日数が少なくコンテンツが狭い場合も、上/左端から描画して固定見出しと揃える。
            .frame(minWidth: width, minHeight: height, alignment: .topLeading)
            .background(GeometryReader { geometry in
                Color.clear.preference(key: DiscussionResultScrollOriginKey.self,
                                       value: geometry.frame(in: .named(scrollSpace)).origin)
            })
        }
        .coordinateSpace(name: scrollSpace)
        .onPreferenceChange(DiscussionResultScrollOriginKey.self) { origin in
            scrollOrigin = origin
        }
        .accessibilityLabel("議論の結果表")
        .accessibilityIdentifier(identifierPrefix)
    }

    /// 日付・役職名・結果・撤回状態を文字でも識別できるようにし、役職色は視覚補助として利用する。
    private func resultCell(_ row: DiscussionGridRow, cell: DiscussionGridCell,
                            width: CGFloat, height: CGFloat) -> some View {
        let header = row.isHeader || cell.column == 0
        let selected = cell.column > 0 && (cell.column + 1) / 2 == selectedDay
        return VStack(spacing: 1) {
            Text(cell.text)
                .font(.system(size: metrics.fontSize, weight: header ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if cell.column == 0, let status = row.status {
                Text(status)
                    .font(.system(size: metrics.statusFontSize))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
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
