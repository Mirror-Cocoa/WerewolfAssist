import SwiftUI

@main
@MainActor
struct WerewolfAssistApp: App {
    /// アプリのウィンドウとルート画面を構成する。従来のライトモード固定も維持する。
    var body: some Scene {
        WindowGroup {
            AppRootView()
                .preferredColorScheme(.light)
        }
    }
}

@MainActor
struct AppRootView: View {
    @StateObject private var navigation = AppNavigationModel()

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
                        ParticipantRegistrationScreen()
                    case .setup:
                        PlayerSetupScreen(onStart: navigation.start,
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
