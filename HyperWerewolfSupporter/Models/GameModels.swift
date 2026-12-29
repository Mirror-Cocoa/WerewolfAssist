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

enum Role: Codable, Hashable {
    case fortune, hunter, sharer, madman, werewolf, spirit, none
}

// CO の宣言・撤回を入力順に記録する。日付は将来の履歴再現にも利用する。
struct COStatusChange: Codable, Equatable {
    let day: Int
    let isActive: Bool
}

struct RoleCO: Codable {
    let playerId: UUID
    let role: Role
    // 旧 GameState の CO に履歴キーがなくてもデコードできるよう Optional とする。
    var history: [COStatusChange]? = nil

    /// 最後に入力された宣言・撤回から現在のCO状態を決定する。旧データは宣言済みとして扱う。
    var isActive: Bool { history?.last?.isActive ?? true }

    /// 現在撤回中の場合に、そのゲーム内日付を返す。
    var withdrawnDay: Int? { isActive ? nil : history?.last?.day }

    /// 再COしても過去の撤回を記録として保持する。
    var hasWithdrawn: Bool { history?.contains { !$0.isActive } ?? false }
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

/// 一括追加前の確認内容。入力行の番号を残し、どこを直せば保存できるか案内する。
struct ParticipantBatchPreview {
    let names: [String]
    let errors: [String]

    /// 一件以上の新規名がすべて検証済みの場合だけ確定を許可する。
    var canSave: Bool { !names.isEmpty && errors.isEmpty }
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

    /// 単独入力も一括入力と同じ検証を利用し、名前の許容条件が分岐しないようにする。
    @discardableResult
    mutating func add(name: String) -> Bool {
        addNames([name])
    }

    /// 改行で貼り付けた入力を行単位に分ける。空行は無視し、元の行番号で衝突を通知する。
    func previewPastedNames(_ text: String) -> ParticipantBatchPreview {
        let rows = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
            .enumerated()
            .compactMap { index, raw -> (Int, String)? in
                let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return name.isEmpty ? nil : (index + 1, name)
            }
        return previewRows(rows)
    }

    /// 仮名はプレビュー時に UUID を生成しない。既存名と衝突しない最小の番号から最大16件まで用意する。
    func previewPlaceholderNames(count: Int) -> ParticipantBatchPreview {
        guard (1...16).contains(count) else {
            return ParticipantBatchPreview(names: [], errors: ["仮名は1〜16人まで生成できます。"])
        }
        let existingNames = Set(players.map(\.name))
        var names: [String] = []
        var number = 1
        while names.count < count {
            let name = "仮\(number)"
            if !existingNames.contains(name) { names.append(name) }
            number += 1
        }
        return ParticipantBatchPreview(names: names, errors: [])
    }

    /// 一括確定では全件を先に検証し、一件でも不正な名前があれば名簿を変更しない。
    /// UUID は保存時に新規発行するため、プレビュー開始・キャンセルでは変化しない。
    @discardableResult
    mutating func addNames(_ names: [String]) -> Bool {
        let rows = names.enumerated().map { ($0.offset + 1, $0.element.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let preview = previewRows(rows)
        guard preview.canSave else { return false }
        players.append(contentsOf: preview.names.map { Player(id: UUID(), name: $0, death: nil) })
        return true
    }

    /// 空欄、既存名との衝突、同一入力内の重複をすべて行番号つきで列挙する。
    private func previewRows(_ rows: [(Int, String)]) -> ParticipantBatchPreview {
        let names = rows.map { $0.1 }
        guard !rows.isEmpty else {
            return ParticipantBatchPreview(names: [], errors: ["名前を1件以上入力してください。"])
        }
        let existingNames = Set(players.map(\.name))
        var frequencies: [String: Int] = [:]
        for name in names { frequencies[name, default: 0] += 1 }
        var errors: [String] = []
        for (line, name) in rows {
            if name.isEmpty {
                errors.append("\(line)行目：名前が空欄です。")
            } else if existingNames.contains(name) {
                errors.append("\(line)行目：\(name) は登録済みです。")
            } else if frequencies[name, default: 0] > 1 {
                errors.append("\(line)行目：\(name) が入力内で重複しています。")
            }
        }
        return ParticipantBatchPreview(names: names, errors: errors)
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
    private(set) var state: GameState
    private(set) var latestDay = 1
    // 対戦の正本として配役とルールを保持し、参加者の個別役職を確定しない。
    let regulation: VillageRegulation

    /// 確定済みレギュレーションと座席数を照合し、一致する場合だけ対戦を生成する。
    /// 既存呼び出しでは人数に応じたおすすめ配役を使用する。
    init?(registry: PlayerRegistry, seatIDs: [UUID], seatCount: Int,
          regulation: VillageRegulation? = nil) {
        guard VillageRegulation.supportedCounts.contains(seatCount), seatIDs.count == seatCount,
              Set(seatIDs).count == seatCount,
              let you = registry.youPlayerId, seatIDs.first == you else { return nil }
        let selected = seatIDs.compactMap { registry.player(id: $0) }
        guard selected.count == seatCount,
              let configuration = regulation ?? RegulationDraft(totalCount: seatCount).configuration,
              configuration.totalCount == seatCount else { return nil }
        self.regulation = configuration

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

    /// 結果入力が可能な現在有効なCO者だけを返す。撤回済みの履歴は除外する。
    func claimants(for role: Role) -> [UUID] {
        state.roleCOs.filter { $0.role == role && $0.isActive }.map { $0.playerId }
    }

    /// 指定参加者のCO履歴を返す。撤回済みを含めることで管理画面から再CO・誤登録削除できる。
    func claims(for playerID: UUID) -> [RoleCO] {
        state.roleCOs.filter { $0.playerId == playerID }
    }

    /// 新規COまたは撤回済み役職の再COを登録する。既存の有効COの重複と3役職目は拒否する。
    /// 結果表は可変行になったため、役職ごとの固定3人制限は設けない。
    @discardableResult
    func recordCO(playerID: UUID, role: Role) -> Bool {
        guard role != .none, player(id: playerID) != nil else { return false }
        let active = claims(for: playerID).filter { $0.isActive }
        guard active.count < 2, !active.contains(where: { $0.role == role }) else { return false }
        let change = COStatusChange(day: state.currentDay, isActive: true)
        if let index = state.roleCOs.firstIndex(where: { $0.playerId == playerID && $0.role == role }) {
            state.roleCOs[index].history = (state.roleCOs[index].history ?? []) + [change]
        } else {
            state.roleCOs.append(RoleCO(playerId: playerID, role: role, history: [change]))
        }
        return true
    }

    /// 実際のCO撤回を記録する。結果・他役職・死亡情報は変更しない。
    @discardableResult
    func withdrawCO(playerID: UUID, role: Role) -> Bool {
        guard let index = state.roleCOs.firstIndex(where: {
            $0.playerId == playerID && $0.role == role && $0.isActive
        }) else { return false }
        let change = COStatusChange(day: state.currentDay, isActive: false)
        state.roleCOs[index].history = (state.roleCOs[index].history ?? []) + [change]
        return true
    }

    /// 誤登録のCOだけを削除し、その役職・判定者に属する全日分の結果を削除する。
    /// 撤回とは異なる破壊的操作なので、呼び出し側で必ず確認する。
    @discardableResult
    func deleteCO(playerID: UUID, role: Role) -> Bool {
        guard let index = state.roleCOs.firstIndex(where: {
            $0.playerId == playerID && $0.role == role
        }) else { return false }
        state.roleCOs.remove(at: index)
        switch role {
        case .fortune: state.fortuneResults.removeAll { $0.from == playerID }
        case .spirit: state.spiritResults.removeAll { $0.from == playerID }
        default: break
        }
        return true
    }

    /// 有効な占いCO者のみ結果を登録・訂正できる。撤回中は既存結果を保持したまま拒否する。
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

    /// 有効な霊能CO者のみ、前日の吊り対象への判定を登録・訂正する。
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

    /// 吊りと翌朝の死亡者をまとめて確定する。固定日数上限ではなく、生存者と現在日で進行可否を判断する。
    @discardableResult
    func advanceDay(hanged: UUID, killed: [UUID]) -> Bool {
        guard state.currentDay == latestDay,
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
    /// 狭い画面の通常の名前表示を、文字単位で最大4文字に収める。
    static func compact(_ name: String) -> String {
        let maximumCharacters = 4
        guard name.count > maximumCharacters else { return name }
        return String(name.prefix(maximumCharacters - 1)) + "…"
    }

    /// 議論画面で共通利用するUUID単位の識別名。座席番号は名前で区別できない場合だけ使用する。
    struct DiscussionName {
        let prefix: String
        let displayName: String
        let seatNumber: String?
    }

    /// 全座席の名前から最短の一意な先頭部分を求める。
    /// 4文字以内で区別できない場合（完全同名・長い共通部分など）は固定の座席順による番号を使う。
    /// 死亡・CO・日付は参照しないため、対戦中に判定者の表記が変化しない。
    static func discussionNames(_ players: [Player]) -> [UUID: DiscussionName] {
        let reservedNumbers = Set(players.indices.map { "#\($0 + 1)" })
        var prefixes: [UUID: String] = [:]
        var fallbackIDs = Set<UUID>()

        for (index, player) in players.enumerated() {
            var candidate = ""
            for character in player.name.prefix(4) {
                candidate.append(character)
                if !reservedNumbers.contains(candidate),
                   !players.contains(where: { $0.id != player.id && $0.name.hasPrefix(candidate) }) {
                    prefixes[player.id] = candidate
                    break
                }
            }
            if prefixes[player.id] == nil {
                prefixes[player.id] = "#\(index + 1)"
                fallbackIDs.insert(player.id)
            }
        }

        // 従来の4文字表示が一意で判定者の省略名を含む場合はそのまま維持する。
        // 「…」を含む実名や座席番号風の実名でも、他人の識別名と衝突させない。
        let compactNames = players.map { compact($0.name) }
        var result: [UUID: DiscussionName] = [:]
        for (index, player) in players.enumerated() {
            guard let prefix = prefixes[player.id] else { continue }
            if fallbackIDs.contains(player.id) {
                result[player.id] = DiscussionName(prefix: prefix, displayName: prefix, seatNumber: prefix)
                continue
            }
            let ordinary = compactNames[index]
            let canKeep = ordinary.hasPrefix(prefix)
                && !reservedNumbers.contains(ordinary)
                && compactNames.filter { $0 == ordinary }.count == 1
                && !prefixes.contains { $0.key != player.id && $0.value == ordinary }
            result[player.id] = DiscussionName(prefix: prefix,
                                               displayName: canKeep ? ordinary : prefix,
                                               seatNumber: nil)
        }
        return result
    }
}

/// 同じ経過時間を異なる形式で表示するための個人設定。対戦ごとの時間とは独立する。
enum DiscussionTimerMode: String, CaseIterable {
    case elapsed
    case countdown

    static let storageKey = "discussion.timer.mode"
    static let defaultMode: Self = .elapsed

    /// 表示・VoiceOverで共通のモード名を返す。
    var title: String { self == .elapsed ? "経過時間" : "残り時間" }

    /// 現在のモードを失わず、切り替える先を求める。
    var other: Self { self == .elapsed ? .countdown : .elapsed }
}

/// 描画タイマーの通知回数に依存せず、共通の経過時間とカウントダウンの目標時刻を管理する。
/// Dateを引数に取り、バックグラウンド復帰やモード変更を再現可能にする。
struct DiscussionTimerState {
    static let maximumRemainingSeconds = 600
    static let defaultCountdownSeconds = 240

    private(set) var mode: DiscussionTimerMode
    private var elapsedWhenPaused: TimeInterval = 0
    private var runningSince: Date?
    private var countdownLimit: TimeInterval

    /// 初期モードとカウントダウンの残り時間を設定する。経過時間は常に0から開始する。
    init(mode: DiscussionTimerMode = .defaultMode, seconds: Int = DiscussionTimerState.defaultCountdownSeconds) {
        self.mode = mode
        countdownLimit = TimeInterval(min(max(0, seconds), Self.maximumRemainingSeconds))
    }

    /// 画面更新の有無によらず、計測中かどうかを表す。
    var isRunning: Bool { runningSince != nil }

    /// 稼働中は実時刻の差を加算する。カウントダウンは0秒に到達した時点で計測を止める。
    private func elapsedTime(at now: Date) -> TimeInterval {
        guard let runningSince else { return elapsedWhenPaused }
        let elapsed = elapsedWhenPaused + max(0, now.timeIntervalSince(runningSince))
        guard mode == .countdown else { return elapsed }
        return min(elapsed, max(elapsedWhenPaused, countdownLimit))
    }

    /// 経過時間は端数を切り捨て、1秒を実際に経過してから表示を増やす。
    func elapsedSeconds(at now: Date) -> Int {
        Int(elapsedTime(at: now))
    }

    /// カウントダウンは端数を切り上げ、残り1秒を早く0にしない。
    func remainingSeconds(at now: Date) -> Int {
        Int(ceil(max(0, countdownLimit - elapsedTime(at: now))))
    }

    /// 現在の表示モードに対応する整数秒を返す。
    func displayedSeconds(at now: Date) -> Int {
        mode == .elapsed ? elapsedSeconds(at: now) : remainingSeconds(at: now)
    }

    /// 停止中の経過時間から再開する。従来通り、残り時間が0のカウントダウンは開始しない。
    mutating func start(at now: Date) {
        guard !isRunning, mode == .elapsed || remainingSeconds(at: now) > 0 else { return }
        runningSince = now
    }

    /// 小数秒を含めて経過時間を保存し、停止している間は加算しない。
    mutating func pause(at now: Date) {
        elapsedWhenPaused = elapsedTime(at: now)
        runningSince = nil
    }

    /// 停止ボタンは計測をリセットする。カウントダウンでは従来の0秒停止を維持する。
    mutating func stop() {
        elapsedWhenPaused = 0
        runningSince = nil
        if mode == .countdown { countdownLimit = 0 }
    }

    /// カウントダウンの期限超過時、経過時間を期限に固定したうえで計測を停止する。
    mutating func expireIfNeeded(at now: Date) {
        if mode == .countdown && isRunning && remainingSeconds(at: now) == 0 {
            pause(at: now)
        }
    }

    /// モード変更時に同じ経過時間を保持する。既に期限切れならカウントダウンのみ停止する。
    mutating func setMode(_ newMode: DiscussionTimerMode, at now: Date) {
        expireIfNeeded(at: now)
        guard newMode != mode else { return }
        let wasRunning = isRunning
        pause(at: now)
        mode = newMode
        if wasRunning { start(at: now) }
    }

    /// ステッパーで残り時間だけを変更する。計測済みの経過時間は上書きせず、期限を再計算する。
    /// 600秒上限はこの操作の残り時間にのみ適用し、経過時間には適用しない。
    mutating func setRemainingSeconds(_ seconds: Int, at now: Date) {
        guard mode == .countdown else { return }
        expireIfNeeded(at: now)
        let wasRunning = isRunning
        pause(at: now)
        countdownLimit = elapsedWhenPaused + TimeInterval(min(max(0, seconds), Self.maximumRemainingSeconds))
        if wasRunning { start(at: now) }
    }
}
