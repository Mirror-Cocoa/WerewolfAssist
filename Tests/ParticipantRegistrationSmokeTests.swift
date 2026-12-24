// 実行方法は docs/participant-registration-swiftui.md を参照。
import Foundation
import Combine

@main
struct ParticipantRegistrationSmokeTests {
    @MainActor
    static func main() {
        let suite = "ParticipantRegistrationTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("test defaults") }
        defer { defaults.removePersistentDomain(forName: suite) }

        // 旧名簿を ViewModel からも読み込める。実際の端末の名簿は触らない。
        defaults.set([["name": "旧A", "yourself": "あなた"], ["name": "旧B"]], forKey: "person")
        let model = ParticipantRegistrationViewModel(defaults: defaults)
        let originalIDs = model.registry.players.map { $0.id }
        precondition(originalIDs.count == 2)
        precondition(model.registry.youPlayerId == originalIDs[0])
        precondition(defaults.array(forKey: "person") != nil)
        precondition(!model.isEditing)
        model.setEditing(true)
        precondition(model.isEditing)
        model.setEditing(false)
        precondition(!model.isEditing)

        var publishedIDs: [[UUID]] = []
        let subscription = model.$registry.sink { registry in
            publishedIDs.append(registry.players.map { $0.id })
        }
        defer { subscription.cancel() }
        precondition(publishedIDs == [originalIDs])

        // 名前の空欄・重複を拒否し、入力シートを維持。
        model.beginAdding()
        precondition(model.editor == .add)
        precondition(!model.saveName(" ", for: .add))
        precondition(!model.saveName(" 旧A ", for: .add))
        precondition(model.editor == .add)
        precondition(publishedIDs.count == 1)
        precondition(model.saveName(" 新しく登録した参加者の長い名前 ", for: .add))
        precondition(model.editor == nil)
        guard let added = model.registry.players.last else { fatalError("added player") }
        precondition(added.name == "新しく登録した参加者の長い名前")
        precondition(model.registry.players.count == 3)
        precondition(publishedIDs.last == originalIDs + [added.id])
        precondition(PlayerRegistry.load(from: defaults).player(id: added.id)?.name == added.name)

        // 名前変更では UUID を維持。キャンセルは名簿を変更しない。
        model.beginRenaming(id: originalIDs[0])
        guard let rename = model.editor else { fatalError("rename request") }
        precondition(rename.initialName == "旧A")
        precondition(!model.saveName("旧B", for: rename))
        precondition(model.editor == rename)
        model.editor = nil
        precondition(model.registry.player(id: originalIDs[0])?.name == "旧A")
        model.beginRenaming(id: originalIDs[0])
        guard let request = model.editor else { fatalError("rename request") }
        precondition(model.saveName(" 自分 ", for: request))
        precondition(model.registry.player(id: originalIDs[0])?.name == "自分")
        precondition(model.registry.youPlayerId == originalIDs[0])

        // 本人変更と削除を保存し、他の参加者は保持する。
        precondition(model.markYourself(id: added.id))
        precondition(PlayerRegistry.load(from: defaults).youPlayerId == added.id)
        precondition(!model.markYourself(id: UUID()))
        precondition(!model.remove(ids: [originalIDs[1], UUID()]))
        precondition(model.registry.players.count == 3)
        precondition(model.remove(ids: [added.id]))
        precondition(model.registry.youPlayerId == nil)
        precondition(model.registry.players.map { $0.id } == originalIDs)
        precondition(PlayerRegistry.load(from: defaults).youPlayerId == nil)
        precondition(!model.saveName("消えた人", for: .rename(playerID: added.id, currentName: added.name)))

        // 初期配置画面などが名簿を更新した場合、再表示で反映する。
        var outsideRegistry = PlayerRegistry.load(from: defaults)
        precondition(outsideRegistry.add(name: "別画面から追加"))
        precondition(outsideRegistry.save(to: defaults))
        model.reload()
        precondition(model.registry.players.map { $0.id } == outsideRegistry.players.map { $0.id })
        precondition(model.registry.players.last?.name == "別画面から追加")

        let reopened = ParticipantRegistrationViewModel(defaults: defaults)
        precondition(reopened.registry.players.map { $0.id } == model.registry.players.map { $0.id })
        precondition(reopened.registry.players.first?.name == "自分")
        print("Participant registration smoke tests passed")
    }
}
