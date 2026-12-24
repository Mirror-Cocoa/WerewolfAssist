// Run from the repository root on a Mac with Xcode/Swift installed:
// swiftc HyperWerewolfSupporter/Models/GameModels.swift Tests/GameSessionSmokeTests.swift -o /tmp/werewolf-session-tests
// /tmp/werewolf-session-tests
import Foundation

@main
struct GameSessionSmokeTests {
    static func main() {
        testCountdown()
        testCompactNames()
        let suite = "WerewolfSessionTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("test defaults") }
        defer { defaults.removePersistentDomain(forName: suite) }

        var registry = PlayerRegistry()
        for name in ["A", "B", "C", "D", "E", "F"] {
            precondition(registry.add(name: name))
        }
        let ids = registry.players.map { $0.id }
        registry.markYourself(id: ids[2])
        precondition(!registry.add(name: " "))
        precondition(!registry.add(name: " A "))
        precondition(!registry.rename(id: ids[1], name: "A"))
        precondition(registry.save(to: defaults))

        // 選択順が登録順と異なる、かつ名簿の一部だけが参加する場合。
        let seats = [ids[2], ids[4], ids[0], ids[3]]
        precondition(GameSession(registry: registry, seatIDs: seats, seatCount: 5) == nil)
        precondition(GameSession(registry: registry, seatIDs: [ids[0], ids[2], ids[4], ids[3]], seatCount: 4) == nil)
        precondition(GameSession(registry: registry, seatIDs: [ids[2], ids[4], ids[4], ids[3]], seatCount: 4) == nil)
        precondition(GameSession(registry: registry, seatIDs: [ids[2], ids[4], UUID(), ids[3]], seatCount: 4) == nil)
        guard let session = GameSession(registry: registry, seatIDs: seats, seatCount: 4) else { fatalError("valid session") }
        precondition(session.state.players.map { $0.id } == seats)
        precondition(session.state.players.allSatisfy { $0.isAlive })

        let first = seats[0]
        let second = seats[1]
        let target = seats[2]
        let other = seats[3]
        precondition(!session.recordCO(playerID: ids[1], role: .fortune)) // 非参加者
        precondition(session.recordCO(playerID: first, role: .fortune))
        precondition(!session.recordCO(playerID: first, role: .fortune))
        precondition(session.recordCO(playerID: second, role: .fortune))
        precondition(session.recordCO(playerID: first, role: .spirit))
        precondition(!session.recordCO(playerID: first, role: .hunter)) // 1人2COまで
        precondition(session.recordCO(playerID: target, role: .fortune))
        precondition(!session.recordCO(playerID: other, role: .fortune)) // 結果表3行の上限
        precondition(!session.recordSpirit(from: first, result: .white)) // 1日目
        precondition(!session.recordFortune(from: first, to: first, result: .white))
        precondition(!session.recordFortune(from: other, to: target, result: .white)) // 未CO
        precondition(session.recordFortune(from: first, to: target, result: .white))
        precondition(session.recordFortune(from: second, to: target, result: .black))
        precondition(session.state.fortuneResults.count == 2)

        // 1件の訂正で他の占い師の結果が消えない (#23)。
        precondition(session.recordFortune(from: first, to: other, result: .melt))
        precondition(session.state.fortuneResults.count == 2)
        precondition(session.state.fortuneResults.contains { $0.from == second && $0.to == target && $0.result == .black })
        precondition(session.state.fortuneResults.contains { $0.from == first && $0.to == other && $0.result == .melt })

        // 不正な翌日への進行は、吊り・噛み・日付の部分更新をしない。
        precondition(!session.advanceDay(hanged: target, killed: [target]))
        precondition(!session.advanceDay(hanged: target, killed: [other, other]))
        precondition(session.state.currentDay == 1)
        precondition(session.state.players.allSatisfy { $0.isAlive })
        precondition(session.advanceDay(hanged: target, killed: [])) // GJ
        precondition(session.state.currentDay == 2)
        precondition(session.player(id: target)?.death?.cause == .hang)
        precondition(session.player(id: target)?.death?.day == 1)
        precondition(session.player(id: other)?.isAlive == true)
        precondition(session.recordSpirit(from: first, result: .white))
        precondition(session.recordSpirit(from: first, result: .black))
        precondition(session.state.spiritResults.count == 1)
        precondition(session.state.spiritResults.first?.to == target)
        precondition(session.state.spiritResults.first?.result == .black)
        precondition(session.recordFortune(from: first, to: other, result: .white))
        precondition(session.state.fortuneResults.count == 3) // 他の日は保持
        precondition(session.selectDay(1))
        precondition(!session.advanceDay(hanged: other, killed: []))
        precondition(!session.recordSpirit(from: first, result: .white))
        precondition(session.selectDay(2))
        precondition(!session.advanceDay(hanged: target, killed: []))
        precondition(session.advanceDay(hanged: other, killed: [second]))
        precondition(session.player(id: second)?.death?.cause == .killed)
        precondition(session.player(id: second)?.death?.day == 3)

        // 対戦終了後に名簿から次の対戦を作っても名簿が消えず、状態はリセット。
        let saved = PlayerRegistry.load(from: defaults)
        precondition(saved.players.map { $0.id } == ids)
        precondition(saved.players.allSatisfy { $0.isAlive })
        precondition(saved.youPlayerId == first)
        guard let next = GameSession(registry: saved, seatIDs: seats, seatCount: 4) else { fatalError("restart") }
        precondition(next.state.roleCOs.isEmpty && next.state.fortuneResults.isEmpty && next.state.spiritResults.isEmpty)
        precondition(next.state.currentDay == 1 && next.state.players.allSatisfy { $0.isAlive })

        // 自分を削除した場合は本人登録を解除。
        var editable = saved
        editable.remove(id: first)
        precondition(editable.youPlayerId == nil)

        // 旧 gameState を読み込んでも、名簿には死亡・CO・結果を残さない。
        defaults.removePersistentDomain(forName: suite)
        var old = session.state
        old.youPlayerId = UUID() // 孤立した ID
        let oldData = try! JSONEncoder().encode(old)
        defaults.set(oldData, forKey: "gameState")
        let migrated = PlayerRegistry.load(from: defaults)
        precondition(migrated.players.map { $0.id } == seats)
        precondition(migrated.players.allSatisfy { $0.isAlive })
        precondition(migrated.youPlayerId == nil)
        precondition(defaults.data(forKey: "gameState") == oldData) // 旧データを消さない

        // UUID 以前の名簿も読み込み、端末に保存して ID を固定。
        defaults.removePersistentDomain(forName: suite)
        defaults.set([["name": "旧A", "yourself": "あなた"], ["name": "旧B"]], forKey: "person")
        let legacy = PlayerRegistry.load(from: defaults)
        precondition(legacy.players.count == 2)
        precondition(legacy.youPlayerId == legacy.players.first?.id)
        precondition(PlayerRegistry.load(from: defaults).players.map { $0.id } == legacy.players.map { $0.id })
        precondition(defaults.array(forKey: "person") != nil)

        print("GameSession smoke tests passed")
    }

    private static func testCountdown() {
        let start = Date(timeIntervalSince1970: 1_000)
        func time(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var timer = DiscussionCountdown(seconds: 240)
        precondition(timer.remainingSeconds(at: start) == 240)
        precondition(!timer.isRunning)
        timer.start(at: start)
        precondition(timer.isRunning)
        // Timer の通知が一切なくても30秒経過を反映。
        precondition(timer.remainingSeconds(at: time(30)) == 210)
        timer.start(at: time(50)) // 重複開始で終了予定時刻を延長しない
        precondition(timer.remainingSeconds(at: time(50)) == 190)
        timer.pause(at: time(100.25))
        precondition(!timer.isRunning)
        precondition(timer.remainingSeconds(at: time(180)) == 140)
        timer.start(at: time(200))
        precondition(timer.remainingSeconds(at: time(339)) == 1)
        timer.pause(at: time(339))
        precondition(timer.remainingSeconds(at: time(500)) == 1)
        timer.start(at: time(500))
        timer.expireIfNeeded(at: time(500.5))
        precondition(timer.isRunning && timer.remainingSeconds(at: time(500.5)) == 1)
        timer.expireIfNeeded(at: time(501))
        precondition(!timer.isRunning && timer.remainingSeconds(at: time(501)) == 0)
        timer.start(at: time(502)) // 0秒では開始しない
        precondition(!timer.isRunning)

        timer.setRemainingSeconds(60, at: time(503))
        precondition(!timer.isRunning)
        timer.start(at: time(504))
        timer.setRemainingSeconds(90, at: time(514))
        precondition(timer.isRunning && timer.remainingSeconds(at: time(544)) == 60)
        timer.setRemainingSeconds(0, at: time(550))
        precondition(!timer.isRunning && timer.remainingSeconds(at: time(551)) == 0)

        timer.setRemainingSeconds(999, at: time(552))
        precondition(timer.remainingSeconds(at: time(553)) == 600)
        timer.start(at: time(554))
        timer.stop()
        precondition(!timer.isRunning && timer.remainingSeconds(at: time(555)) == 0)

        // バックグラウンドで期限切れになった場合も復帰時に0秒で停止する。
        timer.setRemainingSeconds(30, at: time(556))
        timer.start(at: time(556))
        timer.expireIfNeeded(at: time(600))
        precondition(!timer.isRunning && timer.remainingSeconds(at: time(600)) == 0)
    }

    private static func testCompactNames() {
        precondition(PlayerNameDisplay.compact("田中") == "田中")
        precondition(PlayerNameDisplay.compact("あいうえ") == "あいうえ")
        precondition(PlayerNameDisplay.compact("あいうえお") == "あいう…")
        precondition(PlayerNameDisplay.compact("👨‍👩‍👧‍👦あいうえ") == "👨‍👩‍👧‍👦あい…")
    }
}
