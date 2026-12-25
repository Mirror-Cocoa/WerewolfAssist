import SwiftUI
import Foundation

@main
@MainActor
struct WerewolfAssistApp: App {
    // アプリ起動時に一度だけ保存先を決め、すべての名簿画面で共有する。
    private let defaults = WerewolfAssistApp.makeDefaults()

    /// 通常起動は既存の標準 UserDefaults を使用する。Debug の UI テスト起動だけ、専用の名簿保存領域を初期化する。
    /// テスト用の領域を作れない場合は実データへフォールバックせず、テストを失敗させる。
    private static func makeDefaults() -> UserDefaults {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            let suite = "com.mycompany.HyperWerewolfSupporter.ui-testing"
            guard let defaults = UserDefaults(suiteName: suite) else {
                preconditionFailure("UI テスト専用の UserDefaults を作成できませんでした")
            }
            defaults.removePersistentDomain(forName: suite)
            // 他のドメインから旧名簿を読み込まないよう、空の名簿を明示的に保存する。
            guard PlayerRegistry().save(to: defaults) else {
                preconditionFailure("UI テスト用の名簿を初期化できませんでした")
            }
            return defaults
        }
        #endif
        return .standard
    }

    /// アプリのウィンドウとルート画面を構成する。従来のライトモード固定も維持する。
    var body: some Scene {
        WindowGroup {
            AppRootView(defaults: defaults)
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
