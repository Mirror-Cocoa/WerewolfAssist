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

    @State private var showParticipantInput = false
    @State private var showWarning = false

    /// 初期配置には確定済みのレギュレーションを渡し、人数を再入力させない。
    init(defaults: UserDefaults, regulation: VillageRegulation, onStart: @escaping (GameSession) -> Void) {
        _viewModel = StateObject(wrappedValue: Self.makeViewModel(defaults: defaults, regulation: regulation))
        self.onStart = onStart
    }

    /// 画面の寿命に対応するViewModelを生成する。明示的なDebugテストの場合だけ座席選択を準備する。
    private static func makeViewModel(defaults: UserDefaults, regulation: VillageRegulation) -> PlayerSetupViewModel {
        let model = PlayerSetupViewModel(defaults: defaults, regulation: regulation)
        #if DEBUG
        UITestFixture.current?.prepareSetup(model)
        #endif
        return model
    }

    /// 参加者選択・追加・対戦開始を構成する。標準の戻る操作はレギュレーションの再編集へつながる。
    var body: some View {
        PlayerSetupView(viewModel: viewModel) {
            guard viewModel.state.canAddParticipant, !showParticipantInput else { return }
            showParticipantInput = true
        }
        .navigationTitle("初期配置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("次へ", action: start)
                    .disabled(!viewModel.state.canStart)
                    .accessibilityIdentifier("setup.next")
            }
        }
        .sheet(isPresented: $showParticipantInput) {
            SetupParticipantInputSheet(onSubmit: { viewModel.addParticipant(name: $0) }, onClose: {
                showParticipantInput = false
            })
        }
        .alert("参加者を確認してください", isPresented: $showWarning) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("本人を含めて指定した人数を選択してください。")
        }
    }

    /// 選択済みの参加者と配役から対戦セッションを生成し、成功した場合だけRouterへ通知する。
    private func start() {
        guard !viewModel.state.hasStarted else { return }
        guard let session = viewModel.startSession() else {
            showWarning = true
            return
        }
        #if DEBUG
        UITestFixture.current?.prepareResults(session)
        #endif
        onStart(session)
    }
}

@MainActor
private struct SetupParticipantInputSheet: View {
    let onSubmit: (String) -> Bool
    let onClose: () -> Void
    @State private var value = ""
    @State private var showError = false
    @State private var isClosing = false

    /// 初期配置中に参加者名を追加するシート。卓人数入力には使用しない。
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("参加者名", text: $value)
                        .submitLabel(.done)
                        .onSubmit(submit)
                        .accessibilityIdentifier("setup.input")
                } footer: {
                    Text("登録したい参加者の名前を入力してください。")
                }
            }
            .navigationTitle("参加者の登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル", action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", action: submit)
                        .disabled(isClosing)
                        .accessibilityIdentifier("setup.confirmInput")
                }
            }
            .alert("登録できません", isPresented: $showError) {
                Button("OK", action: close)
            } message: {
                Text("名前が空欄・重複しているか、保存できませんでした。")
            }
        }
    }

    /// 名前入力を名簿側の検証へ渡す。閉じる途中や警告表示中には重複送信しない。
    private func submit() {
        guard !isClosing, !showError else { return }
        if onSubmit(value) {
            close()
        } else {
            showError = true
        }
    }

    /// 入力シートを一度だけ閉じる。未確定の入力は保存しない。
    private func close() {
        guard !isClosing else { return }
        isClosing = true
        onClose()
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
                ToolbarItem(placement: .principal) { dayToolbar }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("終了") {
                        guard !isEnding, !isEditingDiscussion else { return }
                        isEnding = true
                        viewModel.endGame()
                        onEnd()
                    }
                    .disabled(isEditingDiscussion)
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

    /// CO管理・死亡記録の編集と日付移動・終了が同時に発生しないようにする。
    private var isEditingDiscussion: Bool { coEditorID != nil || viewModel.deathDraft != nil }

    /// Day表示のタップで当日の記録を開き、−＋で表示日の移動・翌日準備を行う。
    private var dayToolbar: some View {
        HStack(spacing: 0) {
            Button {
                viewModel.beginDayDeaths()
            } label: {
                Text("Day \(viewModel.currentDay)")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Day \(viewModel.currentDay)")
            .accessibilityHint("吊り・噛みの死亡記録を編集")
            .accessibilityIdentifier("discussion.day")
            Button {
                viewModel.requestDay(viewModel.currentDay - 1)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(viewModel.currentDay <= 1)
            .accessibilityLabel("前の日")
            .accessibilityIdentifier("discussion.day.minus")
            Button {
                viewModel.requestDay(viewModel.currentDay + 1)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(viewModel.currentDay >= viewModel.lastSelectableDay)
            .accessibilityLabel("次の日")
            .accessibilityIdentifier("discussion.day.plus")
        }
        .buttonStyle(.plain)
        .disabled(isEditingDiscussion)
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
