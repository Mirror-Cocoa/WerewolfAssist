import XCTest
import Foundation
import Combine
@testable import HyperWerewolfSupporter

final class PlayerSetupTests: XCTestCase {
    /// 仮名による空席補充、空席超過時の原子的拒否、対戦限定候補と名簿保存の分離を確認する。
    func testBatchSetupFillsSeatsWithoutPersistingTemporaryPlayers() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["自分", "既存", "仮1"])
                XCTAssertTrue(registry.save(to: defaults))
                let model = PlayerSetupViewModel(defaults: defaults)
                XCTAssertTrue(model.chooseSeatCount(4))
                XCTAssertTrue(model.togglePlayer(id: registry.players[1].id))
                let originalSelected = model.state.selectedPlayerIDs
                let originalIDs = model.state.registry.players.map(\.id)
                XCTAssertFalse(model.addParticipants(names: ["A", "B", "C"], saveToRegistry: false, selectForSeats: true))
                XCTAssertFalse(model.addParticipants(names: ["A", "既存"], saveToRegistry: true, selectForSeats: true))
                XCTAssertEqual(model.state.registry.players.map(\.id), originalIDs)
                XCTAssertEqual(model.state.selectedPlayerIDs, originalSelected)
                let placeholders = model.state.registry.previewPlaceholderNames(count: 2)
                XCTAssertEqual(placeholders.names, ["仮2", "仮3"])
                XCTAssertTrue(model.addParticipants(names: placeholders.names, saveToRegistry: false, selectForSeats: true))
                XCTAssertEqual(model.state.seatNames, ["自分", "既存", "仮2", "仮3"])
                let temporary = Set(model.state.selectedPlayerIDs.suffix(2))
                XCTAssertEqual(model.state.temporaryPlayerIDs, temporary)
                XCTAssertTrue(model.state.canStart)
                XCTAssertEqual(PlayerRegistry.load(from: defaults).players.map(\.id), originalIDs)
                XCTAssertTrue(model.addParticipant(name: "永続名"))
                XCTAssertEqual(model.state.registry.players.last?.name, "永続名")
                XCTAssertEqual(PlayerRegistry.load(from: defaults).players.map(\.name), ["自分", "既存", "仮1", "永続名"])
                let session = try XCTUnwrap(model.startSession())
                XCTAssertEqual(session.state.players.map(\.name), ["自分", "既存", "仮2", "仮3"])
                XCTAssertEqual(Set(session.state.players.suffix(2).map(\.id)), temporary)
                let reopened = PlayerSetupViewModel(defaults: defaults)
                XCTAssertTrue(reopened.state.temporaryPlayerIDs.isEmpty)
                XCTAssertFalse(reopened.state.registry.players.contains { temporary.contains($0.id) })
                XCTAssertFalse(model.addParticipants(names: ["開始後"], saveToRegistry: true, selectForSeats: false))
            }
        }
    }

    func testMissingParticipantsOrSelfAndInvalidSeatCount() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let empty = PlayerSetupViewModel(defaults: defaults)
                XCTAssertEqual(empty.state.requirement, .missingParticipants)
                XCTAssertFalse(empty.chooseSeatCount(4))
                XCTAssertNil(empty.startSession())
                var registry = try TestFixtures.registry(names: ["Alice", "Bob", "Carol", "Dave", "Eve"], selfIndex: nil)
                XCTAssertTrue(registry.save(to: defaults))
                let withoutSelf = PlayerSetupViewModel(defaults: defaults)
                XCTAssertEqual(withoutSelf.state.requirement, .missingSelf)
                XCTAssertFalse(withoutSelf.chooseSeatCount(4))
                registry.markYourself(id: registry.players[2].id)
                XCTAssertTrue(registry.save(to: defaults))
                let model = PlayerSetupViewModel(defaults: defaults)
                XCTAssertEqual(model.state.requirement, .chooseCount)
                XCTAssertEqual(model.state.selectedPlayerIDs, [registry.players[2].id])
                XCTAssertFalse(model.state.canStart)
                XCTAssertFalse(model.togglePlayer(id: registry.players[0].id))
                XCTAssertFalse(model.addParticipant(name: "早すぎる入力"))
                XCTAssertFalse(model.chooseSeatCount(3))
                XCTAssertFalse(model.chooseSeatCount(17))
                XCTAssertTrue(model.chooseSeatCount(4))
                XCTAssertFalse(model.chooseSeatCount(5))
                XCTAssertEqual(model.state.requirement, .ready)
                XCTAssertEqual(model.state.seatNames, ["Carol", nil, nil, nil])
            }
        }
    }

    func testSelectionOrderCapacityAndPublishedReadiness() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["Alice", "Bob", "Carol", "Dave", "Eve"], selfIndex: 2)
                XCTAssertTrue(registry.save(to: defaults))
                let ids = registry.players.map { $0.id }
                let model = PlayerSetupViewModel(defaults: defaults)
                var readiness: [Bool] = []
                let observer = model.$state.sink { readiness.append($0.canStart) }
                defer { observer.cancel() }
                XCTAssertTrue(model.chooseSeatCount(4))
                XCTAssertFalse(model.togglePlayer(id: ids[2]))
                XCTAssertFalse(model.togglePlayer(id: UUID()))
                XCTAssertTrue(model.togglePlayer(id: ids[4]))
                XCTAssertTrue(model.togglePlayer(id: ids[0]))
                XCTAssertFalse(model.state.canStart)
                XCTAssertNil(model.startSession())
                XCTAssertTrue(model.togglePlayer(id: ids[3]))
                XCTAssertTrue(model.state.canStart)
                XCTAssertEqual(readiness.last, true)
                XCTAssertEqual(model.state.selectedPlayerIDs, [ids[2], ids[4], ids[0], ids[3]])
                XCTAssertEqual(model.state.seatNames, ["Carol", "Eve", "Alice", "Dave"])
                XCTAssertFalse(model.togglePlayer(id: ids[1]))
                XCTAssertTrue(model.togglePlayer(id: ids[4]))
                XCTAssertFalse(model.state.canStart)
                XCTAssertEqual(readiness.last, false)
                XCTAssertEqual(model.state.seatNames, ["Carol", "Alice", "Dave", nil])
                XCTAssertTrue(model.togglePlayer(id: ids[1]))
                XCTAssertEqual(model.state.selectedPlayerIDs, [ids[2], ids[0], ids[3], ids[1]])
                XCTAssertTrue(model.state.canStart)
            }
        }
    }

    func testAddParticipantDoesNotSelectAndSessionStartsOnlyOnce() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["Alice", "Bob", "Carol", "Dave", "Eve"], selfIndex: 2)
                XCTAssertTrue(registry.save(to: defaults))
                let ids = registry.players.map { $0.id }
                let model = PlayerSetupViewModel(defaults: defaults)
                var readiness: [Bool] = []
                let observer = model.$state.sink { readiness.append($0.canStart) }
                defer { observer.cancel() }
                XCTAssertTrue(model.chooseSeatCount(4))
                for id in [ids[0], ids[3], ids[1]] { XCTAssertTrue(model.togglePlayer(id: id)) }
                let selectedBeforeAdd = model.state.selectedPlayerIDs
                XCTAssertFalse(model.addParticipant(name: " "))
                XCTAssertFalse(model.addParticipant(name: " Alice "))
                XCTAssertTrue(model.addParticipant(name: " 長い名前の新規参加者 "))
                let added = try XCTUnwrap(model.state.registry.players.last)
                XCTAssertEqual(added.name, "長い名前の新規参加者")
                XCTAssertEqual(model.state.selectedPlayerIDs, selectedBeforeAdd)
                XCTAssertEqual(PlayerRegistry.load(from: defaults).player(id: added.id)?.name, added.name)
                XCTAssertTrue(model.togglePlayer(id: ids[1]))
                XCTAssertTrue(model.togglePlayer(id: added.id))
                XCTAssertEqual(model.state.seatNames.compactMap { $0 }.last, added.name)
                XCTAssertEqual(PlayerNameDisplay.compact(added.name), "長い名…")
                let session = try XCTUnwrap(model.startSession())
                XCTAssertEqual(session.state.players.map { $0.id }, [ids[2], ids[0], ids[3], added.id])
                XCTAssertEqual(session.state.youPlayerId, ids[2])
                XCTAssertTrue(session.state.players.allSatisfy { $0.isAlive })
                XCTAssertEqual(session.state.currentDay, 1)
                XCTAssertTrue(model.state.hasStarted)
                XCTAssertFalse(model.state.canStart)
                XCTAssertEqual(readiness.last, false)
                XCTAssertNil(model.startSession())
                XCTAssertFalse(model.togglePlayer(id: ids[0]))
                XCTAssertFalse(model.addParticipant(name: "開始後"))
            }
        }
    }

    func testSixteenSeatsCannotStartWithOnlySixPlayers() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry()
                XCTAssertTrue(registry.save(to: defaults))
                let model = PlayerSetupViewModel(defaults: defaults)
                XCTAssertTrue(model.chooseSeatCount(16))
                XCTAssertEqual(model.state.seatNames.count, 16)
                for player in registry.players where player.id != registry.youPlayerId {
                    XCTAssertTrue(model.togglePlayer(id: player.id))
                }
                XCTAssertEqual(model.state.selectedPlayerIDs.count, 6)
                XCTAssertFalse(model.state.canStart)
                XCTAssertNil(model.startSession())
            }
        }
    }

    #if DEBUG
    /// UI テストのフィクスチャごとに名簿と本人指定の前提を分離し、空名簿のケースを維持する。
    func testUITestFixtureRegistryStates() {
        let expected = ["UI Alice", "UI Bob", "UI Carol", "UI Dave"]
        for fixture in UITestFixture.allCases {
            let registry = fixture.makeRegistry()
            let names = fixture == .resultTable ? (1...12).map { "参加者\($0)" } : expected
            XCTAssertEqual(registry.players.map(\.name), fixture == .empty ? [] : names)
            if fixture == .markedRoster || fixture == .readySetup || fixture == .resultTable {
                XCTAssertEqual(registry.youPlayerId, registry.players.first?.id)
            } else {
                XCTAssertNil(registry.youPlayerId)
            }
        }
    }

    /// 明示的な準備済みフィクスチャだけが人数と座席を設定し、通常の開始処理はまだ実行していないことを検証する。
    func testUITestFixturePreparesOnlyReadySetup() async throws {
        try await MainActor.run {
            for fixture in UITestFixture.allCases {
                try TestFixtures.withDefaults { defaults in
                    let registry = fixture.makeRegistry()
                    XCTAssertTrue(registry.save(to: defaults))
                    let model = PlayerSetupViewModel(defaults: defaults)
                    let initial = model.state.selectedPlayerIDs
                    fixture.prepareSetup(model)
                    XCTAssertFalse(model.state.hasStarted)
                    if fixture == .readySetup || fixture == .resultTable {
                        XCTAssertEqual(model.state.seatCount, fixture == .resultTable ? 12 : 4)
                        XCTAssertEqual(model.state.selectedPlayerIDs, registry.players.map(\.id))
                        XCTAssertTrue(model.state.canStart)
                        let session = try XCTUnwrap(model.startSession())
                        fixture.prepareResults(session)
                        XCTAssertEqual(session.latestDay, fixture == .resultTable ? 7 : 1)
                        XCTAssertEqual(session.claimants(for: .fortune).count, fixture == .resultTable ? 8 : 0)
                        XCTAssertEqual(session.claimants(for: .spirit).count, fixture == .resultTable ? 8 : 0)
                        XCTAssertEqual(session.state.fortuneResults.count, fixture == .resultTable ? 7 : 0)
                    } else {
                        XCTAssertNil(model.state.seatCount)
                        XCTAssertEqual(model.state.selectedPlayerIDs, initial)
                        XCTAssertFalse(model.state.canStart)
                    }
                    XCTAssertEqual(PlayerRegistry.load(from: defaults).players.map(\.id), registry.players.map(\.id))
                }
            }
        }
    }
    #endif
}

