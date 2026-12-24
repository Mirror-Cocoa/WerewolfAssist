import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class GameSessionTests: XCTestCase {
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

    func testCORejectsDuplicatesThirdRoleAndFourthClaimant() throws {
        let session = try TestFixtures.session()
        let ids = session.state.players.map { $0.id }
        XCTAssertFalse(session.recordCO(playerID: UUID(), role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .fortune))
        XCTAssertFalse(session.recordCO(playerID: ids[0], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .fortune))
        XCTAssertTrue(session.recordCO(playerID: ids[0], role: .spirit))
        XCTAssertFalse(session.recordCO(playerID: ids[0], role: .hunter))
        XCTAssertTrue(session.recordCO(playerID: ids[2], role: .fortune))
        XCTAssertFalse(session.recordCO(playerID: ids[3], role: .fortune))
        XCTAssertEqual(session.claimants(for: .fortune), Array(ids.prefix(3)))
        XCTAssertTrue(session.recordCO(playerID: ids[1], role: .spirit))
        XCTAssertTrue(session.recordCO(playerID: ids[2], role: .spirit))
        XCTAssertFalse(session.recordCO(playerID: ids[3], role: .spirit))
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
}
