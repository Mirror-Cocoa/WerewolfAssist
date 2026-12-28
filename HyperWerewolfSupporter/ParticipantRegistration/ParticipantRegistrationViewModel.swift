import Foundation
import Combine

// UUID で編集対象を識別し、リストの行番号に依存しない。
enum ParticipantNameRequest: Identifiable, Equatable {
    case add
    case rename(playerID: UUID, currentName: String)

    var id: String {
        switch self {
        case .add: return "add"
        case .rename(let playerID, _): return playerID.uuidString
        }
    }

    var initialName: String {
        switch self {
        case .add: return ""
        case .rename(_, let currentName): return currentName
        }
    }

    var title: String {
        switch self {
        case .add: return "参加者の登録"
        case .rename: return "参加者名の編集"
        }
    }
}

@MainActor
final class ParticipantRegistrationViewModel: ObservableObject {
    // 書き換えはこの ViewModel を経由し、View には読み取り専用で公開する。
    @Published private(set) var registry: PlayerRegistry
    @Published private(set) var isEditing = false
    @Published var editor: ParticipantNameRequest?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        registry = PlayerRegistry.load(from: defaults)
    }

    func reload() {
        registry = PlayerRegistry.load(from: defaults)
    }

    func setEditing(_ editing: Bool) {
        isEditing = editing
    }

    func beginAdding() {
        editor = .add
    }

    func beginRenaming(id: UUID) {
        guard let player = registry.player(id: id) else { return }
        editor = .rename(playerID: id, currentName: player.name)
    }

    @discardableResult
    func saveName(_ name: String, for request: ParticipantNameRequest) -> Bool {
        var updated = registry
        let accepted: Bool
        switch request {
        case .add:
            accepted = updated.add(name: name)
        case .rename(let id, _):
            accepted = updated.rename(id: id, name: name)
        }
        guard accepted, commit(updated) else { return false }
        editor = nil
        return true
    }

    /// 全件の検証と永続化を一度だけ実施し、成功した名簿だけを画面へ公開する。
    @discardableResult
    func addParticipants(names: [String]) -> Bool {
        var updated = registry
        guard updated.addNames(names) else { return false }
        return commit(updated)
    }

    @discardableResult
    func remove(ids: [UUID]) -> Bool {
        guard !ids.isEmpty, ids.allSatisfy({ registry.player(id: $0) != nil }) else { return false }
        var updated = registry
        ids.forEach { updated.remove(id: $0) }
        return commit(updated)
    }

    @discardableResult
    func markYourself(id: UUID) -> Bool {
        guard registry.player(id: id) != nil else { return false }
        var updated = registry
        updated.markYourself(id: id)
        return commit(updated)
    }

    // 名前の検証は PlayerRegistry に任せ、保存できた状態だけを View に通知する。
    private func commit(_ updated: PlayerRegistry) -> Bool {
        guard updated.save(to: defaults) else { return false }
        registry = updated
        return true
    }
}

