import SwiftUI

@main
@MainActor
struct WerewolfAssistApp: App {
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
