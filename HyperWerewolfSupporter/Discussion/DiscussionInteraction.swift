import Foundation

/// 座席に触れてから指を離すまでの入力を1つの操作として判定する。
/// 移動したことは指が元の位置に戻っても取り消さず、誤タップを防止する。
struct DiscussionSeatTouch {
    enum Outcome: Equatable { case tap, longPress, drag }

    static let movementThreshold: CGFloat = 10
    static let longPressDuration: TimeInterval = 0.5

    let startedAt: Date
    private(set) var hasMoved = false

    /// 触れた時刻を基準に、新しい操作を開始する。
    init(startedAt: Date) {
        self.startedAt = startedAt
    }

    /// 一度でも移動しきい値を超えたら、ドラッグとして扱う。
    mutating func recordMovement(_ translation: CGSize) {
        hasMoved = hasMoved || hypot(translation.width, translation.height) >= Self.movementThreshold
    }

    /// 指を離したとき、移動・長押し・短いタップを排他的に判定する。
    mutating func finish(at time: Date, translation: CGSize) -> Outcome {
        recordMovement(translation)
        if hasMoved { return .drag }
        return time.timeIntervalSince(startedAt) >= Self.longPressDuration ? .longPress : .tap
    }
}

// ゲームの入力規則は UIKit のジェスチャー・ピッカーとは独立させる。
enum DiscussionAction: String {
    case co = "CO"
    case white = "白"
    case black = "黒"
    case melt = "溶"
    case none = ""
}

struct DiscussionRoleInput {
    enum TapOutcome: Equatable { case ignored, updated }

    private(set) var role: Role = .none
    private(set) var action: DiscussionAction = .none

    var resultActions: [DiscussionAction] {
        switch role {
        case .fortune: return [.white, .black, .melt]
        case .spirit: return [.white, .black]
        default: return []
        }
    }

    mutating func selectRole(_ role: Role) {
        self.role = role
        action = .co
    }

    mutating func selectAction(_ action: DiscussionAction) {
        guard action == .co || resultActions.contains(action) else { return }
        self.action = action
    }

    func resultsEnabled(in session: GameSession) -> Bool {
        return !session.claimants(for: role).isEmpty
    }

    /// 選択中の役職・操作に従い、COまたは霊能結果の入力をモデルへ委譲する。
    func tap(playerID: UUID, in session: GameSession) -> TapOutcome {
        if action == .co {
            if session.recordCO(playerID: playerID, role: role) { return .updated }
        } else if role == .spirit {
            let result: SpiritResultType
            switch action {
            case .white: result = .white
            case .black: result = .black
            default: return .ignored
            }
            if session.recordSpirit(from: playerID, result: result) { return .updated }
        }
        return .ignored
    }

    func canStartFortune(from id: UUID, in session: GameSession) -> Bool {
        return role == .fortune && resultActions.contains(action)
            && session.claimants(for: .fortune).contains(id)
    }

    @discardableResult
    func recordFortune(from: UUID, to: UUID, in session: GameSession) -> Bool {
        guard canStartFortune(from: from, in: session), from != to else { return false }
        let result: FortuneResultType
        switch action {
        case .white: result = .white
        case .black: result = .black
        case .melt: result = .melt
        default: return false
        }
        return session.recordFortune(from: from, to: to, result: result)
    }
}

// 吊り・噛みの2段階入力。確定まで GameSession は更新しない。
struct DiscussionDayInput {
    enum Choice: Equatable {
        case placeholder, noDeath, player(UUID)
    }
    enum RequestOutcome: Equatable { case selected, showPicker, ignored }
    enum FinishOutcome: Equatable { case cancelled, showKilledPicker, advanced }

    private(set) var choices: [Choice] = []
    private(set) var selectingKilled = false
    private var pendingHang: UUID?

    var componentCount: Int { selectingKilled ? 2 : 1 }

    func title(for choice: Choice, in session: GameSession) -> String {
        switch choice {
        case .placeholder: return selectingKilled ? "【噛まれた人を選択】" : "【吊られた人を選択】"
        case .noDeath: return "GJ"
        case .player(let id): return session.name(of: id)
        }
    }

    mutating func request(day: Int, in session: GameSession) -> RequestOutcome {
        if session.selectDay(day) { return .selected }
        guard day == session.latestDay + 1, day <= GameSession.maxDay else { return .ignored }
        cancel()
        prepareChoices(in: session)
        return .showPicker
    }

    private mutating func prepareChoices(in session: GameSession) {
        let players = session.state.players.filter { $0.isAlive && $0.id != pendingHang }
        choices = [.placeholder]
        if selectingKilled { choices.append(.noDeath) }
        choices.append(contentsOf: players.map { .player($0.id) })
    }

    private mutating func cancelled() -> FinishOutcome {
        cancel()
        return .cancelled
    }

    mutating func cancel() {
        pendingHang = nil
        selectingKilled = false
        choices.removeAll()
    }

    mutating func finish(selection: [Int]?, in session: GameSession) -> FinishOutcome {
        guard let selection = selection, selection.allSatisfy({ choices.indices.contains($0) }),
              let first = selection.first else { return cancelled() }

        if !selectingKilled {
            guard case .player(let id) = choices[first] else { return cancelled() }
            pendingHang = id
            selectingKilled = true
            prepareChoices(in: session)
            return .showKilledPicker
        }

        guard let hanged = pendingHang, selection.count == 2 else { return cancelled() }
        var killed: [UUID] = []
        switch choices[first] {
        case .placeholder:
            return cancelled()
        case .noDeath:
            if case .player = choices[selection[1]] { return cancelled() }
        case .player(let id):
            killed.append(id)
            if case .player(let second) = choices[selection[1]] { killed.append(second) }
        }

        let advanced = session.advanceDay(hanged: hanged, killed: killed)
        cancel()
        return advanced ? .advanced : .cancelled
    }
}
