// 実行方法は docs/title-swiftui.md を参照。
@main
struct TitleRouteSmokeTests {
    /// 実行ファイルとしてタイトルのメニュー名と型付き遷移先の対応を簡易検証する。
    static func main() {
        precondition(TitleRoute.allCases == [.startGame, .manageParticipants])
        precondition(TitleRoute.startGame.destination == .regulation)
        precondition(TitleRoute.manageParticipants.destination == .participants)
        precondition(Set(TitleRoute.allCases.map(\.destination)).count == TitleRoute.allCases.count)
        precondition(TitleRoute.startGame.buttonTitle == "参加者モードを開始")
        precondition(TitleRoute.manageParticipants.buttonTitle == "参加者を管理")
        print("Title route smoke tests passed")
    }
}
