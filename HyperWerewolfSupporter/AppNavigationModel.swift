import Combine

// 画面の積み重ねとセッションを別々の変数にせず、一つの状態として表す。
// 例えば「議論画面なのに GameSession がない」という状態は生成できない。
enum AppNavigationState {
    case title
    case participants
    case setup
    case discussion(GameSession)

    var path: [AppRoute] {
        switch self {
        case .title: return []
        case .participants: return [.participants]
        case .setup: return [.setup]
        case .discussion: return [.setup, .discussion]
        }
    }
}

@MainActor
final class AppNavigationModel: ObservableObject {
    @Published private(set) var state: AppNavigationState = .title

    var path: [AppRoute] { state.path }

    func select(_ route: TitleRoute) {
        // 遷移中の連打も、タイトルからの一回の操作として扱う。
        guard case .title = state else { return }
        switch route.destination {
        case .participants: state = .participants
        case .setup: state = .setup
        case .discussion: break
        }
    }

    func start(_ session: GameSession) {
        guard case .setup = state else { return }
        state = .discussion(session)
    }

    func returnToTitle() {
        state = .title
    }

    // NavigationStack から通知される戻る操作。push は上記の明示的な操作に限定。
    func updatePath(_ proposedPath: [AppRoute]) {
        guard proposedPath != path else { return }
        if proposedPath.isEmpty {
            returnToTitle()
        } else if case .discussion = state, proposedPath == [.setup] {
            // 開始済みの配置画面には戻さない。通常は議論画面の戻るボタンも非表示。
            returnToTitle()
        }
    }
}
