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
    // 座席番号を配列の添字で表し、空席もnilとして保持する。本人は必ず0番目。
    var seatPlayerIDs: [UUID?]
    // 人数を減らした際の再配置案内に使用する。参加者を名簿から削除した人数ではない。
    var returnedPlayerCount = 0
    var hasStarted = false

    /// 確定済みのレギュレーションと名簿から、本人だけを固定席に配置する。
    init(registry: PlayerRegistry, regulation: VillageRegulation? = nil) {
        self.registry = registry
        self.regulation = regulation
        seatPlayerIDs = Array(repeating: nil, count: regulation?.totalCount ?? 1)
        seatPlayerIDs[0] = registry.youPlayerId
    }

    /// 実際に割り当てた人のUUIDを席順で返す。空席を含む割当の正本ではない。
    var selectedPlayerIDs: [UUID] { seatPlayerIDs.compactMap { $0 } }

    /// 名簿・本人登録・卓人数の各段階を区別する。
    var requirement: Requirement {
        if registry.players.isEmpty { return .missingParticipants }
        if registry.youPlayerId == nil { return .missingSelf }
        return seatCount == nil ? .chooseCount : .ready
    }

    /// 全席に重複のない登録済み参加者がそろい、本人が固定席にいる場合だけ開始可能。
    var canStart: Bool {
        guard let count = seatCount, VillageRegulation.supportedCounts.contains(count),
              !hasStarted, let you = registry.youPlayerId,
              seatPlayerIDs.count == count, seatPlayerIDs[0] == you else { return false }
        let assigned = selectedPlayerIDs
        return assigned.count == count && Set(assigned).count == count
            && assigned.allSatisfy { registry.player(id: $0) != nil }
    }

    /// 空席を詰めず、同じ添字の座席名を返す。
    var seatNames: [String?] {
        guard seatCount != nil else { return [] }
        return seatPlayerIDs.map { id in id.flatMap { registry.player(id: $0)?.name } }
    }

    /// 未配置参加者と追加操作を扱えるのは、確定済みの初期配置中だけ。
    var canAddParticipant: Bool {
        requirement == .ready && !hasStarted
    }

    /// 本人を除く参加者について、タップで割当・解除できる条件を確認する。
    func canToggle(id: UUID) -> Bool {
        guard canAddParticipant, id != registry.youPlayerId,
              registry.player(id: id) != nil else { return false }
        return seatIndex(for: id) != nil || seatPlayerIDs.contains(nil)
    }

    /// UIで座席番号や配置先を表示するために、UUIDから現在の位置を取得する。
    func seatIndex(for id: UUID) -> Int? {
        seatPlayerIDs.firstIndex(of: id)
    }
}

@MainActor
final class PlayerSetupViewModel: ObservableObject {
    @Published private(set) var state: PlayerSetupState
    private let defaults: UserDefaults
    // 別の初期配置・外部のテキスト入力による誤ったドロップを除外する。
    let dragScope = UUID()

    /// 名簿と確定済みの配役を受け取り、人数入力のない初期配置を準備する。
    init(defaults: UserDefaults = .standard, regulation: VillageRegulation? = nil) {
        self.defaults = defaults
        state = PlayerSetupState(registry: PlayerRegistry.load(from: defaults), regulation: regulation)
    }

    /// 従来の人数指定APIではおすすめ配役を生成する。通常画面は確定済み配役を直接受け取る。
    @discardableResult
    func chooseSeatCount(_ count: Int) -> Bool {
        guard state.requirement == .chooseCount, VillageRegulation.supportedCounts.contains(count),
              let configuration = RegulationDraft(totalCount: count).configuration else { return false }
        return updateRegulation(configuration)
    }

    /// 配役の再編集後も有効範囲の席を保持する。人数を減らした際は範囲外の人だけを未配置へ戻す。
    /// 仮名の参加者も今回の名簿に残し、登録名簿の削除や書き換えを行わない。
    @discardableResult
    func updateRegulation(_ regulation: VillageRegulation) -> Bool {
        guard state.requirement == .chooseCount || state.requirement == .ready,
              !state.hasStarted else { return false }
        var updated = state
        let count = regulation.totalCount
        let oldSeats = state.seatPlayerIDs
        if count < oldSeats.count {
            updated.returnedPlayerCount = oldSeats.dropFirst(count).compactMap { $0 }.count
            updated.seatPlayerIDs = Array(oldSeats.prefix(count))
        } else if count > oldSeats.count {
            updated.returnedPlayerCount = 0
            updated.seatPlayerIDs.append(contentsOf: Array(repeating: nil, count: count - oldSeats.count))
        }
        updated.regulation = regulation
        state = updated
        return true
    }

    /// タップによる補助操作は最初の空席へ配置、またはその席だけ解除する。
    /// 既に手動配置した他の人の位置を詰めて動かすことはない。
    @discardableResult
    func togglePlayer(id: UUID) -> Bool {
        guard state.canToggle(id: id) else { return false }
        if state.seatIndex(for: id) != nil { return removePlayerFromSeat(id: id) }
        guard let index = state.seatPlayerIDs.firstIndex(of: nil) else { return false }
        return placePlayer(id: id, at: index)
    }

    /// 指定位置に参加者を配置する。配置済み同士は交換、未配置の人で置換した場合は元の人を候補へ戻す。
    /// 固定席、範囲外、未登録ID、開始後の操作は全て変更前に拒否する。
    @discardableResult
    func placePlayer(id: UUID, at index: Int) -> Bool {
        guard state.canAddParticipant, index > 0, state.seatPlayerIDs.indices.contains(index),
              id != state.registry.youPlayerId, state.registry.player(id: id) != nil else { return false }
        var updated = state
        if let source = state.seatIndex(for: id) {
            guard source > 0 else { return false }
            if source == index { return true }
            updated.seatPlayerIDs.swapAt(source, index)
        } else {
            updated.seatPlayerIDs[index] = id
        }
        state = updated
        return true
    }

    /// 指定した人だけを空席に戻す。名簿を消さず、他の席の並びも変更しない。
    @discardableResult
    func removePlayerFromSeat(id: UUID) -> Bool {
        guard state.canAddParticipant, id != state.registry.youPlayerId,
              let index = state.seatIndex(for: id), index > 0 else { return false }
        var updated = state
        updated.seatPlayerIDs[index] = nil
        state = updated
        return true
    }

    /// 既存の一人追加は、名簿保存かつ未選択という現在の動作を維持する。
    @discardableResult
    func addParticipant(name: String) -> Bool {
        addParticipants(names: [name], saveToRegistry: true, selectForSeats: false)
    }

    /// 初期配置に新しい候補を追加する。自動配置では前から順に空席だけを埋め、既存の割当は維持する。
    /// 空席超過は全件拒否し、対戦限定の参加者を永続名簿から除いて保存する。
    @discardableResult
    func addParticipants(names: [String], saveToRegistry: Bool, selectForSeats: Bool) -> Bool {
        guard state.canAddParticipant else { return false }
        let emptySeats = state.seatPlayerIDs.indices.filter { state.seatPlayerIDs[$0] == nil }
        if selectForSeats && names.count > emptySeats.count { return false }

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
        if selectForSeats {
            for (index, id) in zip(emptySeats, addedIDs) { updated.seatPlayerIDs[index] = id }
        }
        state = updated
        return true
    }

    /// 全席の割当を固定席から順にGameSessionへ引き継ぎ、二重開始を防ぐ。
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
