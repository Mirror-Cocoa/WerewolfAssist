import XCTest
import Foundation
@testable import HyperWerewolfSupporter

// テストごとに新しい名簿・ゲームを作り、実際の名簿とは分離する。
enum TestFixtures {
    static func registry(names: [String] = ["A", "B", "C", "D", "E", "F"],
                         selfIndex: Int? = 0) throws -> PlayerRegistry {
        var registry = PlayerRegistry()
        for name in names {
            guard registry.add(name: name) else { throw FixtureError.invalidRegistry }
        }
        guard registry.players.count == names.count else { throw FixtureError.invalidRegistry }
        if let index = selfIndex {
            let player = try XCTUnwrap(registry.players.indices.contains(index) ? registry.players[index] : nil)
            registry.markYourself(id: player.id)
        }
        return registry
    }

    static func session(names: [String] = ["A", "B", "C", "D", "E", "F"]) throws -> GameSession {
        let registry = try registry(names: names)
        let ids = registry.players.map { $0.id }
        let session = try XCTUnwrap(GameSession(registry: registry, seatIDs: ids, seatCount: names.count))
        guard session.state.players.map({ $0.id }) == ids else { throw FixtureError.invalidRegistry }
        return session
    }

    // standard を使用しない。成功・失敗・throw のいずれでも後片付けする。
    static func withDefaults<T>(_ body: (UserDefaults) throws -> T) throws -> T {
        let suite = "Werewolf.XCTest." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        return try body(defaults)
    }

    private enum FixtureError: Error { case invalidRegistry }
}
