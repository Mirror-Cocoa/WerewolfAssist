import Foundation
import Combine

// 初期配置に必要な画面状態を一つの値として公開する。
struct PlayerSetupState {
    enum Requirement: Equatable {
        case missingParticipants, missingSelf, chooseCount, ready
    }

    var registry: PlayerRegistry
    var seatCount: Int? = nil
    // 選択順が座席順。本人は必ず0番目。
    var selectedPlayerIDs: [UUID]
    var hasStarted = false

    init(registry: PlayerRegistry) {
        self.registry = registry
        selectedPlayerIDs = registry.youPlayerId.map { [$0] } ?? []
    }

    var requirement: Requirement {
        if registry.players.isEmpty { return .missingParticipants }
        if registry.youPlayerId == nil { return .missingSelf }
        return seatCount == nil ? .chooseCount : .ready
    }

    // 選択状態から計算する派生状態。別々のフラグやラベルに値を保存しない。
    var canStart: Bool {
        guard let count = seatCount, (4...16).contains(count),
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

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state = PlayerSetupState(registry: PlayerRegistry.load(from: defaults))
    }

    @discardableResult
    func chooseSeatCount(_ count: Int) -> Bool {
        guard state.requirement == .chooseCount, (4...16).contains(count),
              !state.hasStarted else { return false }
        var updated = state
        updated.seatCount = count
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

    @discardableResult
    func addParticipant(name: String) -> Bool {
        guard state.canAddParticipant else { return false }
        var updated = state
        // 空欄・重複の検証と名簿の保存は既存の PlayerRegistry に任せる。
        guard updated.registry.add(name: name), updated.registry.save(to: defaults) else { return false }
        // 従来どおり、新規登録した参加者は選択されていない状態で一覧に追加する。
        state = updated
        return true
    }

    func startSession() -> GameSession? {
        guard state.canStart, let count = state.seatCount,
              let session = GameSession(registry: state.registry,
                                        seatIDs: state.selectedPlayerIDs,
                                        seatCount: count) else { return nil }
        // 実際に生成できた時点で再実行を防ぐ。生成したセッションの参照だけを返す。
        var updated = state
        updated.hasStarted = true
        state = updated
        return session
    }
}
