import SwiftUI
import Foundation

@main
@MainActor
struct WerewolfAssistApp: App {
    // アプリ起動時に一度だけ保存先を決め、すべての名簿画面で共有する。
    private let defaults = WerewolfAssistApp.makeDefaults()

    /// 通常起動は標準 UserDefaults を使用する。Debug の UI テスト起動だけ、指定された名簿で専用の保存領域を初期化する。
    /// テスト用の領域を作れない場合は実データへフォールバックせず、テストを失敗させる。
    private static func makeDefaults() -> UserDefaults {
        #if DEBUG
        if let fixture = UITestFixture.current {
            let suite = "com.mycompany.HyperWerewolfSupporter.ui-testing"
            guard let defaults = UserDefaults(suiteName: suite) else {
                preconditionFailure("UI テスト専用の UserDefaults を作成できませんでした")
            }
            defaults.removePersistentDomain(forName: suite)
            // 他のドメインから旧名簿を読み込まないよう、空の場合も明示的に保存する。
            guard fixture.makeRegistry().save(to: defaults) else {
                preconditionFailure("UI テスト用の名簿を初期化できませんでした")
            }
            return defaults
        }
        #endif
        return .standard
    }

    /// アプリのウィンドウとルート画面を構成する。従来のライトモード固定も維持する。
    /// AppStorageも同じ保存先を使い、DebugのUIテストから実際の個人設定を書き換えない。
    var body: some Scene {
        WindowGroup {
            AppRootView(defaults: defaults)
                .defaultAppStorage(defaults)
                .preferredColorScheme(.light)
        }
    }
}

@MainActor
struct AppRootView: View {
    @StateObject private var navigation = AppNavigationModel()
    let defaults: UserDefaults
    @State private var registrationWarning: RegistrationWarning?
    // 設定と初期配置の往復に限って編集中の割当・仮名を保持し、次の対戦には持ち越さない。
    @State private var setupModel: PlayerSetupViewModel?

    /// Routerの状態とNavigationStackを同期する。確定配役とGameSessionは複製せず対応する画面へ渡す。
    var body: some View {
        NavigationStack(path: Binding(get: { navigation.path },
                                      set: { path in
                                          navigation.updatePath(path)
                                          if navigation.path.isEmpty { setupModel = nil }
                                      })) {
            TitleView(onSelect: selectTitleRoute)
                .toolbar(.hidden, for: .navigationBar)
                .alert(item: $registrationWarning) { warning in
                    Alert(title: Text(warning.title), message: Text(warning.message), dismissButton: .default(Text("確認")))
                }
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .participants:
                        ParticipantRegistrationScreen(defaults: defaults)
                    case .regulation:
                        RegulationScreen(draft: Binding(get: { navigation.regulationDraft },
                                                        set: { navigation.updateRegulation($0) }),
                                         onNext: continueToSetup)
                    case .setup:
                        if let setupModel {
                            PlayerSetupScreen(viewModel: setupModel, onStart: navigation.start)
                        }
                    case .discussion:
                        if case .discussion(let session) = navigation.state {
                            DiscussionScreen(session: session, onEnd: {
                                setupModel = nil
                                navigation.returnToTitle()
                            })
                        }
                    }
                }
        }
    }

    /// レギュレーションを確定して初期配置へ進む。再編集から戻る場合は同じモデルで席数だけを調整する。
    private func continueToSetup() {
        guard case .regulation(let draft) = navigation.state,
              let regulation = draft.configuration else { return }
        if let setupModel {
            guard setupModel.updateRegulation(regulation) else { return }
        } else {
            let model = PlayerSetupViewModel(defaults: defaults, regulation: regulation)
            #if DEBUG
            UITestFixture.current?.prepareSetup(model)
            #endif
            setupModel = model
        }
        navigation.continueToSetup()
    }

    /// 旧画面と同じ参加者・本人登録の前提を設定画面へ進む前に確認する。人数は名簿が対応範囲ならその人数、範囲外なら12人を初期案とする。
    private func selectTitleRoute(_ route: TitleRoute) {
        guard case .title = navigation.state else { return }
        setupModel = nil
        guard route == .startGame else {
            navigation.select(route)
            return
        }
        let registry = PlayerRegistry.load(from: defaults)
        guard !registry.players.isEmpty else {
            registrationWarning = .missingParticipants
            return
        }
        guard registry.youPlayerId != nil else {
            registrationWarning = .missingSelf
            return
        }
        let count = registry.players.count
        navigation.select(route, initialRegulationCount: VillageRegulation.supportedCounts.contains(count) ? count : 12)
    }
}

/// 開始前に必要な名簿情報が不足する場合の警告。人数・配役設定のダイアログとは区別する。
private enum RegistrationWarning: String, Identifiable {
    case missingParticipants, missingSelf

    /// アラートの種類を安定して識別する。
    var id: String { rawValue }

    /// 未登録の対象を見出しで区別する。
    var title: String {
        self == .missingParticipants ? "参加者が未登録です" : "「あなた」が未登録です"
    }

    /// 不足している情報の登録方法を案内する。
    var message: String {
        self == .missingParticipants
            ? "「参加者を管理」から参加者を登録してください"
            : "自分の名前を長押しし本人登録を行ってください"
    }
}

#if DEBUG
/// UI テストごとに必要な前提だけを用意する。通常起動・配信ビルドでは使わない。
enum UITestFixture: String, CaseIterable {
    case empty, roster, markedRoster, readySetup, resultTable

    /// 明示的なテスト起動の場合だけフィクスチャを選択する。不明な指定を通常起動へフォールバックしない。
    static var current: UITestFixture? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--ui-testing") else { return nil }
        let prefix = "--ui-fixture="
        guard let argument = arguments.first(where: { $0.hasPrefix(prefix) }) else { return .empty }
        guard let fixture = UITestFixture(rawValue: String(argument.dropFirst(prefix.count))) else {
            preconditionFailure("不明な UI テスト用フィクスチャ: \(argument)")
        }
        return fixture
    }

    /// 名簿の実際の登録処理を通して4人分のテストデータを生成する。本人指定を検証するケースでは未指定のままにする。
    func makeRegistry() -> PlayerRegistry {
        var registry = PlayerRegistry()
        guard self != .empty else { return registry }
        let names = self == .resultTable ? (1...12).map { "参加者\($0)" } : ["UI Alice", "UI Bob", "UI Carol", "UI Dave"]
        for name in names {
            guard registry.add(name: name) else {
                preconditionFailure("UI テスト用の参加者を登録できませんでした")
            }
        }
        if self == .markedRoster || self == .readySetup || self == .resultTable {
            registry.markYourself(id: registry.players[0].id)
        }
        return registry
    }

    /// 議論画面のテストだけ、正規の人数・選択APIで初期配置を準備する。
    /// セッションはここで生成せず、実画面の「次へ」を押したときに通常の開始処理を実行する。
    @MainActor
    func prepareSetup(_ model: PlayerSetupViewModel) {
        guard self == .readySetup || self == .resultTable else { return }
        let count = self == .resultTable ? 12 : 4
        if model.state.seatCount == nil {
            guard model.chooseSeatCount(count) else {
                preconditionFailure("UI テスト用の人数を設定できませんでした")
            }
        }
        // 設定画面で人数を変更した場合は、実際の選択操作を省略しない。
        guard model.state.seatCount == count else { return }
        for player in model.state.registry.players.dropFirst() {
            guard model.togglePlayer(id: player.id) else {
                preconditionFailure("UI テスト用の参加者を選択できませんでした")
            }
        }
        guard model.state.canStart else {
            preconditionFailure("UI テスト用の初期配置が開始可能になりませんでした")
        }
    }

    /// 固定ヘッダーの回帰テストに限り、十分な縦横スクロール量を正規のモデルAPIで用意する。
    @MainActor
    func prepareResults(_ session: GameSession) {
        guard self == .resultTable else { return }
        let ids = session.state.players.map(\.id)
        for id in ids.prefix(8) {
            precondition(session.recordCO(playerID: id, role: .fortune))
            precondition(session.recordCO(playerID: id, role: .spirit))
        }
        for id in ids.suffix(6) {
            precondition(session.recordFortune(from: ids[0], to: ids[1], result: .white))
            precondition(session.advanceDay(hanged: id, killed: []))
        }
        precondition(session.recordFortune(from: ids[0], to: ids[1], result: .white))
    }
}
#endif
