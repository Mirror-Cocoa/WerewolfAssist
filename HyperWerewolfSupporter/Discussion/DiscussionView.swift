import SwiftUI

@MainActor
struct DiscussionView: View {
    @ObservedObject var viewModel: DiscussionViewModel
    @State private var showResultLimit = false

    /// 画面の縦横と幅に応じて盤面・操作欄・結果表を配置し、吊り噛み入力のシートや上限警告を表示する。
    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 440 && geometry.size.width >= geometry.size.height {
                HStack(spacing: 8) {
                    board
                        .frame(width: max(0, (geometry.size.width - 24) * 0.50))
                    controls
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(8)
            } else {
                VStack(spacing: 8) {
                    board
                        .frame(height: max(0, (geometry.size.height - 24) * 0.44))
                    controls
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(8)
            }
        }
        .background(Color.white)
        .sheet(isPresented: Binding(get: { viewModel.dayPicker != nil },
                                    set: { if !$0 { viewModel.cancelDayPicker() } })) {
            DiscussionDayPickerHost(viewModel: viewModel)
        }
        .alert("結果表の上限", isPresented: $showResultLimit) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("占い・霊能COはそれぞれ3人まで登録できます。")
        }
    }

    /// 座席のゲーム状態を表示する盤面。結果表の上限を超えた場合は警告表示を要求する。
    private var board: some View {
        DiscussionBoardView(viewModel: viewModel, onResultLimit: { showResultLimit = true })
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
                    cells: viewModel.presentation.resultCells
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
