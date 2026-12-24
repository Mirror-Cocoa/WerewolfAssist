//
//  GameModels.swift
//  HyperWerewolfSupporter
//
//  Created by Ichiro Miura on 2026/09/23.
//  Copyright © 2026 mycompany. All rights reserved.
//

import Foundation

/*
 ゲームステータスの構造化
 */
struct GameState: Codable {
    var players: [Player] = []
    var youPlayerId: UUID?
    var fortuneResults: [FortuneResult] = []
    var spiritResults: [SpiritResult] = []
    var roleCOs: [RoleCO] = []
    var currentDay: Int = 1
}

// 死因
enum DeathCause: Codable {
    // 吊り or 噛み or 溶け
    case hang, killed, melted, none
}

struct DeathInfo: Codable {
    let cause: DeathCause, day: Int
}

// 参加者情報
struct Player: Codable {
    let id: UUID
    var name: String
    var death: DeathInfo?
    // 死活フラグ
    var isAlive: Bool { death == nil }
}

enum Role: Codable {
    case fortune, hunter, sharer, madman, werewolf, spirit, none
}

// 誰がCOしたかを持つ
struct RoleCO: Codable {
    let playerId: UUID
    let role: Role
}

enum FortuneResultType: Codable {
    case white, black, melt
}

struct FortuneResult: Codable {
    let from: UUID
    let to: UUID
    let day: Int
    let result: FortuneResultType
}

enum SpiritResultType: Codable {
    case white, black
}

struct SpiritResult: Codable {
    let from: UUID
    let to: UUID
    let day: Int
    let result: SpiritResultType
}

// 永続化する参加者名簿。対戦中の死亡・CO・結果は一切保存しない。
struct PlayerRegistry: Codable {
    static let storageKey = "playerRegistry"

    private(set) var players: [Player] = []
    private(set) var youPlayerId: UUID?

    init(players: [Player] = [], youPlayerId: UUID? = nil) {
        // 以前の gameState に対戦情報が残っていても、名簿には引き継がない。
        var seen = Set<UUID>()
        self.players = players.filter { seen.insert($0.id).inserted }.map {
            Player(id: $0.id, name: $0.name, death: nil)
        }
        self.youPlayerId = self.players.contains { $0.id == youPlayerId } ? youPlayerId : nil
    }

    static func load(from defaults: UserDefaults = .standard) -> PlayerRegistry {
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: storageKey),
           let stored = try? decoder.decode(PlayerRegistry.self, from: data) {
            return PlayerRegistry(players: stored.players, youPlayerId: stored.youPlayerId)
        }

        // 既存の UUID 形式を優先。空の名簿も有効な保存データ。
        if let data = defaults.data(forKey: "gameState"),
           let old = try? decoder.decode(GameState.self, from: data) {
            let registry = PlayerRegistry(players: old.players, youPlayerId: old.youPlayerId)
            registry.save(to: defaults)
            return registry
        }

        // UUID 導入前のバージョンからもアップデートできるようにする。
        if let old = defaults.array(forKey: "person") as? [[String: String]] {
            var players: [Player] = []
            var you: UUID?
            for entry in old {
                guard let name = entry["name"] else { continue }
                let player = Player(id: UUID(), name: name, death: nil)
                players.append(player)
                if you == nil, entry["yourself"] != nil { you = player.id }
            }
            let registry = PlayerRegistry(players: players, youPlayerId: you)
            // UUID を固定するため、初回移行時に保存。旧キーは削除しない。
            registry.save(to: defaults)
            return registry
        }

        return PlayerRegistry()
    }

    @discardableResult
    func save(to defaults: UserDefaults = .standard) -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        defaults.set(data, forKey: PlayerRegistry.storageKey)
        return true
    }

    @discardableResult
    mutating func add(name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !players.contains(where: { $0.name == trimmed }) else { return false }
        players.append(Player(id: UUID(), name: trimmed, death: nil))
        return true
    }

    @discardableResult
    mutating func rename(id: UUID, name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = players.firstIndex(where: { $0.id == id }),
              !players.contains(where: { $0.id != id && $0.name == trimmed }) else { return false }
        players[index].name = trimmed
        return true
    }

    mutating func remove(id: UUID) {
        players.removeAll { $0.id == id }
        if youPlayerId == id { youPlayerId = nil }
    }

    mutating func markYourself(id: UUID) {
        guard players.contains(where: { $0.id == id }) else { return }
        youPlayerId = id
    }

    func player(id: UUID) -> Player? {
        return players.first { $0.id == id }
    }
}

// 1対戦につき1インスタンス。画面間で参照を共有し、名簿とは独立させる。
final class GameSession {
    static let maxDay = 15
    static let maxResultClaimants = 3
    private(set) var state: GameState
    private(set) var latestDay = 1

    init?(registry: PlayerRegistry, seatIDs: [UUID], seatCount: Int) {
        guard (4...16).contains(seatCount), seatIDs.count == seatCount,
              Set(seatIDs).count == seatCount,
              let you = registry.youPlayerId, seatIDs.first == you else { return nil }
        let selected = seatIDs.compactMap { registry.player(id: $0) }
        guard selected.count == seatCount else { return nil }

        // 座席の順番が players の順番。対戦開始時は常に初期状態。
        state = GameState(players: selected.map {
            Player(id: $0.id, name: $0.name, death: nil)
        }, youPlayerId: you)
    }

    func player(id: UUID) -> Player? {
        return state.players.first { $0.id == id }
    }

    func name(of id: UUID) -> String {
        return player(id: id)?.name ?? ""
    }

    func claimants(for role: Role) -> [UUID] {
        return state.roleCOs.filter { $0.role == role }.map { $0.playerId }
    }

    @discardableResult
    func recordCO(playerID: UUID, role: Role) -> Bool {
        guard role != .none, player(id: playerID) != nil else { return false }
        let roles = state.roleCOs.filter { $0.playerId == playerID }
        guard roles.count < 2, !roles.contains(where: { $0.role == role }) else { return false }
        // 既存の結果表は占い・霊能それぞれ3行。
        if role == .fortune || role == .spirit {
            guard claimants(for: role).count < GameSession.maxResultClaimants else { return false }
        }
        state.roleCOs.append(RoleCO(playerId: playerID, role: role))
        return true
    }

    @discardableResult
    func recordFortune(from: UUID, to: UUID, result: FortuneResultType) -> Bool {
        guard from != to, claimants(for: .fortune).contains(from),
              player(id: to) != nil else { return false }
        let day = state.currentDay
        // 1人の占い師につき1日1件。ほかの占い師や他の日の記録は保持。
        state.fortuneResults.removeAll { $0.from == from && $0.day == day }
        state.fortuneResults.append(FortuneResult(from: from, to: to, day: day, result: result))
        return true
    }

    @discardableResult
    func recordSpirit(from: UUID, result: SpiritResultType) -> Bool {
        let day = state.currentDay
        guard day > 1, claimants(for: .spirit).contains(from),
              let target = state.players.first(where: {
                  $0.death?.cause == .hang && $0.death?.day == day - 1
              }) else { return false }

        state.spiritResults.removeAll { $0.from == from && $0.day == day }
        state.spiritResults.append(SpiritResult(from: from, to: target.id, day: day, result: result))
        return true
    }

    @discardableResult
    func selectDay(_ day: Int) -> Bool {
        guard (1...latestDay).contains(day) else { return false }
        state.currentDay = day
        return true
    }

    // 吊りと翌朝の死亡者をまとめて確定。キャンセル時は何も変えない。
    @discardableResult
    func advanceDay(hanged: UUID, killed: [UUID]) -> Bool {
        guard latestDay < GameSession.maxDay, state.currentDay == latestDay,
              player(id: hanged)?.isAlive == true,
              killed.count <= 2, Set(killed).count == killed.count,
              !killed.contains(hanged),
              killed.allSatisfy({ player(id: $0)?.isAlive == true }) else { return false }
        let day = latestDay
        for index in state.players.indices {
            let id = state.players[index].id
            if id == hanged {
                state.players[index].death = DeathInfo(cause: .hang, day: day)
            } else if killed.contains(id) {
                state.players[index].death = DeathInfo(cause: .killed, day: day + 1)
            }
        }
        latestDay += 1
        state.currentDay = latestDay
        return true
    }
}

// 画面の狭い箇所だけに使う省略名。名簿・ピッカー・モデルには元の名前を保持する。
enum PlayerNameDisplay {
    static func compact(_ name: String) -> String {
        let maximumCharacters = 4
        guard name.count > maximumCharacters else { return name }
        return String(name.prefix(maximumCharacters - 1)) + "…"
    }
}

// タイマーの通知回数に依存せず、終了予定時刻で残り時間を求める。
// Date を引数にして、バックグラウンド相当の時間経過もテスト可能にする。
struct DiscussionCountdown {
    static let maximumSeconds = 600
    private var remainingWhenPaused: TimeInterval
    private var deadline: Date?

    init(seconds: Int = 240) {
        remainingWhenPaused = TimeInterval(min(max(0, seconds), Self.maximumSeconds))
    }

    var isRunning: Bool { deadline != nil }

    private func remainingTime(at now: Date) -> TimeInterval {
        guard let deadline = deadline else { return remainingWhenPaused }
        return min(TimeInterval(Self.maximumSeconds), max(0, deadline.timeIntervalSince(now)))
    }

    func remainingSeconds(at now: Date) -> Int {
        return Int(ceil(remainingTime(at: now)))
    }

    mutating func start(at now: Date) {
        guard !isRunning, remainingWhenPaused > 0 else { return }
        deadline = now.addingTimeInterval(remainingWhenPaused)
    }

    mutating func pause(at now: Date) {
        remainingWhenPaused = remainingTime(at: now)
        deadline = nil
    }

    mutating func stop() {
        remainingWhenPaused = 0
        deadline = nil
    }

    mutating func expireIfNeeded(at now: Date) {
        if isRunning && remainingTime(at: now) == 0 {
            stop()
        }
    }

    // ステッパーの変更は、動作中なら新しい残り時間から続行する。
    mutating func setRemainingSeconds(_ seconds: Int, at now: Date) {
        expireIfNeeded(at: now)
        let wasRunning = isRunning
        remainingWhenPaused = TimeInterval(min(max(0, seconds), Self.maximumSeconds))
        deadline = wasRunning && remainingWhenPaused > 0
            ? now.addingTimeInterval(remainingWhenPaused) : nil
    }
}
