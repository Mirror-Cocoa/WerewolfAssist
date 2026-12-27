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

    /// 一文字・同じ頭文字・絵文字の名前を、対戦の全参加者から最短で区別する。
    func testDiscussionNamesUseShortestUniqueCharacterPrefix() throws {
        let session = try TestFixtures.session(names: ["高木", "高橋", "佐藤", "👨‍👩‍👧‍👦葵", "👨‍👩‍👧‍👦楓", "👩‍👩‍👧‍👦"])
        let players = session.state.players
        let labels = PlayerNameDisplay.discussionNames(players)
        XCTAssertEqual(players.compactMap { labels[$0.id]?.prefix },
                       ["高木", "高橋", "佐", "👨‍👩‍👧‍👦葵", "👨‍👩‍👧‍👦楓", "👩‍👩‍👧‍👦"])
        XCTAssertTrue(labels.values.allSatisfy { $0.seatNumber == nil })
        let fewer = PlayerNameDisplay.discussionNames([players[0], players[2]])
        XCTAssertEqual(fewer[players[0].id]?.prefix, "高")
        XCTAssertEqual(fewer[players[2].id]?.prefix, "佐")
        // 表示上の「…」で名前が重複しても、判定者を一意に表示する。
        let long = try TestFixtures.session(names: ["あいうえA", "あいうおB", "別人", "ほか"])
        let subset = long.state.players
        let longLabels = PlayerNameDisplay.discussionNames(subset)
        XCTAssertEqual(longLabels[subset[0].id]?.displayName, "あいうえ")
        XCTAssertEqual(longLabels[subset[1].id]?.displayName, "あいうお")
    }

    /// 旧名簿の同名・長い共通部分・片方が他方の名前の先頭となる場合も座席順で区別する。
    func testDiscussionNamesFallbackToNonCollidingSeatNumbers() {
        let names = ["同名", "同名", "共通部分甲", "共通部分乙", "高", "高木", "#1", "#2"]
        let players = names.map { Player(id: UUID(), name: $0, death: nil) }
        let labels = PlayerNameDisplay.discussionNames(players)
        XCTAssertEqual(players.compactMap { labels[$0.id]?.prefix },
                       ["#1", "#2", "#3", "#4", "#5", "高木", "#7", "#8"])
        XCTAssertEqual(labels[players[0].id]?.seatNumber, "#1")
        XCTAssertEqual(labels[players[3].id]?.displayName, "#4")
        XCTAssertNil(labels[players[5].id]?.seatNumber)
        XCTAssertEqual(Set(labels.values.map { $0.prefix }).count, players.count)
        XCTAssertEqual(Set(labels.values.map { $0.displayName }).count, players.count)
        let crowded = (1...16).map { Player(id: UUID(), name: "参加者の\($0)", death: nil) }
        let crowdedLabels = PlayerNameDisplay.discussionNames(crowded)
        XCTAssertEqual(crowded.compactMap { crowdedLabels[$0.id]?.seatNumber }, (1...16).map { "#\($0)" })
    }

    func testCompactNamesRespectCharactersAndEmoji() {
        XCTAssertEqual(PlayerNameDisplay.compact("田中"), "田中")
        XCTAssertEqual(PlayerNameDisplay.compact("あいうえ"), "あいうえ")
        XCTAssertEqual(PlayerNameDisplay.compact("あいうえお"), "あいう…")
        XCTAssertEqual(PlayerNameDisplay.compact("👨‍👩‍👧‍👦あいうえ"), "👨‍👩‍👧‍👦あい…")
    }
}
