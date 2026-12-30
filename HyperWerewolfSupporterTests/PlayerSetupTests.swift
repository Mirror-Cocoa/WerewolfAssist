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

    /// 配置前の前提条件と未確定人数、不正な卓人数を拒否することを確認する。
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

    /// 従来のタップによる先頭空席への配置、解除時の座席維持、開始可否の通知を確認する。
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
                XCTAssertEqual(model.state.seatNames, ["Carol", nil, "Alice", "Dave"])
                XCTAssertTrue(model.togglePlayer(id: ids[1]))
                XCTAssertEqual(model.state.selectedPlayerIDs, [ids[2], ids[1], ids[0], ids[3]])
                XCTAssertTrue(model.state.canStart)
            }
        }
    }

    /// 追加した参加者を自動では配置せず、座席順の対戦生成を一度だけ許可することを確認する。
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

    /// 卓人数に満たない場合に座席数が維持され、開始が禁止されることを確認する。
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

    /// 任意の空席・交換・置換・解除をUUIDで操作し、本人固定と不正操作時の原子的な拒否を確認する。
    func testDirectPlacementSwapReplacementAndRemoval() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["自分", "A", "B", "C", "D"])
                XCTAssertTrue(registry.save(to: defaults))
                let ids = registry.players.map(\.id)
                let model = PlayerSetupViewModel(defaults: defaults)
                XCTAssertTrue(model.chooseSeatCount(4))
                XCTAssertTrue(model.placePlayer(id: ids[1], at: 3))
                XCTAssertEqual(model.state.seatNames, ["自分", nil, nil, "A"])
                XCTAssertFalse(model.state.canStart)
                XCTAssertTrue(model.togglePlayer(id: ids[2]))
                XCTAssertEqual(model.state.seatNames, ["自分", "B", nil, "A"])

                // 本人の席、本人の移動、未登録ID、範囲外、未配置の解除は全て拒否。
                let before = model.state.seatPlayerIDs
                XCTAssertFalse(model.placePlayer(id: ids[1], at: 0))
                XCTAssertFalse(model.placePlayer(id: ids[0], at: 2))
                XCTAssertFalse(model.placePlayer(id: UUID(), at: 2))
                XCTAssertFalse(model.placePlayer(id: ids[1], at: -1))
                XCTAssertFalse(model.placePlayer(id: ids[1], at: 4))
                XCTAssertFalse(model.removePlayerFromSeat(id: ids[0]))
                XCTAssertFalse(model.removePlayerFromSeat(id: ids[4]))
                XCTAssertEqual(model.state.seatPlayerIDs, before)

                XCTAssertTrue(model.placePlayer(id: ids[1], at: 2))
                XCTAssertEqual(model.state.seatNames, ["自分", "B", "A", nil])
                XCTAssertTrue(model.placePlayer(id: ids[1], at: 1))
                XCTAssertEqual(model.state.seatNames, ["自分", "A", "B", nil])
                XCTAssertTrue(model.placePlayer(id: ids[1], at: 1))
                XCTAssertTrue(model.placePlayer(id: ids[3], at: 1))
                XCTAssertEqual(model.state.seatNames, ["自分", "C", "B", nil])
                XCTAssertNil(model.state.seatIndex(for: ids[1]))
                XCTAssertNotNil(model.state.registry.player(id: ids[1]))
                XCTAssertTrue(model.removePlayerFromSeat(id: ids[2]))
                XCTAssertEqual(model.state.seatNames, ["自分", "C", nil, nil])

                XCTAssertTrue(model.placePlayer(id: ids[4], at: 3))
                XCTAssertTrue(model.togglePlayer(id: ids[1]))
                XCTAssertTrue(model.state.canStart)
                XCTAssertEqual(model.state.seatNames, ["自分", "C", "A", "D"])
                // 満席でも未配置の人で置換できるが、タップによる定員超過は拒否。
                XCTAssertFalse(model.togglePlayer(id: ids[2]))
                XCTAssertTrue(model.placePlayer(id: ids[2], at: 2))
                XCTAssertEqual(model.state.seatNames, ["自分", "C", "B", "D"])
                XCTAssertTrue(model.state.canStart)
                let session = try XCTUnwrap(model.startSession())
                XCTAssertEqual(session.state.players.map(\.id), [ids[0], ids[3], ids[2], ids[4]])
                XCTAssertFalse(model.placePlayer(id: ids[2], at: 3))
                XCTAssertFalse(model.removePlayerFromSeat(id: ids[3]))
            }
        }
    }

    /// 4〜16人の全卓人数で飛び飛びの座席を埋め、最終的な座席順でセッションを開始できることを確認する。
    func testEverySupportedSeatCountUsesExplicitSeatOrder() async throws {
        try await MainActor.run {
            for count in VillageRegulation.supportedCounts {
                try TestFixtures.withDefaults { defaults in
                    let registry = try TestFixtures.registry(names: (1...17).map { "参加者\($0)" })
                    XCTAssertTrue(registry.save(to: defaults))
                    let ids = registry.players.map(\.id)
                    let model = PlayerSetupViewModel(defaults: defaults)
                    XCTAssertTrue(model.chooseSeatCount(count))
                    for index in (1..<count).reversed() {
                        XCTAssertTrue(model.placePlayer(id: ids[index], at: index))
                        XCTAssertEqual(model.state.canStart, index == 1)
                    }
                    let session = try XCTUnwrap(model.startSession())
                    XCTAssertEqual(session.state.players.map(\.id), Array(ids.prefix(count)))
                }
            }
        }
    }

    /// 飛び飛びの空席だけを一括補充し、配役変更からの復帰時も仮名と既存の割当を維持する。
    /// 減員で範囲外になった人は未配置に戻り、名簿から失われない。
    func testBatchFillsGapsAndResizingKeepsCandidates() async throws {
        try await MainActor.run {
            try TestFixtures.withDefaults { defaults in
                let registry = try TestFixtures.registry(names: ["自分", "A", "B"])
                XCTAssertTrue(registry.save(to: defaults))
                let ids = registry.players.map(\.id)
                let model = PlayerSetupViewModel(defaults: defaults)
                XCTAssertTrue(model.chooseSeatCount(6))
                XCTAssertTrue(model.placePlayer(id: ids[1], at: 3))
                XCTAssertTrue(model.placePlayer(id: ids[2], at: 5))
                XCTAssertTrue(model.addParticipants(names: ["仮1", "仮2", "仮3"], saveToRegistry: false, selectForSeats: true))
                XCTAssertEqual(model.state.seatNames, ["自分", "仮1", "仮2", "A", "仮3", "B"])
                XCTAssertTrue(model.state.canStart)

                let temporary = model.state.temporaryPlayerIDs
                let four = try XCTUnwrap(RegulationDraft(totalCount: 4).configuration)
                XCTAssertTrue(model.updateRegulation(four))
                XCTAssertEqual(model.state.seatNames, ["自分", "仮1", "仮2", "A"])
                XCTAssertEqual(model.state.returnedPlayerCount, 2)
                XCTAssertEqual(model.state.temporaryPlayerIDs, temporary)
                XCTAssertNil(model.state.seatIndex(for: ids[2]))
                XCTAssertNotNil(model.state.registry.players.first { $0.name == "仮3" })
                XCTAssertTrue(model.state.canStart)
                XCTAssertEqual(PlayerRegistry.load(from: defaults).players.map(\.id), ids)

                let six = try XCTUnwrap(RegulationDraft(totalCount: 6).configuration)
                XCTAssertTrue(model.updateRegulation(six))
                XCTAssertEqual(model.state.seatNames, ["自分", "仮1", "仮2", "A", nil, nil])
                XCTAssertFalse(model.state.canStart)
                XCTAssertTrue(model.togglePlayer(id: ids[2]))
                XCTAssertTrue(model.togglePlayer(id: try XCTUnwrap(model.state.registry.players.first { $0.name == "仮3" }).id))
                XCTAssertTrue(model.state.canStart)
                XCTAssertEqual(model.state.seatNames, ["自分", "仮1", "仮2", "A", "B", "仮3"])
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
