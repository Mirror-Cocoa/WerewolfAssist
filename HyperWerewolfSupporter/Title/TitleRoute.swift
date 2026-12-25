// NavigationStack の経路を文字列の segue ではなく型で表す。
enum AppRoute: Hashable {
    case participants
    case setup
    case discussion
}

// タイトルが通知する遷移の意図。UIKit / SwiftUI に依存しない。
enum TitleRoute: String, CaseIterable, Hashable {
    case startGame
    case manageParticipants

    var buttonTitle: String {
        switch self {
        case .startGame: return "参加者モードを開始"
        case .manageParticipants: return "参加者を管理"
        }
    }

    var destination: AppRoute {
        switch self {
        case .startGame: return .setup
        case .manageParticipants: return .participants
        }
    }
}
