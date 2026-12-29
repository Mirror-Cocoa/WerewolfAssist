import XCTest
@testable import HyperWerewolfSupporter

final class TitleRouteTests: XCTestCase {
    /// 全メニューの遷移先が重複せず、参加者管理・対戦開始のラベルと型付き経路が仕様どおりであることを検証する。
    func testRoutesHaveUniqueDestinationsAndExpectedLabels() {
        XCTAssertEqual(TitleRoute.allCases, [.startGame, .manageParticipants])
        XCTAssertEqual(TitleRoute.startGame.destination, .regulation)
        XCTAssertEqual(TitleRoute.manageParticipants.destination, .participants)
        XCTAssertEqual(Set(TitleRoute.allCases.map(\.destination)).count, TitleRoute.allCases.count)
        XCTAssertEqual(TitleRoute.startGame.buttonTitle, "参加者モードを開始")
        XCTAssertEqual(TitleRoute.manageParticipants.buttonTitle, "参加者を管理")
    }
}
