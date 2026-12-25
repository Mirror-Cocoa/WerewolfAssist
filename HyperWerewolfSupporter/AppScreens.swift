import SwiftUI

// 画面単位の StateObject が ViewModel の寿命を管理する。
// 既存の表示用 View は ObservedObject のまま、ナビゲーションやシートを知らない。
@MainActor
struct ParticipantRegistrationScreen: View {
    @StateObject private var viewModel = ParticipantRegistrationViewModel()

    var body: some View {
        ParticipantRegistrationView(viewModel: viewModel)
            .navigationTitle("参加者登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .navigationBarBackButtonHidden(viewModel.isEditing)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if viewModel.isEditing {
                        Button(action: viewModel.beginAdding) {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("参加者を追加")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(viewModel.isEditing ? "完了" : "追加・削除") {
                        viewModel.setEditing(!viewModel.isEditing)
                    }
                }
            }
            .onAppear { viewModel.reload() }
    }
}

@MainActor
struct PlayerSetupScreen: View {
    @StateObject private var viewModel = PlayerSetupViewModel()
    let onStart: (GameSession) -> Void
    let onBack: () -> Void

    @State private var didCheckRequirement = false
    @State private var prompt: SetupPrompt?
    @State private var returnAfterPrompt = false
    @State private var warning: SetupWarning?
    @State private var showWarning = false

    var body: some View {
        PlayerSetupView(viewModel: viewModel) {
            guard viewModel.state.canAddParticipant, prompt == nil else { return }
            prompt = .participant
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("次へ", action: start)
                    .disabled(!viewModel.state.canStart)
                    .accessibilityIdentifier("setup.next")
            }
        }
        .onAppear(perform: checkRequirement)
        .sheet(item: $prompt, onDismiss: {
            if returnAfterPrompt {
                returnAfterPrompt = false
                onBack()
            }
        }) { kind in
            SetupInputSheet(kind: kind, onSubmit: { value in
                switch kind {
                case .seatCount:
                    guard let count = Int(value) else { return false }
                    return viewModel.chooseSeatCount(count)
                case .participant:
                    return viewModel.addParticipant(name: value)
                }
            }, onClose: { accepted in
                // 人数のキャンセル・不正入力ではタイトルへ。追加は配置画面へ戻る。
                returnAfterPrompt = kind == .seatCount && !accepted
                prompt = nil
            })
            .interactiveDismissDisabled(kind == .seatCount)
        }
        .alert(warning?.title ?? "", isPresented: $showWarning, presenting: warning) { item in
            Button(item.returnToTitle ? "確認" : "OK") {
                if item.returnToTitle { onBack() }
            }
        } message: { item in
            Text(item.message)
        }
    }

    private func checkRequirement() {
        guard !didCheckRequirement else { return }
        didCheckRequirement = true
        switch viewModel.state.requirement {
        case .missingParticipants:
            presentWarning("参加者が未登録です", "「参加者を管理」から参加者を登録してください", returnToTitle: true)
        case .missingSelf:
            presentWarning("「あなた」が未登録です", "自分の名前を長押しし本人登録を行ってください", returnToTitle: true)
        case .chooseCount:
            prompt = .seatCount
        case .ready:
            break
        }
    }

    private func presentWarning(_ title: String, _ message: String, returnToTitle: Bool) {
        warning = SetupWarning(title: title, message: message, returnToTitle: returnToTitle)
        showWarning = true
    }

    private func start() {
        guard !viewModel.state.hasStarted else { return }
        guard let session = viewModel.startSession() else {
            presentWarning("参加者を確認してください", "本人を含めて指定した人数を選択してください。", returnToTitle: false)
            return
        }
        onStart(session)
    }
}

private struct SetupWarning {
    let title: String
    let message: String
    let returnToTitle: Bool
}

private enum SetupPrompt: String, Identifiable {
    case seatCount, participant
    var id: String { rawValue }
    var title: String { self == .seatCount ? "人数を入力してください" : "参加者の登録" }
    var message: String { self == .seatCount ? "4〜16までの数値" : "登録したい参加者の名前を入力してください。" }
    var placeholder: String { self == .seatCount ? "4〜16" : "参加者名" }
    var errorTitle: String { self == .seatCount ? "人数を確認してください" : "登録できません" }
    var errorMessage: String {
        self == .seatCount ? "人数は4人〜16人の間で入力してください" : "名前が空欄・重複しているか、保存できませんでした。"
    }
}

@MainActor
private struct SetupInputSheet: View {
    let kind: SetupPrompt
    let onSubmit: (String) -> Bool
    let onClose: (Bool) -> Void
    @State private var value = ""
    @State private var showError = false
    @State private var isClosing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(kind.placeholder, text: $value)
                        .keyboardType(kind == .seatCount ? .numberPad : .default)
                        .submitLabel(.done)
                        .onSubmit(submit)
                } footer: {
                    Text(kind.message)
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { close(accepted: false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", action: submit)
                        .disabled(isClosing)
                }
            }
            .alert(kind.errorTitle, isPresented: $showError) {
                Button(kind == .seatCount ? "確認" : "OK") { close(accepted: false) }
            } message: {
                Text(kind.errorMessage)
            }
        }
    }

    private func submit() {
        guard !isClosing, !showError else { return }
        if onSubmit(value) {
            close(accepted: true)
        } else {
            showError = true
        }
    }

    private func close(accepted: Bool) {
        guard !isClosing else { return }
        isClosing = true
        onClose(accepted)
    }
}

@MainActor
struct DiscussionScreen: View {
    @StateObject private var viewModel: DiscussionViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false
    @State private var isEnding = false
    let onEnd: () -> Void

    init(session: GameSession, onEnd: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: DiscussionViewModel(session: session))
        self.onEnd = onEnd
    }

    var body: some View {
        DiscussionView(viewModel: viewModel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("終了") {
                        guard !isEnding else { return }
                        isEnding = true
                        viewModel.endGame()
                        onEnd()
                    }
                    .accessibilityIdentifier("discussion.end")
                }
            }
            .onAppear {
                isVisible = true
                syncDisplay(phase: scenePhase)
            }
            .onDisappear {
                isVisible = false
                viewModel.suspendDisplayUpdates()
            }
            .onChange(of: scenePhase) { phase in
                syncDisplay(phase: phase)
            }
    }

    private func syncDisplay(phase: ScenePhase) {
        if isVisible && !isEnding && phase == .active {
            viewModel.resumeDisplayUpdates()
        } else {
            // 締切は保持し、バックグラウンド中は描画用 Timer だけを止める。
            viewModel.suspendDisplayUpdates()
        }
    }
}
