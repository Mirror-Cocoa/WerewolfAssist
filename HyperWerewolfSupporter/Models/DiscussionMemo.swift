import Foundation

/// 記録時の自由記述と選択文言。定型句設定の変更で過去の記録を書き換えない。
struct DiscussionMemo: Codable, Equatable {
    static let maximumNoteCharacters = 500

    let note: String
    let chips: [String]

    /// 警告や判定とは独立して、補足情報の有無だけを返す。
    var isEmpty: Bool { note.isEmpty && chips.isEmpty }

    /// 狩人日記と同じ短縮表示。先頭4書記素を使い、結合文字や絵文字を途中で分断しない。
    var preview: String {
        let freeText = note.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let text = freeText.isEmpty ? chips.joined(separator: "／") : freeText
        return text.count > 4 ? String(text.prefix(4)) + "…" : text
    }
}

/// 個人設定は既存の狩人日記の保存キーを再利用し、過去メモは文字列のまま保持する。
enum DiscussionMemoTemplates {
    static let storageKey = "hunterDiary.noteTemplates"
    static let defaultText = "怪しい\n正しそう\nおかしい\n要確認\n矛盾"

    /// 入力行の空白と重複を除き、入力順を保つ。
    static func normalized(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 現在の候補から外れた選択済み文言は、当該メモの履歴としてのみ扱う。
    static func historical(_ selected: [String], templates: [String]) -> [String] {
        selected.filter { !templates.contains($0) }
    }
}

/// 狩人日記の既存呼び出しと共通実装を接続する。保存形式は変更しない。
typealias GuardNoteTemplates = DiscussionMemoTemplates

/// 当面の対象は占い・霊能。狩人日記は既存の夜単位の記録を維持する。
enum DiscussionMemoResultKind: String, Codable, Hashable {
    case fortune, spirit
}

/// 評価対象を名前や席番でなくUUIDで識別する。
/// 同じ人・日でも、個人メモと各報告へのメモは混同しない。
enum DiscussionMemoKey: Codable, Hashable {
    case participant(playerID: UUID, day: Int)
    case result(kind: DiscussionMemoResultKind, reporterID: UUID, targetID: UUID, day: Int)
}

/// 一対戦に属する主観的な補足。対戦後に名簿や定型句設定へ保存しない。
struct DiscussionMemoStore: Codable, Equatable {
    private struct Entry: Codable, Equatable {
        let key: DiscussionMemoKey
        let memo: DiscussionMemo
    }

    private var entries: [Entry] = []

    /// 新規対戦のメモは空から開始する。
    init() {}

    /// 空になったときに旧GameStateと同様の省略可能な保存形式へ戻せる。
    var isEmpty: Bool { entries.isEmpty }

    /// 完全に一致する記録のみを返す。他の日や報告者のメモは流用しない。
    func memo(for key: DiscussionMemoKey) -> DiscussionMemo? {
        entries.first { $0.key == key }?.memo
    }

    /// 同一キーの記録のみ訂正する。空のメモは削除し、他のメモを保持する。
    @discardableResult
    mutating func set(_ memo: DiscussionMemo?, for key: DiscussionMemoKey) -> Bool {
        guard memo.map({ $0.note.count <= DiscussionMemo.maximumNoteCharacters }) ?? true else { return false }
        entries.removeAll { $0.key == key }
        if let memo, !memo.isEmpty { entries.append(Entry(key: key, memo: memo)) }
        return true
    }

    /// 誤登録としてCOを削除した場合のみ、その判定者・役職に属する結果メモを消す。
    /// 個人メモや他の判定者の記録は削除しない。
    mutating func removeResultMemos(kind: DiscussionMemoResultKind, reporterID: UUID) {
        entries.removeAll { entry in
            guard case .result(let entryKind, let entryReporter, _, _) = entry.key else { return false }
            return entryKind == kind && entryReporter == reporterID
        }
    }
}
