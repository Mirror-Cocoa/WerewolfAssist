// 実行方法は docs/player-setup-swiftui.md を参照。
import Foundation
import Combine

@main
struct PlayerSetupSmokeTests {
    @MainActor
    /// 初期配置の基本操作と全卓人数の座席座標を検証する。
    static func main() {
        testSelection()
        testSeatFrames()
        print("Player setup smoke tests passed")
    }

    @MainActor
    /// 参加者の選択、解除、追加、重複開始防止の回帰を確認する。
    private static func testSelection() {
        let suite = "PlayerSetupTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("test defaults") }
        defer { defaults.removePersistentDomain(forName: suite) }

        let empty = PlayerSetupViewModel(defaults: defaults)
        precondition(empty.state.requirement == .missingParticipants)
        precondition(!empty.chooseSeatCount(4))
        precondition(empty.startSession() == nil)

        var registry = PlayerRegistry()
        for name in ["Alice", "Bob", "Carol", "Dave", "Eve"] {
            precondition(registry.add(name: name))
        }
        precondition(registry.save(to: defaults))
        let withoutSelf = PlayerSetupViewModel(defaults: defaults)
        precondition(withoutSelf.state.requirement == .missingSelf)
        precondition(!withoutSelf.chooseSeatCount(4))

        let ids = registry.players.map { $0.id }
        registry.markYourself(id: ids[2])
        precondition(registry.save(to: defaults))
        let model = PlayerSetupViewModel(defaults: defaults)
        precondition(model.state.requirement == .chooseCount)
        precondition(model.state.selectedPlayerIDs == [ids[2]])
        precondition(!model.state.canStart)
        precondition(!model.togglePlayer(id: ids[0]))
        precondition(!model.addParticipant(name: "早すぎる入力"))

        // Published の通知値を検証する。UIKit側の「次へ」はこの派生状態を使用する。
        var readiness: [Bool] = []
        let observer = model.$state.sink { readiness.append($0.canStart) }
        defer { observer.cancel() }

        precondition(!model.chooseSeatCount(3))
        precondition(!model.chooseSeatCount(17))
        precondition(model.chooseSeatCount(4))
        precondition(!model.chooseSeatCount(5))
        precondition(model.state.requirement == .ready)
        precondition(model.state.seatNames == ["Carol", nil, nil, nil])
        precondition(!model.togglePlayer(id: ids[2])) // 本人は解除不可
        precondition(!model.togglePlayer(id: UUID())) // 未登録ID

        // 登録順とは異なる順で選択する。
        precondition(model.togglePlayer(id: ids[4]))
        precondition(model.togglePlayer(id: ids[0]))
        precondition(!model.state.canStart)
        precondition(model.startSession() == nil)
        precondition(model.togglePlayer(id: ids[3]))
        precondition(model.state.canStart)
        precondition(readiness.last == true)
        precondition(model.state.selectedPlayerIDs == [ids[2], ids[4], ids[0], ids[3]])
        precondition(model.state.seatNames == ["Carol", "Eve", "Alice", "Dave"])
        precondition(!model.togglePlayer(id: ids[1])) // 定員超過を防ぐ

        // 解除しても他席の位置は変わらず、再選択は最初の空席。
        precondition(model.togglePlayer(id: ids[4]))
        precondition(!model.state.canStart && readiness.last == false)
        precondition(model.state.seatNames == ["Carol", nil, "Alice", "Dave"])
        precondition(model.togglePlayer(id: ids[1]))
        precondition(model.state.selectedPlayerIDs == [ids[2], ids[1], ids[0], ids[3]])
        precondition(model.state.canStart)

        // 追加は名簿へ保存するが、自動では座席を選択しない。
        let selectedBeforeAdd = model.state.selectedPlayerIDs
        precondition(!model.addParticipant(name: " "))
        precondition(!model.addParticipant(name: " Alice "))
        precondition(model.addParticipant(name: " 長い名前の新規参加者 "))
        let added = model.state.registry.players.last!
        precondition(added.name == "長い名前の新規参加者")
        precondition(model.state.selectedPlayerIDs == selectedBeforeAdd)
        precondition(PlayerRegistry.load(from: defaults).player(id: added.id)?.name == added.name)
        precondition(model.togglePlayer(id: ids[1]))
        precondition(model.togglePlayer(id: added.id))
        precondition(model.state.seatNames[1] == added.name)
        precondition(PlayerNameDisplay.compact(added.name) == "長い名…")

        guard let session = model.startSession() else { fatalError("valid session") }
        precondition(session.state.players.map { $0.id } == [ids[2], added.id, ids[0], ids[3]])
        precondition(session.state.youPlayerId == ids[2])
        precondition(session.state.players.allSatisfy { $0.isAlive })
        precondition(session.state.currentDay == 1)
        precondition(model.state.hasStarted && !model.state.canStart)
        precondition(readiness.last == false)
        precondition(model.startSession() == nil) // 二重遷移防止
        precondition(!model.togglePlayer(id: ids[0]))
        precondition(!model.addParticipant(name: "開始後"))

        // 定員16人・登録人数が少ない場合も開始できない。
        let larger = PlayerSetupViewModel(defaults: defaults)
        precondition(larger.chooseSeatCount(16))
        precondition(larger.state.seatNames.count == 16)
        for player in larger.state.registry.players where player.id != ids[2] {
            precondition(larger.togglePlayer(id: player.id))
        }
        precondition(larger.state.selectedPlayerIDs.count == 6)
        precondition(!larger.state.canStart && larger.startSession() == nil)
    }

    /// 全卓人数の座席の重なり、本人固定位置、盤面内の収まりを確認する。
    private static func testSeatFrames() {
        // 元の座標計算を異なる原点・サイズでも利用できることを確認。
        let boards = [CGRect(x: 0, y: 0, width: 280, height: 210),
                      CGRect(x: 17, y: 29, width: 123.5, height: 92.625),
                      CGRect(x: 20, y: 60, width: 600, height: 400)]
        let tolerance: CGFloat = 0.0001

        for board in boards {
            precondition(TableDrawUtil.seatFrames(positionCount: 3, outerRect: board).isEmpty)
            precondition(TableDrawUtil.seatFrames(positionCount: 17, outerRect: board).isEmpty)
            for count in 4...16 {
                let frames = TableDrawUtil.seatFrames(positionCount: count, outerRect: board)
                precondition(frames.count == count)
                precondition(abs(frames[0].midX - board.midX) < tolerance)
                precondition(abs(frames[0].maxY - board.maxY) < tolerance)

                for (i, frame) in frames.enumerated() {
                    precondition(frame.width > 0 && frame.height > 0)
                    precondition(frame.minX >= board.minX - tolerance && frame.maxX <= board.maxX + tolerance)
                    precondition(frame.minY >= board.minY - tolerance && frame.maxY <= board.maxY + tolerance)
                    for other in frames.dropFirst(i + 1) {
                        let overlap = frame.intersection(other)
                        precondition(overlap.isNull || overlap.width <= tolerance || overlap.height <= tolerance)
                    }
                }
            }

            // 4人の並びは下（本人）→左→上→右。
            let four = TableDrawUtil.seatFrames(positionCount: 4, outerRect: board)
            precondition(abs(four[1].minX - board.minX) < tolerance)
            precondition(abs(four[2].minY - board.minY) < tolerance)
            precondition(abs(four[3].maxX - board.maxX) < tolerance)
        }
        precondition(TableDrawUtil.seatFrames(positionCount: 4, outerRect: .zero).isEmpty)
    }
}
