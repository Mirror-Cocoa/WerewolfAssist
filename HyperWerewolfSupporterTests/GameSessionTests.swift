import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class GameSessionTests: XCTestCase {
    /// 配役の狼数を超えた異なる黒判定だけを警告し、訂正・撤回・再CO・削除で再計算する。
    func testContradictionCountsDistinctFortuneTargetsPerClaimant() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let a = ids[0], b = ids[1], c = ids[2], d = ids[3]
        XCTAssertEqual(session.regulation.count(of: .werewolf), 1)
        XCTAssertTrue(session.recordCO(playerID: a, role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: b, role: .fortune))
        XCTAssertTrue(session.recordFortune(from: a, to: c, result: .black))
        XCTAssertTrue(session.recordFortune(from: b, to: d, result: .black))
        XCTAssertTrue(session.advanceDay(hanged: ids[4], killed: []))
        XCTAssertTrue(session.recordFortune(from: a, to: c, result: .black))
        /// 既存の記録を変更しない純粋な判定として確認する。
        func warnings() -> [ContradictionWarning] {
            ContradictionEngine.evaluate(state: session.state, regulation: session.regulation)
        }
        XCTAssertTrue(warnings().isEmpty, "同一対象は日付が違っても1人。別COの判定を混ぜない")
        XCTAssertTrue(session.recordFortune(from: a, to: d, result: .black))
        let warning = try XCTUnwrap(warnings().first)
        XCTAssertEqual(warnings().count, 1)
        XCTAssertEqual(warning.claimantID, a)
        XCTAssertEqual(warning.role, .fortune)
        XCTAssertEqual(warning.kind, .tooManyBlackTargets(count: 2, wolfLimit: 1))
        XCTAssertEqual(warning.evidence, [.init(day: 1, targetID: c), .init(day: 2, targetID: d)])
        XCTAssertEqual(session.state.fortuneResults.count, 3, "矛盾する報告も拒否・削除しない")

        XCTAssertTrue(session.withdrawCO(playerID: a, role: .fortune))
        XCTAssertTrue(warnings().isEmpty, "撤回後は現役CO警告を解除する")
        XCTAssertEqual(session.state.fortuneResults.count, 3)
        XCTAssertTrue(session.recordCO(playerID: a, role: .fortune))
        XCTAssertEqual(warnings(), [warning])
        XCTAssertTrue(session.recordFortune(from: a, to: d, result: .white))
        XCTAssertTrue(warnings().isEmpty)
        XCTAssertTrue(session.recordFortune(from: a, to: d, result: .black))
        XCTAssertEqual(warnings(), [warning])
        XCTAssertTrue(session.deleteCO(playerID: a, role: .fortune))
        XCTAssertTrue(warnings().isEmpty)
        XCTAssertEqual(session.state.fortuneResults.count, 1, "別COの証言は残す")
    }

    /// 霊能は異なる処刑者の黒数が配役の狼数を超えた場合だけ破綻として検知する。
    func testContradictionCountsSpiritTargetsWithoutInferringGameEnd() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let reporter = ids[0]
        XCTAssertTrue(session.recordCO(playerID: reporter, role: .spirit))
        XCTAssertTrue(session.advanceDay(hanged: ids[1], killed: []))
        XCTAssertTrue(session.recordSpirit(from: reporter, result: .black))
        XCTAssertTrue(ContradictionEngine.evaluate(state: session.state, regulation: session.regulation).isEmpty,
                      "狼数と黒数が等しいだけではゲーム継続条件を断定しない")
        XCTAssertTrue(session.advanceDay(hanged: ids[2], killed: []))
        XCTAssertTrue(session.recordSpirit(from: reporter, result: .black))
        let warning = try XCTUnwrap(ContradictionEngine.evaluate(state: session.state, regulation: session.regulation).first)
        XCTAssertEqual(warning.role, .spirit)
        XCTAssertEqual(warning.kind, .tooManyBlackTargets(count: 2, wolfLimit: 1))
        XCTAssertEqual(warning.evidence, [.init(day: 2, targetID: ids[1]), .init(day: 3, targetID: ids[2])])
        XCTAssertTrue(session.recordSpirit(from: reporter, result: .white))
        XCTAssertTrue(ContradictionEngine.evaluate(state: session.state, regulation: session.regulation).isEmpty)
    }

    /// 黒対象の夜間死亡は死因が未確定なので要確認とし、死亡入力の訂正で警告を解除する。
    func testContradictionNightDeathsAreUncertainAndCorrectable() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let a = ids[0], target = ids[1]
        XCTAssertTrue(session.recordCO(playerID: a, role: .fortune))
        XCTAssertTrue(session.recordFortune(from: a, to: target, result: .black))
        XCTAssertTrue(session.recordDeaths(.init(day: 1, hang: .noDeath, nightVictims: [target, ids[2]]), advance: false))
        let warnings = ContradictionEngine.evaluate(state: session.state, regulation: session.regulation)
        XCTAssertEqual(warnings.count, 1)
        XCTAssertEqual(warnings.first?.kind, .blackTargetNightDeath(deathDay: 2))
        XCTAssertEqual(warnings.first?.kind.isContradiction, false)
        XCTAssertEqual(warnings.first?.evidence, [.init(day: 1, targetID: target)])
        XCTAssertTrue(session.recordDeaths(.init(day: 1, hang: .player(target), nightVictims: []), advance: true))
        XCTAssertTrue(ContradictionEngine.evaluate(state: session.state, regulation: session.regulation).isEmpty,
                      "吊りは噛みの疑いに含めない")
        XCTAssertEqual(session.state.fortuneResults.count, 1)
    }

    func testSessionRejectsInvalidSeatsAndPreservesSelectionOrder() throws {
        let registry = try TestFixtures.registry(selfIndex: 2)
        let ids = registry.players.map { $0.id }
        let seats = [ids[2], ids[4], ids[0], ids[3]]
        XCTAssertNil(GameSession(registry: registry, seatIDs: seats, seatCount: 5))
        XCTAssertNil(GameSession(registry: registry, seatIDs: [ids[0], ids[2], ids[4], ids[3]], seatCount: 4))
        XCTAssertNil(GameSession(registry: registry, seatIDs: [ids[2], ids[4], ids[4], ids[3]], seatCount: 4))
        XCTAssertNil(GameSession(registry: registry, seatIDs: [ids[2], ids[4], UUID(), ids[3]], seatCount: 4))
        let session = try XCTUnwrap(GameSession(registry: registry, seatIDs: seats, seatCount: 4))
        XCTAssertEqual(session.state.players.map { $0.id }, seats)
        XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })
    }

    /// 1人2役職と重複制約は維持し、結果表を理由とした4人目の拒否は廃止する。
    func testCORejectsDuplicatesAndThirdRoleButAllowsFourthClaimant() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        XCTAssertFalse(session.recordCO(playerID: UUID(), role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .fortune))
        XCTAssertFalse(session.recordCO(playerID: ids[0], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .spirit))
        XCTAssertFalse(session.recordCO(playerID: ids[0], role: .hunter))
        XCTAssertTrue(session.recordCO(playerID: ids[2], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[3], role: .fortune))
        XCTAssertEqual(session.claimants(for: .fortune), Array(ids.prefix(4)))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: ids[2], role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: ids[3], role: .spirit))
    }

    /// 撤回は判定・他CO・死亡を保持し、再COは履歴を上書きせず利用可能状態に戻す。
    func testCOWithdrawalAndReactivationPreserveResultsAndHistory() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let a = ids[0], b = ids[1], target = ids[2], other = ids[3]
        XCTAssertTrue(session.recordCO(playerID: a, role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: a, role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: b, role: .fortune))
        XCTAssertTrue(session.recordFortune(from: a, to: target, result: .white))
        XCTAssertTrue(session.recordFortune(from: b, to: target, result: .black))
        XCTAssertTrue(session.advanceDay(hanged: target, killed: [other]))
        XCTAssertTrue(session.recordSpirit(from: a, result: .black))
        XCTAssertTrue(session.recordFortune(from: a, to: b, result: .melt))
        XCTAssertTrue(session.withdrawCO(playerID: a, role: .fortune))
        XCTAssertFalse(session.withdrawCO(playerID: a, role: .fortune))
        XCTAssertFalse(session.withdrawCO(playerID: UUID(), role: .fortune))
        XCTAssertEqual(session.claimants(for: .fortune), [b])
        XCTAssertEqual(session.claimants(for: .spirit), [a])
        XCTAssertFalse(session.recordFortune(from: a, to: b, result: .black))
        XCTAssertEqual(session.state.fortuneResults.count, 3)
        XCTAssertEqual(session.state.spiritResults.count, 1)
        XCTAssertEqual(session.player(id: target)?.death?.cause, .hang)
        XCTAssertTrue(session.recordCO(playerID: a, role: .hunter)) // 撤回により有効枠が空く
        XCTAssertFalse(session.recordCO(playerID: a, role: .fortune)) // 有効3役職は禁止
        XCTAssertTrue(session.withdrawCO(playerID: a, role: .hunter))
        XCTAssertTrue(session.recordCO(playerID: a, role: .fortune))
        let claim = try XCTUnwrap(session.claims(for: a).first { $0.role == .fortune })
        XCTAssertTrue(claim.isActive)
        XCTAssertEqual(claim.history, [
            .init(day: 1, isActive: true), .init(day: 2, isActive: false), .init(day: 2, isActive: true)
        ])
        XCTAssertEqual(session.state.fortuneResults.count, 3)
        XCTAssertFalse(session.recordCO(playerID: a, role: .fortune))
    }

    /// 誤登録削除は対象UUID・役職に属する全日分だけを消し、判定対象としての記録は残す。
    func testDeleteCOOnlyDeletesItsOwnRoleResults() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let a = ids[0], b = ids[1], c = ids[2]
        XCTAssertTrue(session.recordCO(playerID: a, role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: a, role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: b, role: .fortune))
        XCTAssertTrue(session.recordFortune(from: a, to: c, result: .white))
        XCTAssertTrue(session.recordFortune(from: b, to: a, result: .black))
        XCTAssertTrue(session.advanceDay(hanged: c, killed: []))
        XCTAssertTrue(session.recordFortune(from: a, to: b, result: .black))
        XCTAssertTrue(session.recordSpirit(from: a, result: .white))
        XCTAssertTrue(session.withdrawCO(playerID: a, role: .fortune))
        XCTAssertTrue(session.deleteCO(playerID: a, role: .fortune))
        XCTAssertFalse(session.deleteCO(playerID: a, role: .fortune))
        XCTAssertEqual(session.claims(for: a).map { $0.role }, [.spirit])
        XCTAssertEqual(session.state.fortuneResults.count, 1)
        XCTAssertEqual(session.state.fortuneResults.first?.from, b)
        XCTAssertEqual(session.state.fortuneResults.first?.to, a)
        XCTAssertEqual(session.state.spiritResults.first?.from, a)
        XCTAssertTrue(session.withdrawCO(playerID: a, role: .spirit))
        XCTAssertFalse(session.recordSpirit(from: a, result: .black))
        XCTAssertEqual(session.state.spiritResults.first?.result, .white)
        XCTAssertTrue(session.deleteCO(playerID: a, role: .spirit))
        XCTAssertTrue(session.state.spiritResults.isEmpty)
        XCTAssertEqual(session.state.fortuneResults.count, 1)
        XCTAssertEqual(session.player(id: c)?.death?.cause, .hang)
    }

    /// 旧GameStateのCOに履歴キーがなくてもデコードでき、旧名簿の正常移行を妨げない。
    func testLegacyCOWithoutHistoryDecodesAsActive() throws {
        struct LegacyCO: Encodable {
            let playerId: UUID
            let role: Role
        }
        let id = UUID()
        let data = try JSONEncoder().encode(LegacyCO(playerId: id, role: .spirit))
        let claim = try JSONDecoder().decode(RoleCO.self, from: data)
        XCTAssertEqual(claim.playerId, id)
        XCTAssertEqual(claim.role, .spirit)
        XCTAssertTrue(claim.isActive)
        XCTAssertNil(claim.history)
    }

    func testFortuneCorrectionPreservesOtherClaimantsAndDays() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        let first = ids[0], second = ids[1], target = ids[2], other = ids[3]
        XCTAssertTrue(session.recordCO(playerID: first, role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: second, role: .fortune))
        XCTAssertFalse(session.recordFortune(from: first, to: first, result: .white))
        XCTAssertFalse(session.recordFortune(from: other, to: target, result: .white))
        XCTAssertTrue(session.recordFortune(from: first, to: target, result: .white))
        XCTAssertTrue(session.recordFortune(from: second, to: target, result: .black))
        XCTAssertTrue(session.recordFortune(from: first, to: other, result: .melt))
        XCTAssertEqual(session.state.fortuneResults.count, 2)
        XCTAssertTrue(session.state.fortuneResults.contains { $0.from == second && $0.to == target && $0.result == .black })
        XCTAssertTrue(session.state.fortuneResults.contains { $0.from == first && $0.to == other && $0.result == .melt })
        XCTAssertTrue(session.advanceDay(hanged: target, killed: []))
        XCTAssertTrue(session.recordFortune(from: first, to: target, result: .white)) // 死亡者への後入力
        XCTAssertEqual(session.state.fortuneResults.count, 3)
        XCTAssertTrue(session.state.fortuneResults.contains { $0.day == 1 && $0.from == first && $0.result == .melt })
    }

    /// 15日固定の上限を持たず、生存者がいる限り有効な進行を受け付けることを確認する。
    func testAdvanceBeyondFifteenDays() throws {
        let session = try TestFixtures.session(names: (1...16).map { "参加者\($0)" })
        let ids = session.state.players.map { $0.id }
        for id in ids.prefix(15) {
            XCTAssertTrue(session.advanceDay(hanged: id, killed: []))
        }
        XCTAssertEqual(session.latestDay, 16)
        let presentation = DiscussionPresentation(session: session)
        let grid = DiscussionGridProjection(rows: presentation.resultRows, latestDay: presentation.latestDay)
        XCTAssertEqual(grid.dayCount, 16)
        XCTAssertEqual(grid.rows.first?.cells.last?.text, "16日目")
        XCTAssertTrue(grid.rows.allSatisfy { $0.cells.reduce(0) { $0 + $1.span } == 33 })
        XCTAssertTrue(session.selectDay(1))
        let past = DiscussionPresentation(session: session)
        XCTAssertEqual(DiscussionGridProjection(rows: past.resultRows, latestDay: past.latestDay), grid)
    }

    /// 不正な死亡対象や過去日からの進行では状態を部分的に変更しない。
    func testInvalidDayAdvanceDoesNotPartiallyMutateSession() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        XCTAssertFalse(session.advanceDay(hanged: ids[2], killed: [ids[2]]))
        XCTAssertFalse(session.advanceDay(hanged: ids[2], killed: [ids[3], ids[3]]))
        XCTAssertEqual(session.state.currentDay, 1)
        XCTAssertEqual(session.latestDay, 1)
        XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })
        XCTAssertTrue(session.advanceDay(hanged: ids[2], killed: [])) // GJ
        XCTAssertEqual(session.state.currentDay, 2)
        XCTAssertEqual(session.player(id: ids[2])?.death?.cause, .hang)
        XCTAssertEqual(session.player(id: ids[2])?.death?.day, 1)
        XCTAssertEqual(session.player(id: ids[3])?.isAlive, true)

        XCTAssertTrue(session.selectDay(1))
        XCTAssertFalse(session.advanceDay(hanged: ids[3], killed: [])) // 過去日に進行不可
        XCTAssertTrue(session.selectDay(2))
        XCTAssertFalse(session.advanceDay(hanged: ids[2], killed: [])) // 既に死亡
        XCTAssertTrue(session.advanceDay(hanged: ids[3], killed: [ids[1]]))
        XCTAssertEqual(session.player(id: ids[1])?.death?.cause, .killed)
        XCTAssertEqual(session.player(id: ids[1])?.death?.day, 3)
    }

    func testSpiritRecordsPreviousDaysHangAndCanBeCorrected() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .spirit))
        XCTAssertFalse(session.recordSpirit(from: ids[0], result: .white))
        XCTAssertTrue(session.advanceDay(hanged: ids[2], killed: []))
        XCTAssertTrue(session.recordSpirit(from: ids[0], result: .white))
        XCTAssertTrue(session.recordSpirit(from: ids[0], result: .black))
        XCTAssertEqual(session.state.spiritResults.count, 1)
        XCTAssertEqual(session.state.spiritResults.first?.to, ids[2])
        XCTAssertEqual(session.state.spiritResults.first?.result, .black)
        XCTAssertTrue(session.selectDay(1))
        XCTAssertFalse(session.recordSpirit(from: ids[0], result: .white))
    }

    func testNewGameKeepsSavedRegistryButResetsMatchState() throws {
        try TestFixtures.withDefaults { defaults in
            let registry = try TestFixtures.registry()
            let ids = registry.players.map { $0.id }
            XCTAssertTrue(registry.save(to: defaults))
            let session = try XCTUnwrap(GameSession(registry: registry, seatIDs: ids, seatCount: ids.count))
            XCTAssertTrue(session.recordCO(playerID: ids[0], role: .fortune))
            XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[1], result: .white))
            XCTAssertTrue(session.recordCO(playerID: ids[1], role: .spirit))
            XCTAssertTrue(session.advanceDay(hanged: ids[2], killed: []))
            XCTAssertTrue(session.recordSpirit(from: ids[1], result: .white))
            let saved = PlayerRegistry.load(from: defaults)
            XCTAssertEqual(saved.players.map { $0.id }, ids)
            XCTAssertEqual(saved.youPlayerId, ids[0])
            XCTAssertTrue(saved.players.allSatisfy { $0.isAlive })
            let next = try XCTUnwrap(GameSession(registry: saved, seatIDs: ids, seatCount: ids.count))
            XCTAssertEqual(next.state.currentDay, 1)
            XCTAssertTrue(next.state.players.allSatisfy { $0.isAlive })
            XCTAssertTrue(next.state.roleCOs.isEmpty)
            XCTAssertTrue(next.state.fortuneResults.isEmpty)
            XCTAssertTrue(next.state.spiritResults.isEmpty)
        }
    }

    /// 矛盾する証言を保存し、死亡・連続ガード警告とCOの履歴を独立に扱う。
    func testGuardReportWarningsAndCOHistory() throws {
        let registry = try TestFixtures.registry()
        let ids = registry.players.map(\.id)
        var regulation = RegulationDraft(totalCount: ids.count)
        regulation.allowsConsecutiveGuard = false
        let session = try XCTUnwrap(GameSession(registry: registry, seatIDs: ids,
                                                seatCount: ids.count,
                                                regulation: regulation.configuration))
        let a = ids[0], b = ids[1], target = ids[2], other = ids[3]
        let first = GuardReport(from: a, nightDay: 1, claim: .protected(target), note: "理由", chips: ["怪しい"])
        XCTAssertFalse(session.recordGuardReport(first))
        XCTAssertTrue(session.recordCO(playerID: a, role: .hunter))
        XCTAssertTrue(session.recordCO(playerID: b, role: .hunter))
        XCTAssertTrue(session.recordGuardReport(first))
        XCTAssertTrue(session.recordGuardReport(.init(from: b, nightDay: 1, claim: nil, note: "補足", chips: [])))
        XCTAssertTrue(session.advanceDay(hanged: other, killed: [target]))
        XCTAssertEqual(session.guardWarnings(for: first), [.targetDied])
        let second = GuardReport(from: a, nightDay: 2, claim: .protected(target), note: "", chips: [])
        XCTAssertEqual(Set(session.guardWarnings(for: second).map(\.rawValue)),
                       Set([GuardWarning.deadTarget.rawValue, GuardWarning.consecutive.rawValue]))
        XCTAssertTrue(session.recordGuardReport(second))
        XCTAssertEqual(session.guardReport(from: a, nightDay: 1), first)
        XCTAssertEqual(session.latestDay, 2)
        XCTAssertEqual(session.player(id: target)?.death?.day, 2)
        let presentation = DiscussionPresentation(session: session)
        XCTAssertTrue(presentation.seats.first { $0.id == target }?.resultSummary.contains("2日狩") == true)
        XCTAssertEqual(presentation.resultRows.first { $0.id == .claimant(.hunter, a) }?.values[4], "⚠")
        XCTAssertTrue(session.withdrawCO(playerID: a, role: .hunter))
        XCTAssertFalse(session.recordGuardReport(second))
        XCTAssertEqual(session.guardReport(from: a, nightDay: 2), second)
        XCTAssertTrue(session.recordCO(playerID: a, role: .hunter))
        let selfClaim = GuardReport(from: a, nightDay: 2, claim: .protected(a), note: "", chips: [])
        XCTAssertTrue(session.guardWarnings(for: selfClaim).contains(.selfGuard))
        XCTAssertTrue(session.recordGuardReport(selfClaim))
        XCTAssertTrue(session.deleteCO(playerID: a, role: .hunter))
        XCTAssertNil(session.guardReport(from: a, nightDay: 1))
        XCTAssertEqual(session.guardReport(from: b, nightDay: 1)?.note, "補足")
    }

    /// 旧GameStateは新しい配列キーが欠けていてもデコードできる。
    func testGuardReportsDecodeLegacyState() throws {
        let old = Data(#"{"players":[],"fortuneResults":[],"spiritResults":[],"roleCOs":[],"currentDay":1}"#.utf8)
        let state = try JSONDecoder().decode(GameState.self, from: old)
        XCTAssertNil(state.guardReports)
    }

    /// 未報告と明示的な護衛なしを区別し、空の記録は解除として扱う。
    func testGuardReportValidationAndClear() throws {
        let session = try TestFixtures.session()
        let a = session.state.players[0].id
        XCTAssertTrue(session.recordCO(playerID: a, role: .hunter))
        XCTAssertFalse(session.recordGuardReport(.init(from: a, nightDay: 2, claim: .noGuard, note: "", chips: [])))
        XCTAssertFalse(session.recordGuardReport(.init(from: a, nightDay: 1, claim: .protected(UUID()), note: "", chips: [])))
        XCTAssertFalse(session.recordGuardReport(.init(from: a, nightDay: 1, claim: nil, note: String(repeating: "あ", count: 501), chips: [])))
        XCTAssertTrue(session.recordGuardReport(.init(from: a, nightDay: 1, claim: .noGuard, note: "", chips: [])))
        XCTAssertEqual(session.guardReport(from: a, nightDay: 1)?.claim, .noGuard)
        XCTAssertTrue(session.recordGuardReport(.init(from: a, nightDay: 1, claim: nil, note: "", chips: [])))
        XCTAssertNil(session.guardReport(from: a, nightDay: 1))
    }

    /// 定型句の改名・削除後も記録時の文言を保持し、候補とは分離する。
    func testGuardNoteTemplatesPreserveHistoricalSelection() throws {
        let session = try TestFixtures.session()
        let a = session.state.players[0].id
        XCTAssertTrue(session.recordCO(playerID: a, role: .hunter))
        let report = GuardReport(from: a, nightDay: 1, claim: nil, note: "", chips: ["要確認"])
        XCTAssertTrue(session.recordGuardReport(report))
        let templates = GuardNoteTemplates.normalized(" 怪しい\n要\n怪しい\n\n")
        XCTAssertEqual(templates, ["怪しい", "要"])
        XCTAssertEqual(GuardNoteTemplates.historical(report.chips, templates: templates), ["要確認"])
        XCTAssertEqual(session.guardReport(from: a, nightDay: 1), report)
        XCTAssertEqual(GuardNoteTemplates.historical([], templates: templates), [])
    }

    /// 自由記述を優先して省略し、警告・定型句のみ・全文保持と共存させる。
    func testGuardMemoPreviewInResultTable() throws {
        let session = try TestFixtures.session()
        let a = session.state.players[0].id
        XCTAssertTrue(session.recordCO(playerID: a, role: .hunter))
        let report = GuardReport(from: a, nightDay: 1, claim: .protected(a),
                                 note: "  投票が怪しい\n理由あり", chips: ["正しそう"])
        XCTAssertTrue(session.recordGuardReport(report))
        XCTAssertEqual(report.memoPreview, "投票が怪…")
        XCTAssertEqual(DiscussionPresentation(session: session).resultRows
            .first { $0.id == .claimant(.hunter, a) }?.values[2], "⚠投票が怪…")
        XCTAssertEqual(session.guardReport(from: a, nightDay: 1), report)
        let correction = GuardReport(from: a, nightDay: 1, claim: nil,
                                     note: "", chips: ["要確認"])
        XCTAssertTrue(session.recordGuardReport(correction))
        XCTAssertTrue(session.guardWarnings(for: correction).isEmpty)
        XCTAssertEqual(DiscussionPresentation(session: session).resultRows
            .first { $0.id == .claimant(.hunter, a) }?.values[2], "要確認")
    }

}
