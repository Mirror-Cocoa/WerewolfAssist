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
                        .allowsHitTesting(false)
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
    @State private var showHunterDiary = false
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
        .sheet(isPresented: $showHunterDiary) {
            HunterDiarySheet(viewModel: viewModel, playerID: playerID)
        }
        .alert("誤登録を削除しますか？", isPresented: $showDeleteConfirmation) {
            Button("削除", role: .destructive) {
                if let role = pendingDelete {
                    applyChange(viewModel.deleteCO(playerID: playerID, role: role))
                }
                pendingDelete = nil
            }
            Button("キャンセル", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("この役職のCO履歴と、その人がこの役職で入力した全日分の結果・日記・メモを削除します。他の役職・判定者の結果は保持されます。")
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
                    .accessibilityIdentifier("co.status.\(claim.role)")
            }
            if claim.role == .hunter {
                actionButton("狩人日記を開く", identifier: "co.hunterDiary") {
                    showHunterDiary = true
                }
            }
            actionButton(claim.isActive ? "COを撤回する" : "再COする",
                         identifier: claim.isActive ? "co.withdraw.\(claim.role)" : "co.reactivate.\(claim.role)") {
                toggleCO(claim)
            }
            actionButton("誤登録として削除する", identifier: "co.delete.\(claim.role)", destructive: true) {
                pendingDelete = claim.role
                showDeleteConfirmation = true
            }

            contradictionDetails(for: claim.role)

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

    /// 盤面の警告からCO管理を開けば、該当役職の根拠を報告日・対象の実名とともに確認できる。
    /// 通常のCO操作の順序やヒット領域を変更せず、警告のないカードは従来の表示を維持する。
    @ViewBuilder
    private func contradictionDetails(for role: Role) -> some View {
        let warnings = viewModel.presentation.contradictions.filter {
            $0.claimantID == playerID && $0.role == role
        }
        ForEach(warnings.indices, id: \.self) { index in
            let warning = warnings[index]
            VStack(alignment: .leading, spacing: 4) {
                Text(warning.shortLabel)
                    .font(.subheadline.weight(.semibold))
                Text(warning.explanation)
                Text(warning.evidence.map {
                    "\($0.day)日目：\(viewModel.name(of: $0.targetID)) 黒"
                }.joined(separator: "、"))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("co.contradiction.\(role).\(index)")
        }
    }

    /// ButtonStyleの外側ではなくButton自身のラベルに描画・タップ領域を定義する。
    /// 文字以外の余白も含めて最小44ptの矩形を標準のButtonとして操作できるようにする。
    private func actionButton(_ title: String, identifier: String, destructive: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            Text(title)
                .foregroundColor(destructive ? .red : .accentColor)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(
                    destructive ? Color.red.opacity(0.15) : Color(uiColor: .tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    /// 現在のCO状態に対応する操作だけを実行し、モデルへの到達と受理結果をDebugログに残す。
    private func toggleCO(_ claim: RoleCO) {
        #if DEBUG
        print("[CO管理] action=\(claim.isActive ? "withdraw" : "reactivate") role=\(claim.role)")
        #endif
        let accepted = claim.isActive
            ? viewModel.withdrawCO(playerID: playerID, role: claim.role)
            : viewModel.reactivateCO(playerID: playerID, role: claim.role)
        #if DEBUG
        print("[CO管理] accepted=\(accepted) role=\(claim.role)")
        #endif
        applyChange(accepted)
    }

    /// モデルが操作を拒否した場合にのみ警告を出し、元の状態を表示する。
    private func applyChange(_ accepted: Bool) {
        if !accepted { showError = true }
    }
}

/// 狩人CO管理から開く日記。編集内容は保存まで対戦の正本を更新しない。
@MainActor
private struct HunterDiarySheet: View {
    @ObservedObject var viewModel: DiscussionViewModel
    let playerID: UUID
    @Environment(\.dismiss) private var dismiss
    // テンプレート変更は次戦でも使う個人設定。報告自体には記録時の文言を保持する。
    @AppStorage(DiscussionMemoTemplates.storageKey) private var templateText = DiscussionMemoTemplates.defaultText
    @State private var day: Int
    @State private var claim: GuardClaim?
    @State private var note: String
    @State private var selectedChips: [String]
    @State private var original: GuardReport
    @State private var pendingDay: Int?
    @State private var showDiscard = false
    @State private var showClear = false
    @State private var showError = false
    @State private var showTemplates = false
    @State private var templateDraft = ""

    /// 表示日の前夜を開く。通常村の初日は1日目から記録できる。
    init(viewModel: DiscussionViewModel, playerID: UUID) {
        self.viewModel = viewModel
        self.playerID = playerID
        let initialDay = max(1, viewModel.currentDay - 1)
        let report = viewModel.guardReport(from: playerID, nightDay: initialDay)
            ?? GuardReport(from: playerID, nightDay: initialDay, claim: nil, note: "", chips: [])
        _day = State(initialValue: initialDay)
        _claim = State(initialValue: report.claim)
        _note = State(initialValue: report.note)
        _selectedChips = State(initialValue: report.chips)
        _original = State(initialValue: report)
    }

    /// 撤回済みの証言は保持し、日記から再COを暗黙に行わない。
    private var editable: Bool {
        viewModel.claims(for: playerID).contains { $0.role == .hunter && $0.isActive }
    }

    /// 編集と保存済みデータを比較し、未保存の破棄を防ぐ。
    private var draft: GuardReport {
        GuardReport(from: playerID, nightDay: day, claim: claim, note: note, chips: selectedChips)
    }
    private var dirty: Bool { draft != original }

    /// 現在の選択候補とこの記録だけに残る旧文言を分離し、候補に復活させない。
    private var chips: [String] { GuardNoteTemplates.normalized(templateText) }
    private var historicalChips: [String] {
        GuardNoteTemplates.historical(selectedChips, templates: chips)
    }

    /// 日付ごとの一覧、座席順の候補、メモを一つの画面にまとめる。
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.name(of: playerID) + (editable ? "（狩人CO）" : "（撤回済み・閲覧専用）"))
                        .font(.headline)
                    historyTable
                    Divider()
                    if editable { editor } else { readOnlyDetail }
                }
                .padding()
            }
            .navigationTitle("🛡️ 狩人日記")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { requestClose() }
                        .accessibilityIdentifier("hunter.close")
                }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") { save() }
                            .disabled(!dirty || viewModel.guardReportError(draft) != nil)
                            .accessibilityIdentifier("hunter.save")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(dirty)
        .alert("未保存の変更を破棄しますか？", isPresented: $showDiscard) {
            Button("破棄", role: .destructive) {
                if let next = pendingDay { load(next) } else { dismiss() }
                pendingDay = nil
            }
            Button("キャンセル", role: .cancel) { pendingDay = nil }
        }
        .alert("この夜の記録を削除しますか？", isPresented: $showClear) {
            Button("削除", role: .destructive) {
                let empty = GuardReport(from: playerID, nightDay: day, claim: nil, note: "", chips: [])
                if viewModel.saveGuardReport(empty) { load(day) } else { showError = true }
            }
            Button("キャンセル", role: .cancel) {}
        } message: { Text("護衛先・定型句・メモをすべて削除します。") }
        .alert("保存できません", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: { Text(viewModel.guardReportError(draft) ?? "現在のCO状態を確認してください。") }
    }

    /// 各夜の記録を比較し、矛盾のある行には警告を常設する。
    private var historyTable: some View {
        VStack(spacing: 1) {
            HStack {
                Text("夜").frame(width: 58, alignment: .leading)
                Text("護衛先").frame(maxWidth: .infinity, alignment: .leading)
                Text("メモ").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.weight(.semibold))
            .padding(8)
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            ForEach(1...viewModel.presentation.latestDay, id: \.self) { night in
                let report = viewModel.guardReport(from: playerID, nightDay: night)
                let warnings = report.map { viewModel.guardWarnings(for: $0) } ?? []
                Button {
                    if night != day { requestDay(night) }
                } label: {
                    HStack(spacing: 6) {
                        Text("\(night)日目").frame(width: 58, alignment: .leading)
                        Text(claimText(report?.claim)).frame(maxWidth: .infinity, alignment: .leading)
                        Text(memoText(report)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        if !warnings.isEmpty {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                                .accessibilityLabel(warnings.map(\.rawValue).joined(separator: "、"))
                        }
                    }
                    .font(.subheadline)
                    .foregroundColor(.primary)
                    .padding(8)
                    .frame(minHeight: 44)
                    .background(night == day ? Color.accentColor.opacity(0.14) : Color(uiColor: .secondarySystemBackground))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("hunter.day.\(night)")
                .accessibilityAddTraits(night == day ? .isSelected : [])
            }
        }
    }

    /// 全参加者を4列の座席順で並べ、死亡者も不自然な証言として記録できる。
    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(day)日目の夜").font(.headline)
            HStack {
                choice("未報告", value: nil)
                choice("なし", value: .noGuard)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                ForEach(viewModel.guardCandidates, id: \.id) { player in
                    choice(viewModel.guardCandidateName(player.id), value: .protected(player.id),
                           fullName: player.name, dead: !player.isAlive(on: day))
                        .accessibilityIdentifier("hunter.target.\(player.id.uuidString)")
                }
            }
            if case .protected(let id)? = claim {
                Text("選択中：\(viewModel.name(of: id))").font(.caption)
            }
            warningList(draft)
            Text("メモ").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88))], spacing: 6) {
                ForEach(chips, id: \.self) { chip in
                    Button {
                        if selectedChips.contains(chip) { selectedChips.removeAll { $0 == chip } }
                        else { selectedChips.append(chip) }
                    } label: {
                        Text(chip)
                            .font(.subheadline)
                            .padding(5)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selectedChips.contains(chip) ? Color.accentColor.opacity(0.2) : Color(uiColor: .secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selectedChips.contains(chip) ? .isSelected : [])
                }
            }
            if !historicalChips.isEmpty {
                Text("旧定型句（この記録のみ）")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                ForEach(historicalChips, id: \.self) { chip in
                    Button {
                        selectedChips.removeAll { $0 == chip }
                    } label: {
                        Label(chip, systemImage: "xmark.circle")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(chip) をこの記録から解除")
                }
            }
            TextEditor(text: $note)
                .frame(minHeight: 70)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.4)))
                .accessibilityIdentifier("hunter.memo")
            Text("\(note.count) / 500")
                .font(.caption)
                .foregroundColor(note.count > 500 ? .red : .secondary)
            if let error = viewModel.guardReportError(draft) {
                Text(error).foregroundColor(.red).font(.caption)
            }
            Button("この夜の記録を削除", role: .destructive) { showClear = true }
                .disabled(original.isEmpty)
            DisclosureGroup("定型句設定", isExpanded: $showTemplates) {
                Text("1行に1つ入力し、適用を押してください。過去の記録は変更されません。")
                    .font(.caption).foregroundColor(.secondary)
                TextEditor(text: $templateDraft)
                    .frame(minHeight: 100)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.4)))
                    .accessibilityIdentifier("hunter.templates")
                HStack {
                    Button("キャンセル") { showTemplates = false }
                    Spacer()
                    Button("定型句を適用") {
                        templateText = GuardNoteTemplates.normalized(templateDraft).joined(separator: "\n")
                        showTemplates = false
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("hunter.applyTemplates")
                }
            }
            .onChange(of: showTemplates) { expanded in
                if expanded { templateDraft = templateText }
            }
        }
    }

    /// 護衛先の選択範囲全体をタップ可能にし、死亡者を表示だけで区別する。
    private func choice(_ title: String, value: GuardClaim?, fullName: String? = nil, dead: Bool = false) -> some View {
        Button { claim = value } label: {
            VStack(spacing: 1) {
                Text(title).lineLimit(1).minimumScaleFactor(0.65)
                if dead { Text("死亡").font(.caption2).foregroundColor(.secondary) }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(claim == value ? Color.accentColor.opacity(0.25) : Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(claim == value ? Color.accentColor : Color.clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((fullName ?? title) + (dead ? "、死亡" : ""))
        .accessibilityAddTraits(claim == value ? .isSelected : [])
    }

    /// 撤回中でも選択夜のメモ全文と警告を確認できる。
    private var readOnlyDetail: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(day)日目の夜：\(claimText(claim))").font(.headline)
            Text(memoText(draft))
            warningList(draft)
        }
    }

    /// 色だけに依存せず、具体的な矛盾の理由を示す。
    @ViewBuilder private func warningList(_ report: GuardReport) -> some View {
        ForEach(viewModel.guardWarnings(for: report), id: \.rawValue) { warning in
            Label(warning.rawValue, systemImage: "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.medium))
                .foregroundColor(.orange)
        }
    }

    /// 明示的な護衛なしと未報告を区別し、詳細では名前を保持する。
    private func claimText(_ value: GuardClaim?) -> String {
        switch value {
        case .protected(let id)?: return viewModel.name(of: id)
        case .noGuard?: return "なし"
        case nil: return "未報告"
        }
    }

    /// 記録時のチップ文言と自由記述を表示する。
    private func memoText(_ report: GuardReport?) -> String {
        guard let report else { return "" }
        return (report.chips + [report.note]).filter { !$0.isEmpty }.joined(separator: "／")
    }

    /// 別の夜へ移る前に未保存の変更を確認する。
    private func requestDay(_ next: Int) {
        if dirty { pendingDay = next; showDiscard = true } else { load(next) }
    }

    /// 保存済みの値を再読込し、選択夜以外への書き込みを防ぐ。
    private func load(_ next: Int) {
        let report = viewModel.guardReport(from: playerID, nightDay: next)
            ?? GuardReport(from: playerID, nightDay: next, claim: nil, note: "", chips: [])
        day = next
        claim = report.claim
        note = report.note
        selectedChips = report.chips
        original = report
    }

    /// 警告は表示に留め、通常の保存操作で証言を記録する。構造的なエラーのみ拒否する。
    private func save() {
        if viewModel.saveGuardReport(draft) { load(day) } else { showError = true }
    }

    /// 閉じた後は元のCO管理に戻る。対戦やタイマーの状態は触らない。
    private func requestClose() {
        if dirty { pendingDay = nil; showDiscard = true } else { dismiss() }
    }
}
