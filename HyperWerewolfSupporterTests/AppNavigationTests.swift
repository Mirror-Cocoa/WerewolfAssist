import XCTest
@testable import HyperWerewolfSupporter

final class AppNavigationTests: XCTestCase {
    /// 参加者登録・レギュレーション設定への遷移と、それぞれの戻る操作でタイトルに復帰できることを検証する。
    func testTitleRoutesAndBack() async {
        await MainActor.run {
            let navigation = AppNavigationModel()
            XCTAssertEqual(navigation.path, [])
            navigation.select(.manageParticipants)
            XCTAssertEqual(navigation.path, [.participants])
            navigation.updatePath([])
            XCTAssertEqual(navigation.path, [])
            navigation.select(.startGame)
            XCTAssertEqual(navigation.path, [.regulation])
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
            XCTAssertEqual(navigation.path, [.regulation])
        }
    }

    /// 議論画面が元の GameSession と同じインスタンスを保持し、二度目の開始要求を拒否することを検証する。
    func testDiscussionPreservesSessionIdentityAndRejectsSecondStart() async throws {
        try await MainActor.run {
            let navigation = AppNavigationModel()
            let original = try TestFixtures.session()
            let another = try TestFixtures.session()
            navigation.select(.startGame, initialRegulationCount: original.regulation.totalCount)
            navigation.continueToSetup()
            navigation.start(original)
            navigation.start(another)
            XCTAssertEqual(navigation.path, [.regulation, .setup, .discussion])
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
            navigation.select(.startGame, initialRegulationCount: first.regulation.totalCount)
            navigation.continueToSetup()
            navigation.start(first)
            navigation.returnToTitle()
            guard case .title = navigation.state else {
                return XCTFail("対戦終了後はタイトル")
            }
            XCTAssertEqual(navigation.path, [])
            let second = try TestFixtures.session()
            navigation.select(.startGame, initialRegulationCount: second.regulation.totalCount)
            navigation.continueToSetup()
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
            let session = try TestFixtures.session()
            navigation.select(.startGame, initialRegulationCount: session.regulation.totalCount)
            navigation.continueToSetup()
            navigation.start(session)
            navigation.updatePath([.regulation, .setup])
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
            navigation.updatePath([.regulation, .setup, .discussion])
            XCTAssertEqual(navigation.path, [])
            navigation.select(.manageParticipants)
            navigation.start(session)
            navigation.updatePath([.regulation, .setup])
            XCTAssertEqual(navigation.path, [.participants])
        }
    }

    /// 配役が一致するまで配置へ進めず、戻る操作ではカスタム配役と村ルールを維持する。
    func testRegulationValidationAndBackPreserveDraft() async {
        await MainActor.run {
            let navigation = AppNavigationModel()
            navigation.select(.startGame, initialRegulationCount: 6)
            var draft = navigation.regulationDraft
            XCTAssertTrue(draft.setCount(draft.count(of: .villager) - 1, for: .villager))
            draft.allowsConsecutiveGuard = false
            navigation.updateRegulation(draft)
            navigation.continueToSetup()
            XCTAssertEqual(navigation.path, [.regulation])
            XCTAssertTrue(draft.setCount(1, for: .fox))
            navigation.updateRegulation(draft)
            navigation.continueToSetup()
            XCTAssertEqual(navigation.path, [.regulation, .setup])
            navigation.updateRegulation(RegulationDraft(totalCount: 16))
            XCTAssertEqual(navigation.regulationDraft, draft)
            navigation.updatePath([.regulation])
            XCTAssertEqual(navigation.regulationDraft, draft)
            XCTAssertEqual(navigation.path, [.regulation])
        }
    }

    /// 配置から異なるレギュレーションのセッションを渡しても、対戦を開始しない。
    func testSessionRegulationCannotDifferFromSetup() async throws {
        try await MainActor.run {
            let navigation = AppNavigationModel()
            let session = try TestFixtures.session()
            navigation.select(.startGame, initialRegulationCount: session.regulation.totalCount)
            var draft = navigation.regulationDraft
            draft.hasInitialFortune = false
            navigation.updateRegulation(draft)
            navigation.continueToSetup()
            navigation.start(session)
            XCTAssertEqual(navigation.path, [.regulation, .setup])
        }
    }
}
