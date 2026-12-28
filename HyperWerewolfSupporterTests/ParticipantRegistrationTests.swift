import XCTest
import Foundation
import Combine
@testable import HyperWerewolfSupporter

final class ParticipantRegistrationTests: XCTestCase {
    /// 名簿の一括確定は成功時だけ一度の通知と永続化を行い、失敗時やプレビュー時には保存しない。
    func testBulkRegistrationPreviewFailureAndPersistence() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["自分", "仮1"])
                XCTAssertTrue(registry.save(to: defaults))
                let model = ParticipantRegistrationViewModel(defaults: defaults)
                var publications = 0
                let subscription = model.$registry.sink { _ in publications += 1 }
                defer { subscription.cancel() }
                let previousData = defaults.data(forKey: PlayerRegistry.storageKey)
                let preview = model.registry.previewPlaceholderNames(count: 2)
                XCTAssertEqual(preview.names, ["仮2", "仮3"])
                XCTAssertFalse(model.addParticipants(names: ["OK", "自分"]))
                XCTAssertEqual(defaults.data(forKey: PlayerRegistry.storageKey), previousData)
                XCTAssertEqual(publications, 1)
                XCTAssertTrue(model.addParticipants(names: preview.names))
                XCTAssertEqual(publications, 2)
                XCTAssertEqual(model.registry.players.map(\.name), ["自分", "仮1", "仮2", "仮3"])
                let reopened = ParticipantRegistrationViewModel(defaults: defaults)
                XCTAssertEqual(reopened.registry.players.map(\.id), model.registry.players.map(\.id))
                XCTAssertEqual(reopened.registry.youPlayerId, registry.youPlayerId)
            }
        }
    }

    func testLegacyRegistrationAndEditingMode() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                defaults.set([["name": "旧A", "yourself": "あなた"], ["name": "旧B"]], forKey: "person")
                let model = ParticipantRegistrationViewModel(defaults: defaults)
                XCTAssertEqual(model.registry.players.map { $0.name }, ["旧A", "旧B"])
                XCTAssertEqual(model.registry.youPlayerId, model.registry.players.first?.id)
                XCTAssertNotNil(defaults.array(forKey: "person"))
                XCTAssertFalse(model.isEditing)
                model.setEditing(true)
                XCTAssertTrue(model.isEditing)
                model.setEditing(false)
                XCTAssertFalse(model.isEditing)
            }
        }
    }

    func testAddValidatesPublishesAndPersists() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["旧A", "旧B"])
                XCTAssertTrue(registry.save(to: defaults))
                let model = ParticipantRegistrationViewModel(defaults: defaults)
                let originalIDs = model.registry.players.map { $0.id }
                var publishedIDs: [[UUID]] = []
                let subscription = model.$registry.sink { publishedIDs.append($0.players.map { $0.id }) }
                defer { subscription.cancel() }
                XCTAssertEqual(publishedIDs, [originalIDs])

                model.beginAdding()
                XCTAssertEqual(model.editor, .add)
                XCTAssertFalse(model.saveName(" ", for: .add))
                XCTAssertFalse(model.saveName(" 旧A ", for: .add))
                XCTAssertEqual(model.editor, .add)
                XCTAssertEqual(publishedIDs.count, 1)
                XCTAssertTrue(model.saveName(" 新しく登録した参加者の長い名前 ", for: .add))
                XCTAssertNil(model.editor)
                XCTAssertEqual(model.registry.players.count, 3)
                let added = try XCTUnwrap(model.registry.players.last)
                XCTAssertEqual(added.name, "新しく登録した参加者の長い名前")
                XCTAssertEqual(publishedIDs.last, originalIDs + [added.id])
                XCTAssertEqual(PlayerRegistry.load(from: defaults).player(id: added.id)?.name, added.name)
            }
        }
    }

    func testRenameCancelAndIdentity() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["旧A", "旧B"])
                XCTAssertTrue(registry.save(to: defaults))
                let id = try XCTUnwrap(registry.youPlayerId)
                let model = ParticipantRegistrationViewModel(defaults: defaults)
                model.beginRenaming(id: id)
                let rename = try XCTUnwrap(model.editor)
                XCTAssertEqual(rename.initialName, "旧A")
                XCTAssertFalse(model.saveName("旧B", for: rename))
                XCTAssertEqual(model.editor, rename)
                model.editor = nil
                XCTAssertEqual(model.registry.player(id: id)?.name, "旧A")
                model.beginRenaming(id: id)
                let request = try XCTUnwrap(model.editor)
                XCTAssertTrue(model.saveName(" 自分 ", for: request))
                XCTAssertEqual(model.registry.player(id: id)?.name, "自分")
                XCTAssertEqual(model.registry.youPlayerId, id)
                XCTAssertEqual(PlayerRegistry.load(from: defaults).player(id: id)?.name, "自分")
            }
        }
    }

    func testRemoveAndMarkSelfRejectUnknownIDsAndPersist() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["A", "B", "C"])
                XCTAssertTrue(registry.save(to: defaults))
                let ids = registry.players.map { $0.id }
                let model = ParticipantRegistrationViewModel(defaults: defaults)
                XCTAssertTrue(model.markYourself(id: ids[2]))
                XCTAssertEqual(PlayerRegistry.load(from: defaults).youPlayerId, ids[2])
                XCTAssertFalse(model.markYourself(id: UUID()))
                XCTAssertFalse(model.remove(ids: [ids[1], UUID()]))
                XCTAssertEqual(model.registry.players.count, 3)
                XCTAssertTrue(model.remove(ids: [ids[2]]))
                XCTAssertNil(model.registry.youPlayerId)
                XCTAssertEqual(model.registry.players.map { $0.id }, Array(ids.prefix(2)))
                XCTAssertNil(PlayerRegistry.load(from: defaults).youPlayerId)
                XCTAssertFalse(model.saveName("消えた人", for: .rename(playerID: ids[2], currentName: "C")))
            }
        }
    }

    func testReloadReflectsChangesFromAnotherScreen() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                var registry = try TestFixtures.registry(names: ["自分", "B"])
                XCTAssertTrue(registry.save(to: defaults))
                let model = ParticipantRegistrationViewModel(defaults: defaults)
                XCTAssertTrue(registry.add(name: "別画面から追加"))
                XCTAssertTrue(registry.save(to: defaults))
                model.reload()
                XCTAssertEqual(model.registry.players.map { $0.id }, registry.players.map { $0.id })
                XCTAssertEqual(model.registry.players.last?.name, "別画面から追加")
                let reopened = ParticipantRegistrationViewModel(defaults: defaults)
                XCTAssertEqual(reopened.registry.players.map { $0.id }, model.registry.players.map { $0.id })
                XCTAssertEqual(reopened.registry.players.first?.name, "自分")
            }
        }
    }
}

