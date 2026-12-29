import Foundation
import Combine

// 初期配置に必要な画面状態を一つの値として公開する。
struct PlayerSetupState {
    enum Requirement: Equatable {
        case missingParticipants, missingSelf, chooseCount, ready
    }

    var registry: PlayerRegistry
    var regulation: VillageRegulation?
    /// 座席数は確定済みの村設定から導出し、二重管理しない。
    var seatCount: Int? { regulation?.totalCount }
    // 今回の対戦だけの候補は、画面・対戦からは参照できるが永続名簿に保存しない。
    var temporaryPlayerIDs: Set<UUID> = []
    // 選択順が座席順。本人は必ず0番目。
    var selectedPlayerIDs: [UUID]
    var hasStarted = false

    /// 確定済みのレギュレーションと名簿から、選択前の初期配置を構成する。
    init(registry: PlayerRegistry, regulation: VillageRegulation? = nil) {
        self.registry = registry
        self.regulation = regulation
        selectedPlayerIDs = registry.youPlayerId.map { [$0] } ?? []
    }

    var requirement: Requirement {
        if registry.players.isEmpty { return .missingParticipants }
        if registry.youPlayerId == nil { return .missingSelf }
        return seatCount == nil ? .chooseCount : .ready
    }

    // 選択状態から計算する派生状態。別々のフラグやラベルに値を保存しない。
    var canStart: Bool {
        guard let count = seatCount, VillageRegulation.supportedCounts.contains(count),
              !hasStarted, let you = registry.youPlayerId,
              selectedPlayerIDs.first == you,
              selectedPlayerIDs.count == count,
              Set(selectedPlayerIDs).count == count else { return false }
        return selectedPlayerIDs.allSatisfy { registry.player(id: $0) != nil }
    }

    var seatNames: [String?] {
        guard let count = seatCount else { return [] }
        return (0..<count).map { index in
            guard selectedPlayerIDs.indices.contains(index) else { return nil }
            return registry.player(id: selectedPlayerIDs[index])?.name
        }
    }

    var canAddParticipant: Bool {
        return requirement == .ready && !hasStarted
    }

    func canToggle(id: UUID) -> Bool {
        guard let count = seatCount, !hasStarted,
              id != registry.youPlayerId, registry.player(id: id) != nil else { return false }
        return selectedPlayerIDs.contains(id) || selectedPlayerIDs.count < count
    }
}

@MainActor
final class PlayerSetupViewModel: ObservableObject {
    @Published private(set) var state: PlayerSetupState
    private let defaults: UserDefaults

    /// 名簿と確定済みの配役を受け取り、人数入力のない初期配置を準備する。
    init(defaults: UserDefaults = .standard, regulation: VillageRegulation? = nil) {
        self.defaults = defaults
        state = PlayerSetupState(registry: PlayerRegistry.load(from: defaults), regulation: regulation)
    }

    /// 従来の人数指定APIではおすすめ配役を生成する。通常画面は確定済み配役を直接受け取る。
    @discardableResult
    func chooseSeatCount(_ count: Int) -> Bool {
        guard state.requirement == .chooseCount, VillageRegulation.supportedCounts.contains(count),
              !state.hasStarted, let configuration = RegulationDraft(totalCount: count).configuration else { return false }
        var updated = state
        updated.regulation = configuration
        state = updated
        return true
    }

    @discardableResult
    func togglePlayer(id: UUID) -> Bool {
        guard state.canToggle(id: id) else { return false }
        var updated = state
        if let index = updated.selectedPlayerIDs.firstIndex(of: id) {
            updated.selectedPlayerIDs.remove(at: index)
        } else {
            updated.selectedPlayerIDs.append(id)
        }
        state = updated
        return true
    }

    /// 既存の一人追加は、名簿保存かつ未選択という現在の動作を維持する。
    @discardableResult
    func addParticipant(name: String) -> Bool {
        addParticipants(names: [name], saveToRegistry: true, selectForSeats: false)
    }

    /// 初期配置に新しい候補を追加する。選択への反映は任意とし、自動配置時に空席を超えたら全件拒否する。
    /// 対戦限定の参加者を永続名簿から除外して保存するため、後から通常登録しても限定候補が混入しない。
    @discardableResult
    func addParticipants(names: [String], saveToRegistry: Bool, selectForSeats: Bool) -> Bool {
        guard state.canAddParticipant, let count = state.seatCount else { return false }
        if selectForSeats && names.count > count - state.selectedPlayerIDs.count { return false }

        var updated = state
        let previousCount = updated.registry.players.count
        guard updated.registry.addNames(names) else { return false }
        let addedIDs = updated.registry.players.dropFirst(previousCount).map(\.id)
        if saveToRegistry {
            let durable = PlayerRegistry(
                players: updated.registry.players.filter { !updated.temporaryPlayerIDs.contains($0.id) },
                youPlayerId: updated.registry.youPlayerId
            )
            guard durable.save(to: defaults) else { return false }
        } else {
            updated.temporaryPlayerIDs.formUnion(addedIDs)
        }
        if selectForSeats { updated.selectedPlayerIDs.append(contentsOf: addedIDs) }
        state = updated
        return true
    }

    /// レギュレーションを変更せず対戦セッションに渡し、二重開始を防ぐ。
    func startSession() -> GameSession? {
        guard state.canStart, let regulation = state.regulation,
              let session = GameSession(registry: state.registry,
                                        seatIDs: state.selectedPlayerIDs,
                                        seatCount: regulation.totalCount, regulation: regulation) else { return nil }
        // 実際に生成できた時点で再実行を防ぐ。生成したセッションの参照だけを返す。
        var updated = state
        updated.hasStarted = true
        state = updated
        return session
    }
}

