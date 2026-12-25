import Combine

// 画面の積み重ねとセッションを別々の変数にせず、一つの状態として表す。
// 例えば「議論画面なのに GameSession がない」という状態は生成できない。
enum AppNavigationState {
    case title
    case participants
    case setup
    case discussion(GameSession)

    /// 現在の遷移状態を NavigationStack が扱う画面の配列に変換する。
    /// タイトルは空配列、議論中は初期配置と議論を積んだ状態になる。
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

    /// 状態から導出した現在の画面経路。別の可変配列を持たず、不整合を防ぐ。
    var path: [AppRoute] { state.path }

    /// タイトル画面で選択されたメニューの遷移を実行する。
    /// - Parameter route: 参加者登録または対戦開始の意図。タイトル以外からの呼び出しは無視する。
    func select(_ route: TitleRoute) {
        // 遷移中の連打も、タイトルからの一回の操作として扱う。
        guard case .title = state else { return }
        switch route.destination {
        case .participants: state = .participants
        case .setup: state = .setup
        case .discussion: break
        }
    }

    /// 初期配置から議論画面に進む。同じセッションを保持し、開始済み対戦への重複遷移を防ぐ。
    /// - Parameter session: PlayerSetupViewModel が生成済みの対戦セッション。
    func start(_ session: GameSession) {
        guard case .setup = state else { return }
        state = .discussion(session)
    }

    /// タイトル状態に戻す。議論から戻る場合は Router が保持する対戦セッションへの参照も手放す。
    /// 参加者名簿は永続化されているため、この操作では削除しない。
    func returnToTitle() {
        state = .title
    }

    // NavigationStack から通知される戻る操作。push は上記の明示的な操作に限定。
    /// NavigationStack が戻る操作で要求した経路を検証し、許可された画面遷移だけを反映する。
    /// - Parameter proposedPath: SwiftUI が通知した新しい経路。任意の push や開始済み初期配置への復帰は許可しない。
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
