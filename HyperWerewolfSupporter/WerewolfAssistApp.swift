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

    /// Router の状態と NavigationStack を Binding で同期し、型付きルートに対応する画面を構築する。
    /// 議論画面には Router が保持する GameSession をそのまま渡す。
    var body: some View {
        NavigationStack(path: Binding(get: { navigation.path },
                                      set: { navigation.updatePath($0) })) {
            TitleView(onSelect: navigation.select)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: AppRoute.self) { route in
                    switch route {
                    case .participants:
                        ParticipantRegistrationScreen(defaults: defaults)
                    case .setup:
                        PlayerSetupScreen(defaults: defaults, onStart: navigation.start,
                                          onBack: navigation.returnToTitle)
                    case .discussion:
                        if case .discussion(let session) = navigation.state {
                            DiscussionScreen(session: session, onEnd: navigation.returnToTitle)
                        }
                    }
                }
        }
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
        guard model.chooseSeatCount(self == .resultTable ? 12 : 4) else {
            preconditionFailure("UI テスト用の人数を設定できませんでした")
        }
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
