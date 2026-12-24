import XCTest
import Foundation
@testable import HyperWerewolfSupporter

final class PlayerRegistryTests: XCTestCase {
    func testNameValidationAndStableIdentity() throws {
        var registry = try TestFixtures.registry(names: ["A", "B"])
        let first = try XCTUnwrap(registry.players.first).id
        let second = try XCTUnwrap(registry.players.last).id
        XCTAssertFalse(registry.add(name: " "))
        XCTAssertFalse(registry.add(name: " A "))
        XCTAssertFalse(registry.rename(id: second, name: " A "))
        XCTAssertFalse(registry.rename(id: UUID(), name: "C"))
        XCTAssertTrue(registry.rename(id: first, name: " 自分 "))
        XCTAssertEqual(registry.player(id: first)?.name, "自分")
        XCTAssertEqual(registry.youPlayerId, first)
        registry.markYourself(id: UUID())
        XCTAssertEqual(registry.youPlayerId, first)
        registry.remove(id: first)
        XCTAssertNil(registry.youPlayerId)
        XCTAssertEqual(registry.players.map { $0.id }, [second])
    }

    func testRegistryRoundTripAndEmptyRegistryTakesPrecedence() throws {
        try TestFixtures.withDefaults { defaults in
            let registry = try TestFixtures.registry()
            XCTAssertTrue(registry.save(to: defaults))
            let saved = PlayerRegistry.load(from: defaults)
            XCTAssertEqual(saved.players.map { $0.id }, registry.players.map { $0.id })
            XCTAssertEqual(saved.youPlayerId, registry.youPlayerId)
            XCTAssertTrue(saved.players.allSatisfy { $0.isAlive })
            // 空の保存済み名簿を旧名簿で復活させない。
            defaults.set([["name": "旧A"]], forKey: "person")
            XCTAssertTrue(PlayerRegistry().save(to: defaults))
            XCTAssertTrue(PlayerRegistry.load(from: defaults).players.isEmpty)
            XCTAssertNotNil(defaults.array(forKey: "person"))
        }
    }

    func testLegacyGameStateMigrationClearsDeathAndOrphanedSelf() throws {
        try TestFixtures.withDefaults { defaults in
            let session = try TestFixtures.session()
            let ids = session.state.players.map { $0.id }
            XCTAssertTrue(session.recordCO(playerID: ids[0], role: .fortune))
            XCTAssertTrue(session.recordFortune(from: ids[0], to: ids[1], result: .black))
            XCTAssertTrue(session.advanceDay(hanged: ids[1], killed: [ids[2]]))
            var old = session.state
            old.youPlayerId = UUID()
            let data = try JSONEncoder().encode(old)
            defaults.set(data, forKey: "gameState")

            let migrated = PlayerRegistry.load(from: defaults)
            XCTAssertEqual(migrated.players.map { $0.id }, ids)
            XCTAssertTrue(migrated.players.allSatisfy { $0.isAlive })
            XCTAssertNil(migrated.youPlayerId)
            XCTAssertNotNil(defaults.data(forKey: PlayerRegistry.storageKey))
            XCTAssertEqual(defaults.data(forKey: "gameState"), data)
        }
    }

    func testLegacyPersonMigrationKeepsUUIDsAcrossLoads() throws {
        try TestFixtures.withDefaults { defaults in
            defaults.set([["name": "旧A", "yourself": "あなた"], ["name": "旧B"]], forKey: "person")
            let legacy = PlayerRegistry.load(from: defaults)
            XCTAssertEqual(legacy.players.map { $0.name }, ["旧A", "旧B"])
            XCTAssertEqual(legacy.youPlayerId, legacy.players.first?.id)
            XCTAssertEqual(PlayerRegistry.load(from: defaults).players.map { $0.id },
                           legacy.players.map { $0.id })
            XCTAssertNotNil(defaults.array(forKey: "person"))
        }
    }

    func testCompactNamesRespectCharactersAndEmoji() {
        XCTAssertEqual(PlayerNameDisplay.compact("田中"), "田中")
        XCTAssertEqual(PlayerNameDisplay.compact("あいうえ"), "あいうえ")
        XCTAssertEqual(PlayerNameDisplay.compact("あいうえお"), "あいう…")
        XCTAssertEqual(PlayerNameDisplay.compact("👨‍👩‍👧‍👦あいうえ"), "👨‍👩‍👧‍👦あい…")
    }
}
