import XCTest
@testable import HyperWerewolfSupporter

final class AppNavigationTests: XCTestCase {
    func testTitleRoutesAndBack() async {
        await MainActor.run {
            let navigation = AppNavigationModel()
            XCTAssertEqual(navigation.path, [])
            navigation.select(.manageParticipants)
            XCTAssertEqual(navigation.path, [.participants])
            navigation.updatePath([])
            XCTAssertEqual(navigation.path, [])
            navigation.select(.startGame)
            XCTAssertEqual(navigation.path, [.setup])
            navigation.updatePath([])
            XCTAssertEqual(navigation.path, [])
        }
    }

    func testRepeatedTitleSelectionDoesNotPushTwice() async {
        await MainActor.run {
            let navigation = AppNavigationModel()
            navigation.select(.startGame)
            navigation.select(.startGame)
            navigation.select(.manageParticipants)
            XCTAssertEqual(navigation.path, [.setup])
        }
    }

    func testDiscussionPreservesSessionIdentityAndRejectsSecondStart() async throws {
        try await MainActor.run {
            let navigation = AppNavigationModel()
            let original = try TestFixtures.session()
            let another = try TestFixtures.session()
            navigation.select(.startGame)
            navigation.start(original)
            navigation.start(another)
            XCTAssertEqual(navigation.path, [.setup, .discussion])
            guard case .discussion(let session) = navigation.state else {
                return XCTFail("議論画面に遷移していません")
            }
            XCTAssertTrue(session === original)
        }
    }

    func testEndReturnsToTitleAndNewGameUsesNewSession() async throws {
        try await MainActor.run {
            let navigation = AppNavigationModel()
            let first = try TestFixtures.session()
            navigation.select(.startGame)
            navigation.start(first)
            navigation.returnToTitle()
            guard case .title = navigation.state else {
                return XCTFail("対戦終了後はタイトル")
            }
            XCTAssertEqual(navigation.path, [])
            navigation.select(.startGame)
            let second = try TestFixtures.session()
            navigation.start(second)
            guard case .discussion(let session) = navigation.state else {
                return XCTFail("新規対戦を開始できません")
            }
            XCTAssertTrue(session === second)
            XCTAssertFalse(session === first)
        }
    }

    func testReturningFromDiscussionCannotReopenStartedSetup() async throws {
        try await MainActor.run {
            let navigation = AppNavigationModel()
            navigation.select(.startGame)
            navigation.start(try TestFixtures.session())
            navigation.updatePath([.setup])
            XCTAssertEqual(navigation.path, [])
            guard case .title = navigation.state else {
                return XCTFail("開始済みの配置画面を再表示しない")
            }
        }
    }

    func testCannotStartOutsideSetupOrPushArbitraryPath() async throws {
        try await MainActor.run {
            let navigation = AppNavigationModel()
            let session = try TestFixtures.session()
            navigation.start(session)
            navigation.updatePath([.setup, .discussion])
            XCTAssertEqual(navigation.path, [])
            navigation.select(.manageParticipants)
            navigation.start(session)
            navigation.updatePath([.setup])
            XCTAssertEqual(navigation.path, [.participants])
        }
    }
}
