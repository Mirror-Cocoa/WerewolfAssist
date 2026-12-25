import XCTest
@testable import HyperWerewolfSupporter

final class TitleRouteTests: XCTestCase {
    func testRoutesHaveUniqueDestinationsAndExpectedLabels() {
        XCTAssertEqual(TitleRoute.allCases, [.startGame, .manageParticipants])
        XCTAssertEqual(TitleRoute.startGame.destination, .setup)
        XCTAssertEqual(TitleRoute.manageParticipants.destination, .participants)
        XCTAssertEqual(Set(TitleRoute.allCases.map(\.destination)).count, TitleRoute.allCases.count)
        XCTAssertEqual(TitleRoute.startGame.buttonTitle, "参加者モードを開始")
        XCTAssertEqual(TitleRoute.manageParticipants.buttonTitle, "参加者を管理")
    }
}
