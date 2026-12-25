import XCTest
@testable import HyperWerewolfSupporter

final class AppNavigationTests: XCTestCase {
    /// 参加者登録・初期配置への遷移と、それぞれの戻る操作でタイトルに復帰できることを検証する。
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

    /// タイトルで連続してメニューを選択しても、同じ画面や別の画面が二重に積まれないことを検証する。
    func testRepeatedTitleSelectionDoesNotPushTwice() async {
        await MainActor.run {
            let navigation = AppNavigationModel()
            navigation.select(.startGame)
            navigation.select(.startGame)
            navigation.select(.manageParticipants)
            XCTAssertEqual(navigation.path, [.setup])
        }
    }

    /// 議論画面が元の GameSession と同じインスタンスを保持し、二度目の開始要求を拒否することを検証する。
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

    /// 対戦終了でタイトルに戻り、次回は前回とは別のセッションで開始することを検証する。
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

    /// 議論画面から戻る通知を受けても、開始済みの初期配置を再表示しないことを検証する。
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

    /// タイトル・参加者登録からの不正な対戦開始や、任意の経路への push を拒否することを検証する。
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
