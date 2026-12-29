// NavigationStack の経路を文字列の segue ではなく型で表す。
enum AppRoute: Hashable {
    case participants
    case regulation
    case setup
    case discussion
}

// タイトルが通知する遷移の意図。UIKit / SwiftUI に依存しない。
enum TitleRoute: String, CaseIterable, Hashable {
    case startGame
    case manageParticipants

    /// メニューに表示する日本語のボタン名を返す。画面側でラベルを重複定義しない。
    var buttonTitle: String {
        switch self {
        case .startGame: return "参加者モードを開始"
        case .manageParticipants: return "参加者を管理"
        }
    }

    /// タイトルの操作に対応する型付き遷移先を返す。Storyboard の文字列識別子には依存しない。
    var destination: AppRoute {
        switch self {
        case .startGame: return .regulation
        case .manageParticipants: return .participants
        }
    }
}
