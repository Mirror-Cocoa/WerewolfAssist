// 実行方法は docs/title-swiftui.md を参照。
@main
struct TitleRouteSmokeTests {
    static func main() {
        precondition(TitleRoute.allCases == [.startGame, .manageParticipants])
        precondition(TitleRoute.startGame.segueIdentifier == "startParticipantMode")
        precondition(TitleRoute.manageParticipants.segueIdentifier == "manageParticipants")
        precondition(Set(TitleRoute.allCases.map(\.segueIdentifier)).count == TitleRoute.allCases.count)
        precondition(TitleRoute.startGame.buttonTitle == "参加者モードを開始")
        precondition(TitleRoute.manageParticipants.buttonTitle == "参加者を管理")
        print("Title route smoke tests passed")
    }
}
