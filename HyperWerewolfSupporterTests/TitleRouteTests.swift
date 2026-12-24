import XCTest
@testable import HyperWerewolfSupporter

final class TitleRouteTests: XCTestCase {
    func testRoutesHaveUniqueSegueIdentifiersAndExpectedLabels() {
        XCTAssertEqual(TitleRoute.allCases, [.startGame, .manageParticipants])
        XCTAssertEqual(TitleRoute.startGame.segueIdentifier, "startParticipantMode")
        XCTAssertEqual(TitleRoute.manageParticipants.segueIdentifier, "manageParticipants")
        XCTAssertEqual(Set(TitleRoute.allCases.map(\.segueIdentifier)).count, TitleRoute.allCases.count)
        XCTAssertEqual(TitleRoute.startGame.buttonTitle, "参加者モードを開始")
        XCTAssertEqual(TitleRoute.manageParticipants.buttonTitle, "参加者を管理")
    }
}
