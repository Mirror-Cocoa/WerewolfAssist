import SwiftUI

@MainActor
struct DiscussionView: View {
    @ObservedObject var viewModel: DiscussionViewModel
    @Binding var coEditorID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // 個人設定は対戦データから分離し、ゲーム終了や新規対戦でリセットしない。
    @AppStorage(DiscussionResultDisplaySettings.zoomKey)
    private var resultZoom = DiscussionResultDisplaySettings.defaultZoom
    // AppRootViewのdefaultAppStorageを使い、本番とUIテストの設定を分離する。
    @AppStorage(DiscussionTimerMode.storageKey)
    private var timerMode = DiscussionTimerMode.defaultMode

    /// Safe Area 内の本体と役職フッターを別領域に配置する。
    /// CO管理はその全体に重ねるため、開閉しても背後の盤面や結果表が再配置されない。
    var body: some View {
        GeometryReader { _ in
            VStack(spacing: 0) {
                GeometryReader { contentGeometry in
                    discussionContent(layout: DiscussionDashboardLayout(size: contentGeometry.size))
                }
                .padding(8)

                DiscussionRoleToolbar(selectedRole: viewModel.roleInput.role,
                                      onSelect: { viewModel.selectRole($0) })
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // CO管理中は背後の操作・読み上げを遮断する。
            .allowsHitTesting(coEditorID == nil)
            .accessibilityHidden(coEditorID != nil)
            .overlayPreferenceValue(DiscussionBoardRegionKey.self) { region in
                GeometryReader { geometry in
                    if let region {
                        // Anchorをここで解決し、フッターを含む同じ座標系で机の境界を求める。
                        coManagementOverlay(layout: DiscussionInspectorLayout(
                            size: geometry.size, boardFrame: geometry[region.bounds],
                            sideBySide: region.sideBySide
                        ))
                    }
                }
                .allowsHitTesting(coEditorID != nil)
            }
        }
        .background(Color.white)
        .onAppear { viewModel.setTimerMode(timerMode) }
        .onChange(of: timerMode) { mode in viewModel.setTimerMode(mode) }
        .sheet(isPresented: Binding(get: { viewModel.deathDraft != nil },
                                    set: { if !$0 { viewModel.cancelDayDeaths() } })) {
            DiscussionDayDeathsHost(viewModel: viewModel)
        }
    }

    /// 縦長の端末は上下、iPadなどの横長の領域では左右に配置する。
    /// レイアウトは画面寸法から決め、選択役職や結果表の内容には依存させない。
    @ViewBuilder
    private func discussionContent(layout: DiscussionDashboardLayout) -> some View {
        if layout.sideBySide {
            HStack(spacing: layout.sectionSpacing) {
                positionedBoard(layout: layout)
                details(layout: layout)
            }
        } else {
            VStack(spacing: layout.sectionSpacing) {
                positionedBoard(layout: layout)
                details(layout: layout)
            }
        }
    }

    /// 実際に配置された盤面全体（座席の状態欄を含む）の境界を、上位のオーバーレイに伝える。
    /// フッターの高さを推測したり盤面の計算を二重に実行したりせず、回転や文字サイズの変化にも追従する。
    private func positionedBoard(layout: DiscussionDashboardLayout) -> some View {
        board
            .frame(width: layout.boardSize.width, height: layout.boardSize.height)
            .anchorPreference(key: DiscussionBoardRegionKey.self, value: .bounds) { bounds in
                DiscussionBoardRegion(bounds: bounds, sideBySide: layout.sideBySide)
            }
    }

    /// 縦長では下端、横長では右端に同じ管理コンテンツを重ねる。
    /// 完了で閉じるまでは背景操作を遮断するが、盤面は遮蔽せずその寸法も変更しない。
    private func coManagementOverlay(layout: DiscussionInspectorLayout) -> some View {
        let trailing = layout.placement == .trailing
        return ZStack(alignment: trailing ? .trailing : .bottom) {
            if let playerID = coEditorID {
                Color.black.opacity(0.06)
                    .accessibilityHidden(true)
                    .transition(.opacity)

                COManagementPane(viewModel: viewModel, playerID: playerID, onDone: {
                    setCOEditor(nil)
                })
                .frame(width: layout.paneFrame.width, height: layout.paneFrame.height)
                .background(Color(uiColor: .systemBackground))
                .overlay(alignment: trailing ? .leading : .top) {
                    Rectangle()
                        .fill(Color(uiColor: .separator))
                        .frame(width: trailing ? 1 : nil, height: trailing ? nil : 1)
                        .accessibilityHidden(true)
                }
                .shadow(color: .black.opacity(0.15), radius: 8,
                        x: trailing ? -3 : 0, y: trailing ? 0 : -3)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("co.pane")
                .id(playerID)
                .transition(reduceMotion ? .opacity : .move(edge: trailing ? .trailing : .bottom))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(coEditorID != nil)
    }

    /// 座席のゲーム状態を表示し、長押しで指定参加者のCO管理を開く。
    private var board: some View {
        DiscussionBoardView(viewModel: viewModel, onManageCO: { id in
            guard viewModel.deathDraft == nil, !viewModel.claims(for: id).isEmpty else { return }
            setCOEditor(id)
        })
    }

    /// 選択参加者を切り替える唯一の経路。モデルや対戦の時間管理には影響させない。
    private func setCOEditor(_ playerID: UUID?) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            coEditorID = playerID
        }
    }

    /// 操作欄と結果表の高さを独立して確保する。行数が増えても盤面やフッターの寸法は変わらない。
    private func details(layout: DiscussionDashboardLayout) -> some View {
        VStack(spacing: layout.detailsSpacing) {
            ScrollView(.vertical) {
                VStack(spacing: 4) {
                    timerControls
                    statusControls
                    actionControls
                }
                .padding(.horizontal, 1)
            }
            .frame(height: layout.controlsHeight)
            .accessibilityIdentifier("discussion.controls")

            resultPanel
                .frame(height: layout.resultsHeight)
        }
        .frame(width: layout.detailsSize.width, height: layout.detailsSize.height)
        .clipped()
    }

    /// 結果表のみをピンチで拡大縮小し、ゲーム進行や盤面の寸法に影響させない。
    private var resultPanel: some View {
        DiscussionResultPanel(
            grid: DiscussionGridProjection(rows: viewModel.presentation.resultRows,
                                           latestDay: viewModel.presentation.latestDay),
            selectedDay: viewModel.currentDay,
            zoomPercent: $resultZoom,
            identifierPrefix: "discussion.results"
        )
    }

    /// 現在の役職だけを示す。日付操作はナビゲーションバーに移動した。
    private var statusControls: some View {
        HStack(spacing: 6) {
            Text(viewModel.roleInput.role == .none
                 ? "役職を選択"
                 : DiscussionRoleStyle.name(viewModel.roleInput.role) + " モード")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .accessibilityIdentifier("discussion.mode")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44)
    }

    /// 1行のままモード切替・開始・一時停止・停止を提供する。残り時間調整はカウントダウン時のみ表示する。
    private var timerControls: some View {
        HStack(spacing: 6) {
            Button(action: viewModel.toggleTimer) {
                Image(systemName: viewModel.timer.isRunning ? "pause.fill" : "play.fill")
                    .frame(width: 32, height: 30)
            }
            .accessibilityLabel(viewModel.timer.isRunning ? "一時停止" : "開始")
            .accessibilityIdentifier("discussion.timer.toggle")
            Button(action: viewModel.stopTimer) {
                Image(systemName: "stop.fill")
                    .frame(width: 32, height: 30)
            }
            .accessibilityLabel("停止")
            .accessibilityIdentifier("discussion.timer.stop")
            Button {
                let mode = viewModel.timer.mode.other
                timerMode = mode
                viewModel.setTimerMode(mode)
            } label: {
                HStack(spacing: 3) {
                    Text(viewModel.timer.shortText)
                        .font(.system(size: 18, weight: .semibold, design: .monospaced))
                        .foregroundColor(.black)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.timer.mode.title)
            .accessibilityValue("\(viewModel.timer.seconds)秒")
            .accessibilityHint("タップで\(viewModel.timer.mode.other.title)に切り替え")
            .accessibilityIdentifier("discussion.timer.mode")

            if viewModel.timer.mode == .countdown {
                Stepper(value: Binding(get: { viewModel.timer.seconds },
                                       set: { viewModel.setRemainingSeconds($0) }),
                        in: 0...DiscussionTimerState.maximumRemainingSeconds) {
                    Text("残り時間調整")
                }
                .labelsHidden()
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("残り時間調整")
                .accessibilityIdentifier("discussion.timer.adjust")
            }
        }
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
    }

    /// 選択中の役職に応じたCO・結果入力を表示する。未選択でも同じ高さの領域を確保する。
    private var actionControls: some View {
        HStack(spacing: 6) {
            if viewModel.roleInput.role == .none {
                Text("下の役職を選択して入力")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity)
            } else {
                ForEach([DiscussionAction.co] + viewModel.roleInput.resultActions, id: \.rawValue) { action in
                    actionButton(action)
                }
            }
        }
        .frame(minHeight: 44)
    }

    /// 入力モードの可否と選択状態を表し、実際の処理は従来のViewModelへ委譲する。
    private func actionButton(_ action: DiscussionAction) -> some View {
        let enabled = action == .co || viewModel.resultsEnabled
        let selected = action == viewModel.roleInput.action
        return Button { viewModel.selectAction(action) } label: {
            Text(action.rawValue)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(!enabled ? .secondary : .primary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(selected && enabled ? Color.cyan.opacity(0.30) : Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(selected && enabled ? Color.blue : Color.gray.opacity(0.35),
                                      lineWidth: selected && enabled ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("discussion.action.\(action.rawValue)")
    }

}

/// 盤面の実際の境界と、本体で決定した上下/左右の配置を一緒に通知する。
private struct DiscussionBoardRegion {
    let bounds: Anchor<CGRect>
    let sideBySide: Bool
}

/// 子Viewで測った盤面の境界を親のoverlayへ渡す。状態の書き戻しが不要なためレイアウトの循環を作らない。
private struct DiscussionBoardRegionKey: PreferenceKey {
    static var defaultValue: DiscussionBoardRegion? { nil }

    /// 有効な盤面の境界を採用する。回転中などで存在しない子のnilは上書きに使わない。
    static func reduce(value: inout DiscussionBoardRegion?, nextValue: () -> DiscussionBoardRegion?) {
        if let region = nextValue() { value = region }
    }
}

/// 画面遷移ではなく役職の入力モードを選ぶ固定フッター。
/// Safe Area 内の独立した領域に配置し、役職が多いときは横方向にスクロールする。
@MainActor
private struct DiscussionRoleToolbar: View {
    let selectedRole: Role
    let onSelect: (Role) -> Void
    @ScaledMetric(relativeTo: .caption) private var minimumItemWidth: CGFloat = 60
    @ScaledMetric(relativeTo: .caption) private var preferredItemHeight: CGFloat = 56

    /// 結果表とは別のスクロール領域に、既存の役職配列を順番に並べる。
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            GeometryReader { geometry in
                let roles = DiscussionRoleStyle.roles
                let count = CGFloat(max(1, roles.count))
                let spacing: CGFloat = 6
                let available = max(0, geometry.size.width - 16 - spacing * (count - 1))
                let itemWidth = max(minimumItemWidth, min(104, available / count))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: spacing) {
                        ForEach(roles, id: \.self) { role in
                            roleButton(role)
                                .frame(width: itemWidth, height: itemHeight)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(minWidth: geometry.size.width)
                }
                .accessibilityIdentifier("discussion.roleToolbar")
            }
            .frame(height: itemHeight)
            .padding(.vertical, 4)
        }
        .background(Color(uiColor: .systemBackground))
    }

    /// 大きい文字設定でもフッターが画面全体を消費しないよう、必要な範囲で高さを確保する。
    private var itemHeight: CGFloat { min(84, max(56, preferredItemHeight)) }

    /// 役職を絵文字・名称・選択枠で表す。読み上げには絵文字ではなく役職名を使用する。
    private func roleButton(_ role: Role) -> some View {
        let selected = role == selectedRole
        return Button { onSelect(role) } label: {
            VStack(spacing: 2) {
                Text(DiscussionRoleStyle.toolbarIcon(role))
                    .font(.system(size: 23))
                    .frame(width: 28, height: 28)
                    .background(DiscussionRoleStyle.color(role), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityHidden(true)
                Text(DiscussionRoleStyle.name(role))
                    .font(.caption.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundColor(selected ? .blue : .primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(selected ? Color.blue.opacity(0.10) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.blue.opacity(0.55) : Color.clear, lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DiscussionRoleStyle.name(role))
        .accessibilityIdentifier("discussion.role.\(role)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 今回の未確定値と個人設定を分離し、保存成功時だけ翌日進行の選択を保存する。
@MainActor
private struct DiscussionDayDeathsHost: View {
    @ObservedObject var viewModel: DiscussionViewModel
    @AppStorage(DayDeathPreferences.advanceKey) private var savedAdvance = DayDeathPreferences.defaultAdvance

    /// 1枚のシートで昼・夜の両方を編集する。キャンセルでモデルと個人設定を変更しない。
    var body: some View {
        if let draft = viewModel.deathDraft {
            let canAdvance = viewModel.canAdvanceDeaths(for: draft.day)
            DiscussionDayDeathsView(initial: draft,
                                    candidates: viewModel.deathCandidates(for: draft.day),
                                    canAdvance: canAdvance,
                                    initialAdvance: savedAdvance,
                                    error: viewModel.deathRecordingError,
                                    onSave: { value, advance in
                                        guard viewModel.finishDayDeaths(value, advance: advance) else { return }
                                        if canAdvance { savedAdvance = advance }
                                    },
                                    onCancel: viewModel.cancelDayDeaths)
        }
    }
}

/// UUID単位のチェック選択をまとめた画面。表示名や一覧のインデックスは永続状態にしない。
@MainActor
private struct DiscussionDayDeathsView: View {
    let candidates: [Player]
    let canAdvance: Bool
    let error: (DayDeathDraft, Bool) -> String?
    let onSave: (DayDeathDraft, Bool) -> Void
    let onCancel: () -> Void
    @State private var draft: DayDeathDraft
    @State private var advance: Bool

    /// 過去の日の編集では保存済みの設定を変更せず、今回の日付進行を無効にする。
    init(initial: DayDeathDraft, candidates: [Player], canAdvance: Bool,
         initialAdvance: Bool, error: @escaping (DayDeathDraft, Bool) -> String?,
         onSave: @escaping (DayDeathDraft, Bool) -> Void, onCancel: @escaping () -> Void) {
        self.candidates = candidates
        self.canAdvance = canAdvance
        self.error = error
        self.onSave = onSave
        self.onCancel = onCancel
        _draft = State(initialValue: initial)
        _advance = State(initialValue: canAdvance && initialAdvance)
    }

    /// 吊り・噛みを1つの一覧で指定し、長い名前でも省略せずに選択できる。
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Day \(draft.day) の吊り・翌朝（Day \(draft.day + 1)）の死亡を記録します。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    if canAdvance {
                        Toggle("記録後に翌日へ進む", isOn: $advance)
                            .accessibilityIdentifier("dayDeaths.advance")
                    }
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("吊り").font(.headline)
                            choice("未記録", selected: draft.hang == .unrecorded,
                                   id: "dayDeaths.hang.unrecorded") { draft.hang = .unrecorded }
                            choice("吊りなし", selected: draft.hang == .noDeath,
                                   id: "dayDeaths.hang.none") { draft.hang = .noDeath }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("噛み（最大2人）").font(.headline)
                            choice("未記録", selected: draft.nightVictims == nil,
                                   id: "dayDeaths.night.unrecorded") { draft.nightVictims = nil }
                            choice("死亡なし（GJ等）", selected: draft.nightVictims == [],
                                   id: "dayDeaths.night.none") { draft.nightVictims = [] }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Divider()
                    HStack {
                        Text("参加者").frame(maxWidth: .infinity, alignment: .leading)
                        Text("吊り").frame(width: 52)
                        Text("噛み").frame(width: 52)
                    }
                    .font(.subheadline.weight(.semibold))
                    ForEach(candidates, id: \.id) { player in
                        HStack(spacing: 4) {
                            Text(player.name)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            check("\(player.name) を吊り", selected: draft.hang.playerID == player.id,
                                  id: "dayDeaths.hang.\(player.id)") {
                                draft.hang = draft.hang.playerID == player.id ? .unrecorded : .player(player.id)
                            }
                            .disabled(draft.nightVictims?.contains(player.id) == true)
                            check("\(player.name) を噛み", selected: draft.nightVictims?.contains(player.id) == true,
                                  id: "dayDeaths.night.\(player.id)") { toggleNight(player.id) }
                                .disabled(draft.hang.playerID == player.id ||
                                          ((draft.nightVictims?.count ?? 0) >= 2 &&
                                           draft.nightVictims?.contains(player.id) != true))
                        }
                        Divider()
                    }
                    if candidates.isEmpty {
                        Text("選択可能な参加者がいません。").foregroundColor(.secondary)
                    }
                    Text("2人目の噛みは夜間に複数の死亡があった場合のみ選択してください。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if let message = error(draft, advance) {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(.red)
                            .accessibilityIdentifier("dayDeaths.error")
                    }
                }
                .padding()
            }
            .accessibilityIdentifier("dayDeaths.list")
            .navigationTitle("Day \(draft.day) 死亡記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", action: onCancel)
                        .accessibilityIdentifier("dayDeaths.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(draft, advance) }
                        .disabled(error(draft, advance) != nil)
                        .accessibilityIdentifier("dayDeaths.save")
                }
            }
        }
    }

    /// 選択状態を記号と読み上げで示す。文字・余白を含む行全体がタップ領域。
    private func choice(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(selected ? "選択済み" : "未選択")
        .accessibilityIdentifier(id)
    }

    /// 参加者行の2列で独立したチェック領域を確保し、誤タップを抑える。
    private func check(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: selected ? "checkmark.square.fill" : "square")
                .font(.title3)
                .frame(width: 52, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(selected ? "選択済み" : "未選択")
        .accessibilityIdentifier(id)
    }

    /// 最後の対象を外しただけでは死亡なしを確定しない。明示選択を要求する。
    private func toggleNight(_ id: UUID) {
        var selected = draft.nightVictims ?? []
        if selected.contains(id) {
            selected.removeAll { $0 == id }
        } else {
            guard selected.count < 2 else { return }
            selected.append(id)
        }
        draft.nightVictims = selected.isEmpty ? nil : selected
    }
}

@MainActor
private struct COManagementPane: View {
    @ObservedObject var viewModel: DiscussionViewModel
    let playerID: UUID
    let onDone: () -> Void
    @State private var pendingDelete: Role?
    @State private var showDeleteConfirmation = false
    @State private var showError = false

    /// 完了ボタンを固定し、役職ごとの操作と履歴だけを縦スクロールできるようにする。
    var body: some View {
        VStack(spacing: 0) {
            header
                .layoutPriority(1)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    let claims = viewModel.claims(for: playerID)
                    ForEach(claims, id: \.role) { claim in
                        claimSection(claim)
                    }
                    if claims.isEmpty {
                        Text("登録されたCOはありません。")
                            .foregroundColor(.secondary)
                            .padding(.vertical, 12)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("co.content")
            .background(Color(uiColor: .systemGroupedBackground))
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .alert("誤登録を削除しますか？", isPresented: $showDeleteConfirmation) {
            Button("削除", role: .destructive) {
                if let role = pendingDelete {
                    applyChange(viewModel.deleteCO(playerID: playerID, role: role))
                }
                pendingDelete = nil
            }
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("この役職のCO履歴と、その人がこの役職で入力した全日分の結果を削除します。他の役職・判定者の結果は保持されます。")
        }
        .alert("変更できません", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("有効なCOは1人につき2役職までです。現在のCO状態を確認してください。")
        }
    }

    /// 長い名前でも完了ボタンが押せる固定ヘッダーを構成する。
    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(viewModel.name(of: playerID) + " のCO管理")
                .font(.headline)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("完了", action: onDone)
                .buttonStyle(.borderedProminent)
                .fixedSize()
                .accessibilityIdentifier("co.done")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 役職ごとのCO状態、操作、宣言・撤回履歴を一つのカードとして表示する。
    /// 横幅いっぱいのボタンは文字のない余白を含めてタップ対象にする。
    private func claimSection(_ claim: RoleCO) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                DiscussionRoleBadge(role: claim.role)
                    .frame(width: 25, height: 25)
                    .accessibilityHidden(true)
                Text(DiscussionRoleStyle.name(claim.role) + (claim.isActive ? "・CO中" : "・撤回済み"))
                    .font(.subheadline.weight(.semibold))
            }
            if claim.isActive {
                Button {
                    applyChange(viewModel.withdrawCO(playerID: playerID, role: claim.role))
                } label: {
                    Text("COを撤回する")
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(COActionButtonStyle())
                .accessibilityIdentifier("co.withdraw.\(claim.role)")
            } else {
                Button {
                    applyChange(viewModel.reactivateCO(playerID: playerID, role: claim.role))
                } label: {
                    Text("再COする")
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(COActionButtonStyle())
                .accessibilityIdentifier("co.reactivate.\(claim.role)")
            }
            Button(role: .destructive) {
                pendingDelete = claim.role
                showDeleteConfirmation = true
            } label: {
                Text("誤登録として削除する")
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(COActionButtonStyle(destructive: true))
            .accessibilityIdentifier("co.delete.\(claim.role)")

            if let history = claim.history, !history.isEmpty {
                Text(history.map { "\($0.day)日目：\($0.isActive ? "CO" : "撤回")" }.joined(separator: " → "))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(claim.isActive ? "撤回しても過去の結果は保持されます。" :
                "撤回済みの結果を確認できます。再COすると結果入力ができます。")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("co.note.\(claim.role)")
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    /// モデルが操作を拒否した場合にのみ警告を出し、元の状態を表示する。
    private func applyChange(_ accepted: Bool) {
        if !accepted { showError = true }
    }
}

/// CO管理の操作領域と背景の寸法を一致させ、ScrollView内でも余白を含む行全体を押せるようにする。
private struct COActionButtonStyle: ButtonStyle {
    var destructive = false

    /// 標準のborderedスタイルに描画領域とヒット領域の決定を委ねず、同じ矩形に揃える。
    /// 文字が折り返されても最小44ptのタップ領域と押下時の視覚フィードバックを維持する。
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(destructive ? .red : .accentColor)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                destructive ? Color.red.opacity(0.15) : Color(uiColor: .tertiarySystemFill),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}
