import SwiftUI
import Foundation

// 画面単位の StateObject が ViewModel の寿命を管理する。
// 既存の表示用 View は ObservedObject のまま、ナビゲーションやシートを知らない。
@MainActor
struct ParticipantRegistrationScreen: View {
    @StateObject private var viewModel: ParticipantRegistrationViewModel

    /// 名簿の保存先を受け取り、画面の寿命に対応する ViewModel を生成する。
    init(defaults: UserDefaults) {
        _viewModel = StateObject(wrappedValue: ParticipantRegistrationViewModel(defaults: defaults))
    }

    /// 参加者登録画面の内容と編集用ツールバーを構成する。初回表示・復帰時に保存済み名簿を読み込む。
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
                        .accessibilityIdentifier("participants.add")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(viewModel.isEditing ? "完了" : "追加・削除") {
                        viewModel.setEditing(!viewModel.isEditing)
                    }
                    .accessibilityIdentifier("participants.editToggle")
                }
            }
            .onAppear { viewModel.reload() }
    }
}

@MainActor
struct PlayerSetupScreen: View {
    @StateObject private var viewModel: PlayerSetupViewModel
    let onStart: (GameSession) -> Void
    let onBack: () -> Void

    @State private var didCheckRequirement = false
    @State private var prompt: SetupPrompt?
    @State private var returnAfterPrompt = false
    @State private var warning: SetupWarning?
    @State private var showWarning = false

    /// 名簿の保存先と画面遷移のコールバックを受け取り、初期配置用 ViewModel を生成する。
    init(defaults: UserDefaults, onStart: @escaping (GameSession) -> Void, onBack: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: Self.makeViewModel(defaults: defaults))
        self.onStart = onStart
        self.onBack = onBack
    }

    /// 画面の寿命に対応する ViewModel を生成する。明示的な Debug テスト起動の場合だけ初期配置の前提を用意する。
    private static func makeViewModel(defaults: UserDefaults) -> PlayerSetupViewModel {
        let model = PlayerSetupViewModel(defaults: defaults)
        #if DEBUG
        UITestFixture.current?.prepareSetup(model)
        #endif
        return model
    }

    /// 初期配置画面を構成し、参加者追加・人数入力・警告と「次へ」を状態に同期する。
    /// 人数入力に失敗・キャンセルした場合はシートが閉じた後でタイトルに戻る。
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

    /// 初期表示時に名簿・本人指定の有無を確認し、警告または人数入力を表示する。
    /// 画面の再表示で同じ入力シートが重複しないよう一度だけ実行する。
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

    /// 警告内容を設定し、SwiftUI の状態更新でアラートを表示する。
    /// - Parameters:
    ///   - title: 警告の見出し。
    ///   - message: 問題と確認してほしい内容。
    ///   - returnToTitle: 確認後にタイトルへ戻すかどうか。
    private func presentWarning(_ title: String, _ message: String, returnToTitle: Bool) {
        warning = SetupWarning(title: title, message: message, returnToTitle: returnToTitle)
        showWarning = true
    }

    /// 選択済みの参加者から対戦セッションを生成する。二重開始・生成失敗を処理し、成功時だけ Router に通知する。
    private func start() {
        guard !viewModel.state.hasStarted else { return }
        guard let session = viewModel.startSession() else {
            presentWarning("参加者を確認してください", "本人を含めて指定した人数を選択してください。", returnToTitle: false)
            return
        }
        #if DEBUG
        UITestFixture.current?.prepareResults(session)
        #endif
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
    /// SwiftUI の item シートで人数入力と参加者入力を識別するための一意なキー。
    var id: String { rawValue }
    /// 入力の種類に応じたシートの見出し。
    var title: String { self == .seatCount ? "人数を入力してください" : "参加者の登録" }
    /// 入力者に伝える人数の範囲または氏名入力の案内。
    var message: String { self == .seatCount ? "4〜16までの数値" : "登録したい参加者の名前を入力してください。" }
    /// 未入力時にテキストフィールドへ表示する入力例。
    var placeholder: String { self == .seatCount ? "4〜16" : "参加者名" }
    /// 入力検証に失敗したときに表示する警告タイトル。
    var errorTitle: String { self == .seatCount ? "人数を確認してください" : "登録できません" }
    /// 人数の範囲外、または氏名の重複・空欄・保存失敗について説明する警告文。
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

    /// 人数または参加者名を入力する SwiftUI シートを構成する。入力種別に応じてキーボードと警告を切り替える。
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(kind.placeholder, text: $value)
                        .keyboardType(kind == .seatCount ? .numberPad : .default)
                        .submitLabel(.done)
                        .onSubmit(submit)
                        .accessibilityIdentifier("setup.input")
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
                        .accessibilityIdentifier("setup.confirmInput")
                }
            }
            .alert(kind.errorTitle, isPresented: $showError) {
                Button(kind == .seatCount ? "確認" : "OK") { close(accepted: false) }
            } message: {
                Text(kind.errorMessage)
            }
        }
    }

    /// 入力内容を親画面の検証処理へ渡す。成功時は確定して閉じ、失敗時は警告を表示する。
    /// 閉じる処理中や警告表示中の重複送信は無視する。
    private func submit() {
        guard !isClosing, !showError else { return }
        if onSubmit(value) {
            close(accepted: true)
        } else {
            showError = true
        }
    }

    /// 入力シートを閉じる意図を親画面に一度だけ伝える。
    /// - Parameter accepted: 入力を確定できた場合は true、キャンセルや不正入力の確認後は false。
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
    // 親画面がペインの開閉状態を共有し、表示中の対戦終了を防ぐ。
    @State private var coEditorID: UUID?
    let onEnd: () -> Void

    /// 議論画面の寿命に対応する ViewModel を生成する。
    /// - Parameters:
    ///   - session: 初期配置で生成した対戦セッション。複製せずに共有する。
    ///   - onEnd: 対戦終了後にタイトルへ戻るためのコールバック。
    init(session: GameSession, onEnd: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: DiscussionViewModel(session: session))
        self.onEnd = onEnd
    }

    /// 議論画面と終了ボタンを構成し、画面の表示状態・Scene の状態に合わせてタイマーの表示更新を切り替える。
    var body: some View {
        DiscussionView(viewModel: viewModel, coEditorID: $coEditorID)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("終了") {
                        guard !isEnding, coEditorID == nil else { return }
                        isEnding = true
                        viewModel.endGame()
                        onEnd()
                    }
                    .disabled(coEditorID != nil)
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

    /// 表示中かつ Scene が active の場合だけ、タイマーの表示更新を再開する。
    /// - Parameter phase: iOS の現在の画面ライフサイクル。バックグラウンド中も締切は失わない。
    private func syncDisplay(phase: ScenePhase) {
        if isVisible && !isEnding && phase == .active {
            viewModel.resumeDisplayUpdates()
        } else {
            // 締切は保持し、バックグラウンド中は描画用 Timer だけを止める。
            viewModel.suspendDisplayUpdates()
        }
    }
}
