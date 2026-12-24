// 遷移の意図を型で表し、Storyboard の識別子を一か所で対応付ける。
// UIKit / SwiftUI に依存しないため単独でテストできる。
enum TitleRoute: String, CaseIterable, Hashable {
    case startGame
    case manageParticipants

    var buttonTitle: String {
        switch self {
        case .startGame: return "参加者モードを開始"
        case .manageParticipants: return "参加者を管理"
        }
    }

    var segueIdentifier: String {
        switch self {
        case .startGame: return "startParticipantMode"
        case .manageParticipants: return "manageParticipants"
        }
    }
}
