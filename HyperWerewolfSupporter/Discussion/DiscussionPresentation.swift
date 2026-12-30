import Foundation

// UIKit/SwiftUI に依存しない議論画面用の表示データ。
// 日付選択による履歴の絞り込み（Time Travel）は #50 で対応する。
struct DiscussionSeatPresentation {
    let id: UUID
    let name: String
    /// 名前だけで識別できないとき、判定記号・結果表と対応する座席番号。
    let seatNumber: String?
    let roles: [Role]
    let withdrawnRoles: [Role]
    let resultSummary: String
    let deathCause: DeathCause?
}

// 行の意味を番号から分離する。CO者の増減で他の役職や死亡行のIDが変わらない。
enum DiscussionResultRowID: Hashable {
    case days
    case roleHeader(Role)
    case claimant(Role, UUID)
    case hang
    case killed
}

struct DiscussionResultRow: Identifiable, Equatable {
    let id: DiscussionResultRowID
    let title: String
    var status: String? = nil
    var isWithdrawn = false
    var values: [Int: String] = [:]
}

struct DiscussionPresentation {
    let seats: [DiscussionSeatPresentation]
    let resultRows: [DiscussionResultRow]
    /// 最新日までを表示し、過去日の閲覧でも既存の列を隠さない。
    let latestDay: Int

    /// ゲーム状態から盤面と結果表を再生成する。UIや固定行番号を正本にしない。
    init(session: GameSession) {
        let names = PlayerNameDisplay.discussionNames(session.state.players)
        seats = Self.makeSeats(session, names: names)
        resultRows = Self.makeResultRows(session, names: names)
        latestDay = session.latestDay
    }

    /// 占い結果を座席の短い記号または結果表の文字に変換する。
    private static func fortuneText(_ result: FortuneResultType, symbol: Bool = false) -> String {
        switch result {
        case .white: return symbol ? "○" : "白"
        case .black: return symbol ? "●" : "黒"
        case .melt: return "溶"
        }
    }

    /// 現役・撤回済みCOと、撤回された判定を含む履歴を座席表示に射影する。
    private static func makeSeats(_ session: GameSession,
                                  names: [UUID: PlayerNameDisplay.DiscussionName]) -> [DiscussionSeatPresentation] {
        let state = session.state
        /// 現在撤回中の判定者からの結果に注記を付ける。
        func marker(from id: UUID, role: Role) -> String {
            session.claims(for: id).first { $0.role == role }?.isActive == false ? "(撤)" : ""
        }
        return state.players.map { player in
            let claims = session.claims(for: player.id)
            let roles = claims.filter { $0.isActive }.map { $0.role }
            let withdrawn = claims.filter { !$0.isActive }.map { $0.role }
            let fortunes = state.fortuneResults.filter { $0.to == player.id }.sorted { $0.day < $1.day }
            let spirits = state.spiritResults.filter { $0.to == player.id }.sorted { $0.day < $1.day }
            let fortuneEntries: [String] = fortunes.map {
                (names[$0.from]?.prefix ?? "?") + fortuneText($0.result, symbol: true)
                    + marker(from: $0.from, role: .fortune)
            }
            let spiritEntries: [String] = spirits.map {
                (names[$0.from]?.prefix ?? "?") + ($0.result == .white ? "○" : "●")
                    + marker(from: $0.from, role: .spirit)
            }
            let display = names[player.id]
            let seatNumber = display?.seatNumber
            // 番号を使用する座席でも本人の名前は残し、番号との対応を盤面で確認できるようにする。
            let seatName = seatNumber == nil
                ? (display?.displayName ?? PlayerNameDisplay.compact(player.name))
                : PlayerNameDisplay.compact(player.name)
            return DiscussionSeatPresentation(id: player.id, name: seatName, seatNumber: seatNumber,
                                               roles: roles, withdrawnRoles: withdrawn,
                                               resultSummary: (fortuneEntries + spiritEntries).joined(separator: "/"),
                                               deathCause: player.death.flatMap { $0.day <= session.latestDay ? $0.cause : nil })
        }
    }

    /// 表示する判定役職ごとにCO者の行を生成し、撤回者を消さずに状態を明示する。
    /// 吊り・噛みは独立した行IDを持つ。人数が増えても別の行に書き込まない。
    private static func makeResultRows(_ session: GameSession,
                                       names: [UUID: PlayerNameDisplay.DiscussionName]) -> [DiscussionResultRow] {
        let state = session.state
        var rows = [DiscussionResultRow(id: .days, title: "")]
        /// 結果表に収まる参加者名を取得する。
        func name(_ id: UUID) -> String { names[id]?.displayName ?? "?" }

        // 将来は設定から表示対象・順序を指定する。現状は従来と同じ占い・霊能を表示。
        let resultRoles: [(Role, String)] = [(.fortune, "占"), (.spirit, "霊")]
        for (role, title) in resultRoles {
            rows.append(DiscussionResultRow(id: .roleHeader(role), title: title))
            for claim in state.roleCOs where claim.role == role {
                let id = claim.playerId
                let status: String?
                if let day = claim.withdrawnDay {
                    status = "撤回・\(day)日目"
                } else {
                    status = claim.hasWithdrawn ? "再CO" : nil
                }
                var row = DiscussionResultRow(id: .claimant(role, id), title: name(id),
                                              status: status, isWithdrawn: !claim.isActive)
                switch role {
                case .fortune:
                    for result in state.fortuneResults where result.from == id {
                        let column = result.day * 2 - 1
                        row.values[column] = name(result.to)
                        row.values[column + 1] = fortuneText(result.result)
                    }
                case .spirit:
                    for result in state.spiritResults where result.from == id {
                        let column = result.day * 2 - 1
                        row.values[column] = name(result.to)
                        row.values[column + 1] = result.result == .white ? "白" : "黒"
                    }
                default: break
                }
                rows.append(row)
            }
        }

        var hang = DiscussionResultRow(id: .hang, title: "吊")
        var killed = DiscussionResultRow(id: .killed, title: "噛")
        // 最新日でも部分保存済みの記録を表示する。空欄と明示的な死亡なしを混同しない。
        for day in 1...session.latestDay {
            let record = session.dayDeaths(for: day)
            let column = day * 2 - 1
            switch record.hang {
            case .unrecorded: break
            case .noDeath: hang.values[column] = "なし"
            case .player(let id): hang.values[column] = name(id)
            }
            if let victims = record.nightVictims {
                // 表示順を座席順に統一し、選択順でセルが入れ替わらないようにする。
                let ordered = state.players.filter { victims.contains($0.id) }
                killed.values[column] = ordered.first.map { name($0.id) } ?? "GJ"
                if let second = ordered.dropFirst().first {
                    killed.values[column + 1] = name(second.id)
                }
            }
        }
        rows.append(hang)
        rows.append(killed)
        return rows
    }
}
