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
    // 混雑時も狩人報告と残数を見える形にする。読み上げには全文を残す。
    var compactResultSummary: String? = nil
    let deathCause: DeathCause?
    /// この座席の現役COに関連する警告。判定された参加者の役職を確定しない。
    var contradictionLabel: String? = nil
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
    /// 同じ判定結果を座席・結果表・CO管理で使い回す。
    let contradictions: [ContradictionWarning]

    /// ゲーム状態から盤面と結果表を再生成する。UIや固定行番号を正本にしない。
    init(session: GameSession) {
        let names = PlayerNameDisplay.discussionNames(session.state.players)
        let warnings = ContradictionEngine.evaluate(state: session.state, regulation: session.regulation)
        contradictions = warnings
        seats = Self.makeSeats(session, names: names, warnings: warnings)
        resultRows = Self.makeResultRows(session, names: names, warnings: warnings)
        latestDay = session.latestDay
    }

    /// 複数の警告があるとき、盤面の短い表示ではより強い警告を優先する。
    private static func warningLabel(_ warnings: [ContradictionWarning]) -> String? {
        (warnings.first(where: { $0.kind.isContradiction }) ?? warnings.first)?.shortLabel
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
                                  names: [UUID: PlayerNameDisplay.DiscussionName],
                                  warnings: [ContradictionWarning]) -> [DiscussionSeatPresentation] {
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
            let guards = (state.guardReports ?? []).filter { $0.claim == .protected(player.id) }
                .sorted { ($0.nightDay, $0.from.uuidString) < ($1.nightDay, $1.from.uuidString) }
            let multipleClaimants = state.roleCOs.filter { $0.role == .hunter }.count > 1
            let guardEntries = guards.map {
                "\($0.nightDay)日狩" + (multipleClaimants ? (names[$0.from]?.prefix ?? "?") : "")
                    + marker(from: $0.from, role: .hunter)
                    + (session.guardWarnings(for: $0).isEmpty ? "" : "⚠")
            }
            let entries = fortuneEntries + spiritEntries + guardEntries
            let compact: String?
            if !guardEntries.isEmpty && entries.count > 3 {
                // 護衛報告は選択日に近いものを優先し、既存判定も最低1件残す。
                let recentGuard = guards.firstIndex { $0.nightDay == state.currentDay } ?? (guards.count - 1)
                let selected = Array((fortuneEntries + spiritEntries).prefix(1)) + [guardEntries[recentGuard]]
                let remaining = entries.count - selected.count
                compact = (selected + ["+\(remaining)"]).joined(separator: "/")
            } else { compact = nil }
            let display = names[player.id]
            let seatNumber = display?.seatNumber
            // 番号を使用する座席でも本人の名前は残し、番号との対応を盤面で確認できるようにする。
            let seatName = seatNumber == nil
                ? (display?.displayName ?? PlayerNameDisplay.compact(player.name))
                : PlayerNameDisplay.compact(player.name)
            return DiscussionSeatPresentation(id: player.id, name: seatName, seatNumber: seatNumber,
                                               roles: roles, withdrawnRoles: withdrawn,
                                               resultSummary: entries.joined(separator: "/"), compactResultSummary: compact,
                                               deathCause: player.death.flatMap { $0.day <= session.latestDay ? $0.cause : nil },
                                               contradictionLabel: warningLabel(warnings.filter { $0.claimantID == player.id }))
        }
    }

    /// 表示する判定役職ごとにCO者の行を生成し、撤回者を消さずに状態を明示する。
    /// 吊り・噛みは独立した行IDを持つ。人数が増えても別の行に書き込まない。
    private static func makeResultRows(_ session: GameSession,
                                       names: [UUID: PlayerNameDisplay.DiscussionName],
                                       warnings: [ContradictionWarning]) -> [DiscussionResultRow] {
        let state = session.state
        var rows = [DiscussionResultRow(id: .days, title: "")]
        /// 結果表に収まる参加者名を取得する。
        func name(_ id: UUID) -> String { names[id]?.displayName ?? "?" }

        // 将来は設定から表示対象・順序を指定する。現状は従来と同じ占い・霊能を表示。
        var resultRoles: [(Role, String)] = [(.fortune, "占"), (.spirit, "霊")]
        // COがないときは既存の表を圧迫しない。撤回済みでも行は残す。
        if state.roleCOs.contains(where: { $0.role == .hunter }) { resultRoles.append((.hunter, "狩")) }
        for (role, title) in resultRoles {
            rows.append(DiscussionResultRow(id: .roleHeader(role), title: title))
            for claim in state.roleCOs where claim.role == role {
                let id = claim.playerId
                var status: String?
                if let day = claim.withdrawnDay {
                    status = "撤回・\(day)日目"
                } else {
                    status = claim.hasWithdrawn ? "再CO" : nil
                }
                if let label = warningLabel(warnings.filter { $0.claimantID == id && $0.role == role }) {
                    status = [label, status].compactMap { $0 }.joined(separator: "・")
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
                case .hunter:
                    for report in (state.guardReports ?? []) where report.from == id {
                        let column = report.nightDay * 2 - 1
                        switch report.claim {
                        case .protected(let target)?: row.values[column] = name(target)
                        case .noGuard?: row.values[column] = "なし"
                        case nil: row.values[column] = "未報告"
                        }
                        let warnings = session.guardWarnings(for: report)
                        row.values[column + 1] = (warnings.isEmpty ? "" : "⚠") + (report.hasMemo ? "📝" : "")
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
