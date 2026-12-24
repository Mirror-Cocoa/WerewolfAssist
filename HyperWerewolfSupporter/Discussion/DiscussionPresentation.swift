import Foundation

// UIKit/SwiftUI に依存しない議論画面用の表示データ。
// 日付選択による履歴の絞り込み（Time Travel）は #50 で対応する。
struct DiscussionSeatPresentation {
    let id: UUID
    let name: String
    let roles: [Role]
    let resultSummary: String
    let deathCause: DeathCause?
}

struct DiscussionResultCell: Equatable {
    let row: Int
    let column: Int
    let text: String
}

enum DiscussionResultLayout {
    static let titles = ["", "占", "", "", "", "霊", "", "", "", "吊", "噛"]
    static let fortuneRow = 1
    static let spiritRow = 5
    static let hangRow = 9
    static let killedRow = 10
    static let columnCount = GameSession.maxDay * 2 + 1
    static let dataRows = [fortuneRow + 1, fortuneRow + 2, fortuneRow + 3,
                           spiritRow + 1, spiritRow + 2, spiritRow + 3, hangRow, killedRow]
}

struct DiscussionPresentation {
    let seats: [DiscussionSeatPresentation]
    let resultCells: [DiscussionResultCell]

    init(session: GameSession) {
        seats = Self.makeSeats(session)
        resultCells = Self.makeResultCells(session)
    }

    private static func fortuneText(_ result: FortuneResultType, symbol: Bool = false) -> String {
        switch result {
        case .white: return symbol ? "○" : "白"
        case .black: return symbol ? "●" : "黒"
        case .melt: return "溶"
        }
    }

    private static func makeSeats(_ session: GameSession) -> [DiscussionSeatPresentation] {
        let state = session.state
        return state.players.map { player in
            let roles = state.roleCOs.filter { $0.playerId == player.id }.map { $0.role }
            let fortunes = state.fortuneResults.filter { $0.to == player.id }.sorted { $0.day < $1.day }
            let spirits = state.spiritResults.filter { $0.to == player.id }.sorted { $0.day < $1.day }
            let entries = fortunes.map {
                String(session.name(of: $0.from).prefix(1)) + fortuneText($0.result, symbol: true)
            } + spirits.map {
                String(session.name(of: $0.from).prefix(1)) + ($0.result == .white ? "○" : "●")
            }
            return DiscussionSeatPresentation(id: player.id, name: PlayerNameDisplay.compact(player.name),
                                               roles: roles, resultSummary: entries.joined(separator: "/"),
                                               deathCause: player.death?.cause)
        }
    }

    private static func makeResultCells(_ session: GameSession) -> [DiscussionResultCell] {
        let state = session.state
        var cells: [DiscussionResultCell] = []
        func add(_ row: Int, _ column: Int, _ text: String) {
            cells.append(DiscussionResultCell(row: row, column: column, text: text))
        }
        func name(_ id: UUID) -> String { PlayerNameDisplay.compact(session.name(of: id)) }

        for (index, id) in session.claimants(for: .fortune).enumerated() {
            let row = DiscussionResultLayout.fortuneRow + index + 1
            add(row, 0, name(id))
            for result in state.fortuneResults.filter({ $0.from == id }) {
                let column = result.day * 2 - 1
                add(row, column, name(result.to))
                add(row, column + 1, fortuneText(result.result))
            }
        }
        for (index, id) in session.claimants(for: .spirit).enumerated() {
            let row = DiscussionResultLayout.spiritRow + index + 1
            add(row, 0, name(id))
            for result in state.spiritResults.filter({ $0.from == id }) {
                let column = result.day * 2 - 1
                add(row, column, name(result.to))
                add(row, column + 1, result.result == .white ? "白" : "黒")
            }
        }
        for player in state.players {
            if let death = player.death, death.cause == .hang {
                add(DiscussionResultLayout.hangRow, death.day * 2 - 1, PlayerNameDisplay.compact(player.name))
            }
        }
        if session.latestDay > 1 {
            for day in 2...session.latestDay {
                let victims = state.players.filter { $0.death?.day == day && $0.death?.cause == .killed }
                let column = day * 2 - 3
                add(DiscussionResultLayout.killedRow, column, victims.first.map { PlayerNameDisplay.compact($0.name) } ?? "-")
                add(DiscussionResultLayout.killedRow, column + 1, victims.dropFirst().first.map { PlayerNameDisplay.compact($0.name) } ?? "-")
            }
        }
        return cells
    }
}
