import Foundation

/// 村の配役数に使用する安定したID。COの有無や表示名とは独立し、将来の役職カタログにも引き継げる。
enum VillageRoleID: String, CaseIterable, Codable, Identifiable, Hashable {
    case villager, werewolf, fortune, spirit, hunter, madman, sharer, fox

    /// カタログの表示名や絵文字が変更されても、配役を識別するIDは変えない。
    var id: String { rawValue }

    /// 現段階の標準表示名。役職カタログ導入後はIDを使って表示設定を参照する。
    var title: String {
        switch self {
        case .villager: return "村人"
        case .werewolf: return "人狼"
        case .fortune: return "占い師"
        case .spirit: return "霊能者"
        case .hunter: return "狩人"
        case .madman: return "狂人"
        case .sharer: return "共有者"
        case .fox: return "妖狐"
        }
    }

    /// 現段階の標準絵文字。役職IDと分けて表示用に使用する。
    var emoji: String {
        switch self {
        case .villager: return "👤"
        case .werewolf: return "🐺"
        case .fortune: return "🔮"
        case .spirit: return "👻"
        case .hunter: return "🛡️"
        case .madman: return "🤡"
        case .sharer: return "🤝"
        case .fox: return "🦊"
        }
    }
}

/// 確定した一村分の設定。秘密の役職割当ではなく、公開レギュレーションの人数・ルールのみを保持する。
struct VillageRegulation: Equatable {
    static let supportedCounts = 4...16
    let totalCount: Int
    private let counts: [VillageRoleID: Int]
    let allowsConsecutiveGuard: Bool
    let hasInitialFortune: Bool

    /// 役職人数の合計が卓人数に一致する場合だけ、確定済み設定を生成する。
    init?(totalCount: Int, counts: [VillageRoleID: Int], allowsConsecutiveGuard: Bool,
          hasInitialFortune: Bool) {
        guard Self.supportedCounts.contains(totalCount),
              counts.values.allSatisfy({ (0...Self.supportedCounts.upperBound).contains($0) }),
              counts.values.reduce(0, +) == totalCount else { return nil }
        self.totalCount = totalCount
        self.counts = Dictionary(uniqueKeysWithValues: VillageRoleID.allCases.map { ($0, counts[$0, default: 0]) })
        self.allowsConsecutiveGuard = allowsConsecutiveGuard
        self.hasInitialFortune = hasInitialFortune
    }

    /// 採用しない役職は0人とし、呼び出し側に欠損キーの処理を要求しない。
    func count(of role: VillageRoleID) -> Int { counts[role, default: 0] }
}

/// 編集中の入力。一時的な空き・過剰を許容し、確定済みの村設定には不整合を持ち込まない。
struct RegulationDraft: Equatable {
    private(set) var totalCount: Int
    private var counts: [VillageRoleID: Int]
    private(set) var isCustom = false
    var allowsConsecutiveGuard = true
    var hasInitialFortune = true

    /// 初期値は対応する人数範囲に収め、全役職の合計が一致するおすすめ配役を表示する。
    init(totalCount: Int = 12) {
        let bounded = min(max(totalCount, VillageRegulation.supportedCounts.lowerBound),
                          VillageRegulation.supportedCounts.upperBound)
        self.totalCount = bounded
        counts = Self.recommendedCounts(for: bounded)
    }

    /// 確定済み村設定を再表示する際も役職の人数・ルールを失わない。
    init(configuration: VillageRegulation) {
        totalCount = configuration.totalCount
        counts = Dictionary(uniqueKeysWithValues: VillageRoleID.allCases.map { ($0, configuration.count(of: $0)) })
        isCustom = counts != Self.recommendedCounts(for: totalCount)
        allowsConsecutiveGuard = configuration.allowsConsecutiveGuard
        hasInitialFortune = configuration.hasInitialFortune
    }

    /// 配役済み人数は役職別の人数から導出する。
    var assignedCount: Int { counts.values.reduce(0, +) }

    /// 正は空き人数、負は過剰人数。色のみに依存しない警告表示に利用する。
    var difference: Int { totalCount - assignedCount }

    /// 一致しない編集中の配役を初期配置・対戦へ引き継がない。
    var configuration: VillageRegulation? {
        VillageRegulation(totalCount: totalCount, counts: counts,
                          allowsConsecutiveGuard: allowsConsecutiveGuard,
                          hasInitialFortune: hasInitialFortune)
    }

    /// 未採用の役職にも0人の入力欄を提供する。
    func count(of role: VillageRoleID) -> Int { counts[role, default: 0] }

    /// おすすめモードでは合計人数に合わせて配役を更新し、カスタムモードでは利用者の入力を維持する。
    @discardableResult
    mutating func setTotalCount(_ count: Int) -> Bool {
        guard VillageRegulation.supportedCounts.contains(count), count != totalCount else { return false }
        totalCount = count
        if !isCustom { counts = Self.recommendedCounts(for: count) }
        return true
    }

    /// 個別役職は卓人数を増減させない。空きがある場合だけ増員し、過剰状態からの減員は許可する。
    @discardableResult
    mutating func setCount(_ count: Int, for role: VillageRoleID) -> Bool {
        let current = self.count(of: role)
        guard (0...VillageRegulation.supportedCounts.upperBound).contains(count),
              count != current, count < current || count - current <= difference else { return false }
        counts[role] = count
        isCustom = true
        return true
    }

    /// 利用者が明示的におすすめへ戻す場合だけ、手動配役を置き換える。村ルールの入力は維持する。
    mutating func resetRecommendation() {
        counts = Self.recommendedCounts(for: totalCount)
        isCustom = false
    }

    /// 初期案の配役。界隈による差を考慮し、推奨値は出発点とする。共有者・妖狐は手動で採用する。
    private static func recommendedCounts(for total: Int) -> [VillageRoleID: Int] {
        let wolves = total < 7 ? 1 : (total < 12 ? 2 : 3)
        var counts: [VillageRoleID: Int] = [
            .werewolf: wolves,
            .fortune: 1,
            .spirit: total >= 9 ? 1 : 0,
            .hunter: total >= 7 ? 1 : 0,
            .madman: total >= 10 ? 1 : 0,
            .sharer: 0,
            .fox: 0
        ]
        counts[.villager] = total - counts.values.reduce(0, +)
        return counts
    }
}
