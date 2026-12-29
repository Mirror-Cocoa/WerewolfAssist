// Run from the repository root on a Mac with Xcode/Swift installed:
// swiftc HyperWerewolfSupporter/Models/GameModels.swift HyperWerewolfSupporter/Models/VillageRegulation.swift HyperWerewolfSupporter/Discussion/DiscussionPresentation.swift HyperWerewolfSupporter/Discussion/DiscussionInteraction.swift HyperWerewolfSupporter/Discussion/DiscussionTimerController.swift Tests/GameSessionSmokeTests.swift -o /tmp/werewolf-session-tests
// /tmp/werewolf-session-tests
import Foundation

@main
struct GameSessionSmokeTests {
    static func main() {
        testCountdown()
        testCompactNames()
        testDiscussionComponents()
        testDiscussionTimerController()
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
        precondition(!session.recordSpirit(from: first, result: .white)) // 1日目
        precondition(!session.recordFortune(from: first, to: first, result: .white))
        precondition(!session.recordFortune(from: other, to: target, result: .white)) // 未CO
        precondition(session.recordCO(playerID: other, role: .fortune)) // 可変行で4人目も登録可能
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

    /// 共通タイマーのカウントダウン動作をCLIでも確認する。
    private static func testCountdown() {
        let start = Date(timeIntervalSince1970: 1_000)
        /// 実時間を進めずに指定の秒数を再現する。
        func time(_ offset: TimeInterval) -> Date { start.addingTimeInterval(offset) }
        var timer = DiscussionTimerState(mode: .countdown, seconds: 240)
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

    private static func testDiscussionComponents() {
        var registry = PlayerRegistry()
        for name in ["AliceLong", "Bob", "Carol", "David", "Eve", "Frank"] {
            precondition(registry.add(name: name))
        }
        let ids = registry.players.map { $0.id }
        let a = ids[0], b = ids[1], c = ids[2], d = ids[3], e = ids[4], f = ids[5]
        registry.markYourself(id: a)
        guard let session = GameSession(registry: registry, seatIDs: ids, seatCount: ids.count) else {
            fatalError("discussion test session")
        }

        var input = DiscussionRoleInput()
        precondition(input.tap(playerID: a, in: session) == .ignored)
        input.selectRole(.fortune)
        precondition(input.resultActions == [.white, .black, .melt])
        precondition(!input.resultsEnabled(in: session))
        precondition(input.tap(playerID: a, in: session) == .updated)
        precondition(input.tap(playerID: b, in: session) == .updated)
        precondition(input.tap(playerID: e, in: session) == .updated)
        precondition(input.tap(playerID: f, in: session) == .updated)
        precondition(input.resultsEnabled(in: session))
        input.selectAction(.white)
        precondition(input.canStartFortune(from: a, in: session))
        precondition(!input.canStartFortune(from: c, in: session))
        precondition(!input.recordFortune(from: a, to: a, in: session))
        precondition(!input.recordFortune(from: c, to: a, in: session))
        precondition(input.recordFortune(from: a, to: c, in: session))
        input.selectAction(.black)
        precondition(input.recordFortune(from: b, to: c, in: session))

        input.selectRole(.spirit)
        precondition(input.tap(playerID: d, in: session) == .updated)
        input.selectAction(.white)
        precondition(input.tap(playerID: d, in: session) == .ignored) // 1日目
        input.selectAction(.melt) // 霊能で溶けは選択できない
        precondition(input.action == .white)

        var days = DiscussionDayInput()
        func row(_ choice: DiscussionDayInput.Choice) -> Int {
            guard let index = days.choices.firstIndex(of: choice) else { fatalError("missing choice") }
            return index
        }
        precondition(days.request(day: 2, in: session) == .showPicker)
        precondition(!days.selectingKilled)
        precondition(days.finish(selection: nil, in: session) == .cancelled)
        precondition(session.state.currentDay == 1)

        precondition(days.request(day: 2, in: session) == .showPicker)
        let hang = row(.player(c))
        precondition(days.finish(selection: [hang], in: session) == .showKilledPicker)
        precondition(days.selectingKilled)
        precondition(!days.choices.contains(.player(c)))
        precondition(session.player(id: c)?.isAlive == true)
        let duplicate = row(.player(f))
        precondition(days.finish(selection: [duplicate, duplicate], in: session) == .cancelled)
        precondition(session.state.currentDay == 1 && session.state.players.allSatisfy { $0.isAlive })

        precondition(days.request(day: 2, in: session) == .showPicker)
        let hangAgain = row(.player(c))
        precondition(days.finish(selection: [hangAgain], in: session) == .showKilledPicker)
        let gj = row(.noDeath)
        let victim = row(.player(f))
        precondition(days.finish(selection: [gj, victim], in: session) == .cancelled)
        precondition(session.state.currentDay == 1)

        precondition(days.request(day: 2, in: session) == .showPicker)
        let hangFinal = row(.player(c))
        precondition(days.finish(selection: [hangFinal], in: session) == .showKilledPicker)
        let killed = row(.player(f))
        let noSecond = row(.noDeath)
        precondition(days.finish(selection: [killed, noSecond], in: session) == .advanced)
        precondition(session.state.currentDay == 2)
        precondition(session.player(id: c)?.death?.cause == .hang)
        precondition(session.player(id: f)?.death?.cause == .killed)
        precondition(days.choices.isEmpty)
        precondition(input.tap(playerID: d, in: session) == .updated)

        // 死亡者にも後からCOできるという既存仕様を保持する。
        input.selectRole(.hunter)
        precondition(input.tap(playerID: f, in: session) == .updated)
        let presentation = DiscussionPresentation(session: session)
        precondition(presentation.seats.map { $0.id } == ids)
        precondition(presentation.seats.first?.name == "Ali…")
        guard let carol = presentation.seats.first(where: { $0.id == c }) else { fatalError("seat") }
        precondition(carol.deathCause == .hang)
        precondition(carol.resultSummary.contains("A○") && carol.resultSummary.contains("B●")
                     && carol.resultSummary.contains("D○"))
        let rows = presentation.resultRows
        precondition(rows.first { $0.id == .claimant(.fortune, a) }?.title == "Ali…")
        precondition(rows.first { $0.id == .claimant(.fortune, a) }?.values[1] == "Car…")
        precondition(rows.first { $0.id == .claimant(.fortune, a) }?.values[2] == "白")
        precondition(rows.first { $0.id == .claimant(.fortune, b) }?.values[2] == "黒")
        precondition(rows.first { $0.id == .claimant(.spirit, d) }?.values[4] == "白")
        precondition(rows.first { $0.id == .hang }?.values[1] == "Car…")
        precondition(rows.first { $0.id == .killed }?.values[1] == "Fra…")
        precondition(days.request(day: 1, in: session) == .selected)
        // Time Travel は未実装。表示は最新状態を維持する。
        let past = DiscussionPresentation(session: session)
        precondition(past.seats.first(where: { $0.id == c })?.deathCause == .hang)
        precondition(past.resultRows == rows)

        // 吊り確定後のキャンセル、GJ、2人噛みも入力コンポーネント経由で確認。
        guard let replay = GameSession(registry: registry, seatIDs: ids, seatCount: ids.count) else {
            fatalError("replay")
        }
        precondition(days.request(day: 2, in: replay) == .showPicker)
        let firstHang = row(.player(c))
        precondition(days.finish(selection: [firstHang], in: replay) == .showKilledPicker)
        precondition(days.finish(selection: nil, in: replay) == .cancelled)
        precondition(replay.state.players.allSatisfy { $0.isAlive })

        precondition(days.request(day: 2, in: replay) == .showPicker)
        let secondHang = row(.player(c))
        precondition(days.finish(selection: [secondHang], in: replay) == .showKilledPicker)
        let noDeath = row(.noDeath)
        precondition(days.finish(selection: [noDeath], in: replay) == .advanced)
        precondition(replay.state.currentDay == 2 && replay.player(id: f)?.isAlive == true)

        precondition(days.request(day: 3, in: replay) == .showPicker)
        let thirdHang = row(.player(d))
        precondition(days.finish(selection: [thirdHang], in: replay) == .showKilledPicker)
        let victim1 = row(.player(e)), victim2 = row(.player(f))
        precondition(days.finish(selection: [victim1, victim2], in: replay) == .advanced)
        precondition(replay.player(id: e)?.death?.cause == .killed)
        precondition(replay.player(id: f)?.death?.cause == .killed)
        precondition(replay.state.currentDay == 3)
    }

    /// 背景復帰で残り時間を再計算する旧カウントダウンの回帰を確認する。
    private static func testDiscussionTimerController() {
        var now = Date(timeIntervalSince1970: 1000)
        let timer = DiscussionTimerController(mode: .countdown, now: { now })
        var seconds = -1
        var running = false
        timer.onUpdate = { _, remaining, active in
            seconds = remaining
            running = active
        }
        timer.refresh()
        precondition(seconds == 240 && !running)
        timer.toggle()
        precondition(seconds == 240 && running)
        timer.suspendDisplayUpdates()
        now = now.addingTimeInterval(30)
        timer.resumeDisplayUpdates()
        precondition(seconds == 210 && running)
        timer.suspendDisplayUpdates()
        now = now.addingTimeInterval(220)
        timer.resumeDisplayUpdates()
        precondition(seconds == 0 && !running)
        timer.setRemainingSeconds(60)
        precondition(seconds == 60 && !running)
        timer.toggle()
        now = now.addingTimeInterval(5)
        timer.toggle()
        precondition(seconds == 55 && !running)
        timer.stop()
        precondition(seconds == 0 && !running)
        timer.suspendDisplayUpdates()
    }

}
