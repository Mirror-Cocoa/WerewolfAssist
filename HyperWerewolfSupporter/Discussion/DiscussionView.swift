import SwiftUI

@MainActor
struct DiscussionView: View {
    @ObservedObject var viewModel: DiscussionViewModel
    @Binding var coEditorID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 議論画面を従来の領域に描画し、CO管理は右側から重なるペインとして表示する。
    /// overlay は背後のサイズ決定に参加しないため、座席や結果表が縮んだり再配置されたりしない。
    var body: some View {
        GeometryReader { geometry in
            discussionContent(size: geometry.size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(coEditorID == nil)
                .accessibilityHidden(coEditorID != nil)
                .overlay(alignment: .trailing) {
                    coManagementOverlay(availableWidth: geometry.size.width)
                }
        }
        .background(Color.white)
        .sheet(isPresented: Binding(get: { viewModel.dayPicker != nil },
                                    set: { if !$0 { viewModel.cancelDayPicker() } })) {
            DiscussionDayPickerHost(viewModel: viewModel)
        }
    }

    /// 画面の縦横と幅に応じて盤面・操作欄を配置する。ペインの状態はサイズ計算に使わない。
    @ViewBuilder
    private func discussionContent(size: CGSize) -> some View {
        if size.width >= 440 && size.width >= size.height {
            HStack(spacing: 8) {
                board
                    .frame(width: max(0, (size.width - 24) * 0.50))
                controls
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(8)
        } else {
            VStack(spacing: 8) {
                board
                    .frame(height: max(0, (size.height - 24) * 0.44))
                controls
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(8)
        }
    }

    /// 右端に管理ペインを重ねる。背後は表示したまま誤入力を防止し、完了でのみ閉じる。
    /// 画面が狭いときだけペイン自身を縮め、開閉時のアニメーションは軽減設定を尊重する。
    private func coManagementOverlay(availableWidth: CGFloat) -> some View {
        ZStack(alignment: .trailing) {
            if let playerID = coEditorID {
                Color.black.opacity(0.06)
                    .accessibilityHidden(true)
                    .transition(.opacity)

                COManagementPane(viewModel: viewModel, playerID: playerID, onDone: {
                    setCOEditor(nil)
                })
                .frame(width: DiscussionInspectorLayout.width(in: availableWidth))
                .frame(maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color(uiColor: .separator))
                        .frame(width: 1)
                        .accessibilityHidden(true)
                }
                .shadow(color: .black.opacity(0.15), radius: 8, x: -3, y: 0)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("co.pane")
                .id(playerID)
                .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .allowsHitTesting(coEditorID != nil)
    }

    /// 座席のゲーム状態を表示し、長押しで指定参加者のCO管理を開く。
    private var board: some View {
        DiscussionBoardView(viewModel: viewModel, onManageCO: { id in
            guard viewModel.dayPicker == nil, !viewModel.claims(for: id).isEmpty else { return }
            setCOEditor(id)
        })
    }

    /// 選択参加者を切り替える唯一の経路。モデルや対戦の時間管理には影響させない。
    private func setCOEditor(_ playerID: UUID?) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            coEditorID = playerID
        }
    }

    /// タイマー・日付・役職・入力操作と結果表を配置する。狭い画面でも操作部をスクロールできる構成にする。
    private var controls: some View {
        GeometryReader { geometry in
            VStack(spacing: 6) {
                // 小さい横画面でも結果表の領域を確保し、操作部分は必要に応じてスクロール。
                ScrollView(.vertical) {
                    VStack(spacing: 5) {
                        timerControls
                        calendarControls
                        roleControls
                        if viewModel.roleInput.role != .none { actionControls }
                    }
                    .padding(.horizontal, 1)
                }
                .frame(height: min(viewModel.roleInput.role == .none ? 112 : 150,
                                   max(0, geometry.size.height * 0.70)))
                DiscussionResultTableView(grid: DiscussionGridProjection(
                    rows: viewModel.presentation.resultRows
                ))
                .equatable()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// 残り時間の表示、開始・一時停止・停止・時間調整を提供し、時間処理を ViewModel に委譲する。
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
            Stepper(value: Binding(get: { viewModel.timer.seconds },
                                   set: { viewModel.setRemainingSeconds($0) }),
                    in: 0...DiscussionCountdown.maximumSeconds) {
                Text(viewModel.timer.text)
                    .font(.system(size: 18, weight: .semibold, design: .monospaced))
                    .foregroundColor(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel("残り時間 \(viewModel.timer.seconds)秒")
            }
        }
        .buttonStyle(.bordered)
    }

    /// 表示対象の日付を選択する。吊り噛み入力中は日付の変更を無効にして入力の整合性を保つ。
    private var calendarControls: some View {
        Stepper(value: Binding(get: { viewModel.currentDay },
                               set: { viewModel.requestDay($0) }), in: 1...GameSession.maxDay) {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                Text("\(viewModel.currentDay)日目")
                    .fontWeight(.semibold)
            }
            .foregroundColor(.black)
        }
        .disabled(viewModel.dayPicker != nil)
    }

    /// 役職の選択ボタンを構築し、現在選択中の役職と読み上げ情報を表示する。
    private var roleControls: some View {
        HStack(spacing: 4) {
            ForEach(DiscussionRoleStyle.roles.indices, id: \.self) { index in
                let role = DiscussionRoleStyle.roles[index]
                Button { viewModel.selectRole(role) } label: {
                    DiscussionRoleBadge(role: role, selected: role == viewModel.roleInput.role)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(DiscussionRoleStyle.name(role))
                .accessibilityIdentifier("discussion.role.\(role)")
                .accessibilityAddTraits(role == viewModel.roleInput.role ? .isSelected : [])
            }
        }
    }

    /// 選択中の役職が利用できる CO・結果入力の操作を表示する。実行可能性と選択状態を ViewModel に同期する。
    private var actionControls: some View {
        let actions = [DiscussionAction.co] + viewModel.roleInput.resultActions
        return HStack(spacing: 4) {
            ForEach(actions, id: \.rawValue) { action in
                let enabled = action == .co || viewModel.resultsEnabled
                let selected = action == viewModel.roleInput.action
                Button { viewModel.selectAction(action) } label: {
                    Text(action.rawValue)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(enabled ? .black : .secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(!enabled ? Color.gray.opacity(0.25) :
                            selected ? Color.cyan.opacity(0.38) : Color.white)
                        .overlay(Rectangle().strokeBorder(selected && enabled ? Color.blue : Color.gray,
                                                           lineWidth: selected && enabled ? 2 : 0.7))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("discussion.action.\(action.rawValue)")
            }
        }
    }
}

// 1枚のシートを2段階で更新。2枚目を重ねて表示する必要がない。
@MainActor
private struct DiscussionDayPickerHost: View {
    @ObservedObject var viewModel: DiscussionViewModel

    /// ViewModel の入力段階に合わせて吊り・噛みの入力 View を切り替える。段階が変わると選択状態を初期化する。
    var body: some View {
        if let picker = viewModel.dayPicker {
            DiscussionDayPickerView(picker: picker,
                                    onConfirm: viewModel.finishDayPicker,
                                    onCancel: viewModel.cancelDayPicker)
                .id(picker.selectingKilled)
        }
    }
}

private struct DiscussionDayPickerView: View {
    let picker: DiscussionDayPickerPresentation
    let onConfirm: ([Int]) -> Void
    let onCancel: () -> Void
    @State private var first = 0
    @State private var second = 0

    /// 当日進行に必要な対象者選択と確認・キャンセルを表示する。噛みの段階では任意の2人目も選択可能にする。
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    choice(picker.selectingKilled ? "噛み対象 1" : "吊り対象", selection: $first)
                    if picker.componentCount == 2 {
                        choice("噛み対象 2（任意）", selection: $second)
                    }
                }
                .padding()
            }
            .navigationTitle(picker.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(picker.selectingKilled ? "確定" : "次へ") {
                        onConfirm(picker.componentCount == 2 ? [first, second] : [first])
                    }
                }
            }
        }
    }

    /// 候補者のインデックスを選択するメニューを構築する。
    /// - Parameters:
    ///   - title: 対象の説明（吊り対象、噛み対象など）。
    ///   - selection: 選択中の候補インデックスとの双方向 Binding。
    /// - Returns: 候補一覧を表示する Picker。
    private func choice(_ title: String, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(picker.choices.indices, id: \.self) { index in
                Text(picker.choices[index]).tag(index)
            }
        }
        .pickerStyle(.menu)
        .frame(maxWidth: .infinity, alignment: .leading)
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
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("co.withdraw.\(claim.role)")
            } else {
                Button {
                    applyChange(viewModel.reactivateCO(playerID: playerID, role: claim.role))
                } label: {
                    Text("再COする")
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("co.reactivate.\(claim.role)")
            }
            Button(role: .destructive) {
                pendingDelete = claim.role
                showDeleteConfirmation = true
            } label: {
                Text("誤登録として削除する")
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .tint(.red)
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
