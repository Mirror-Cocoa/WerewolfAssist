import XCTest
@testable import HyperWerewolfSupporter

final class VillageRegulationTests: XCTestCase {
    /// 全対応人数で配役の合計が一致し、初期案に村人・人狼が採用されていることを検証する。
    func testRecommendedRosterMatchesEverySupportedCount() {
        for count in VillageRegulation.supportedCounts {
            let draft = RegulationDraft(totalCount: count)
            XCTAssertEqual(draft.totalCount, count)
            XCTAssertEqual(draft.assignedCount, count)
            XCTAssertFalse(draft.isCustom)
            XCTAssertGreaterThan(draft.count(of: .villager), 0)
            XCTAssertGreaterThan(draft.count(of: .werewolf), 0)
            XCTAssertNotNil(draft.configuration)
            XCTAssertEqual(draft.count(of: .fox), 0)
            XCTAssertEqual(draft.count(of: .sharer), 0)
        }
    }

    /// おすすめ配役は卓人数に合わせて更新し、対応範囲外の入力は拒否する。
    func testRecommendedTotalChangesAndBounds() {
        var draft = RegulationDraft(totalCount: 3)
        XCTAssertEqual(draft.totalCount, 4)
        XCTAssertFalse(draft.setTotalCount(3))
        XCTAssertTrue(draft.setTotalCount(12))
        XCTAssertEqual(draft.count(of: .werewolf), 3)
        XCTAssertEqual(draft.assignedCount, 12)
        XCTAssertTrue(draft.setTotalCount(16))
        XCTAssertFalse(draft.setTotalCount(17))
        XCTAssertEqual(draft.assignedCount, 16)
    }

    /// カスタム配役では人数の自動再計算をせず、空き・過剰の状態と確定可否を区別する。
    func testCustomRosterKeepsCountsAndTracksDifference() {
        var draft = RegulationDraft(totalCount: 12)
        XCTAssertFalse(draft.setCount(draft.count(of: .werewolf) + 1, for: .werewolf))
        XCTAssertFalse(draft.isCustom)
        XCTAssertTrue(draft.setCount(draft.count(of: .villager) - 1, for: .villager))
        XCTAssertTrue(draft.isCustom)
        XCTAssertEqual(draft.difference, 1)
        XCTAssertNil(draft.configuration)
        XCTAssertTrue(draft.setCount(1, for: .fox))
        XCTAssertEqual(draft.difference, 0)
        XCTAssertNotNil(draft.configuration)
        XCTAssertTrue(draft.setTotalCount(13))
        XCTAssertEqual(draft.assignedCount, 12)
        XCTAssertEqual(draft.count(of: .fox), 1)
        XCTAssertEqual(draft.difference, 1)
        XCTAssertTrue(draft.setTotalCount(11))
        XCTAssertEqual(draft.difference, -1)
        XCTAssertNil(draft.configuration)
        XCTAssertFalse(draft.setCount(2, for: .fox))
        XCTAssertTrue(draft.setCount(0, for: .fox))
        XCTAssertEqual(draft.difference, 0)
        XCTAssertFalse(draft.setCount(-1, for: .fox))
        XCTAssertNotNil(draft.configuration)
    }

    /// 推奨配役に戻した場合も、利用者の役職以外のルール入力を上書きしない。
    func testResetRecommendationKeepsRules() throws {
        var draft = RegulationDraft(totalCount: 8)
        draft.allowsConsecutiveGuard = false
        draft.hasInitialFortune = false
        XCTAssertTrue(draft.setCount(0, for: .hunter))
        XCTAssertTrue(draft.setCount(1, for: .fox))
        XCTAssertTrue(draft.isCustom)
        draft.resetRecommendation()
        XCTAssertFalse(draft.isCustom)
        XCTAssertEqual(draft.count(of: .hunter), 1)
        XCTAssertEqual(draft.count(of: .fox), 0)
        let configuration = try XCTUnwrap(draft.configuration)
        XCTAssertFalse(configuration.allowsConsecutiveGuard)
        XCTAssertFalse(configuration.hasInitialFortune)
    }

    /// 不整合な人数や負数から確定済み配置を生成できないことを検証する。
    func testInvalidConfigurationsRejected() {
        XCTAssertNil(VillageRegulation(totalCount: 4, counts: [.villager: 3],
                                       allowsConsecutiveGuard: true, hasInitialFortune: true))
        XCTAssertNil(VillageRegulation(totalCount: 4, counts: [.villager: 5, .werewolf: -1],
                                       allowsConsecutiveGuard: true, hasInitialFortune: true))
        XCTAssertNil(VillageRegulation(totalCount: 17, counts: [.villager: 17],
                                       allowsConsecutiveGuard: true, hasInitialFortune: true))
    }

    /// 確定済み設定は初期配置から対戦に渡され、人数不整合なセッションは生成しない。
    func testCustomConfigurationReachesSession() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry()
                XCTAssertTrue(registry.save(to: defaults))
                var draft = RegulationDraft(totalCount: 6)
                XCTAssertTrue(draft.setCount(draft.count(of: .villager) - 1, for: .villager))
                XCTAssertTrue(draft.setCount(1, for: .fox))
                draft.hasInitialFortune = false
                let configuration = try XCTUnwrap(draft.configuration)
                let model = PlayerSetupViewModel(defaults: defaults, regulation: configuration)
                XCTAssertEqual(model.state.seatCount, 6)
                XCTAssertEqual(model.state.requirement, .ready)
                for player in registry.players.dropFirst() {
                    XCTAssertTrue(model.togglePlayer(id: player.id))
                }
                let session = try XCTUnwrap(model.startSession())
                XCTAssertEqual(session.regulation, configuration)
                XCTAssertEqual(session.regulation.count(of: .fox), 1)
                XCTAssertFalse(session.regulation.hasInitialFortune)
                XCTAssertTrue(session.state.roleCOs.isEmpty, "配役設定は参加者個人の役職を確定しない")
                XCTAssertNil(GameSession(registry: registry, seatIDs: Array(registry.players.prefix(4)).map(\.id),
                                         seatCount: 4, regulation: configuration))
            }
        }
    }
}
