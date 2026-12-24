import SwiftUI

@MainActor
struct DiscussionView: View {
    @ObservedObject var viewModel: DiscussionViewModel
    @State private var showResultLimit = false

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

    private var board: some View {
        DiscussionBoardView(viewModel: viewModel, onResultLimit: { showResultLimit = true })
    }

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

    private var timerControls: some View {
        HStack(spacing: 6) {
            Button(action: viewModel.toggleTimer) {
                Image(systemName: viewModel.timer.isRunning ? "pause.fill" : "play.fill")
                    .frame(width: 32, height: 30)
            }
            .accessibilityLabel(viewModel.timer.isRunning ? "一時停止" : "開始")
            Button(action: viewModel.stopTimer) {
                Image(systemName: "stop.fill")
                    .frame(width: 32, height: 30)
            }
            .accessibilityLabel("停止")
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

    var body: some View {
        NavigationView {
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
        .navigationViewStyle(.stack)
    }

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
