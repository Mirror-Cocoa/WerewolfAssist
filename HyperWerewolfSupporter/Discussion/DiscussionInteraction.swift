import Foundation

/// 座席に触れてから指を離すまでの入力を1つの操作として判定する。
/// 移動したことは指が元の位置に戻っても取り消さず、誤タップを防止する。
struct DiscussionSeatTouch {
    enum Outcome: Equatable { case tap, drag, ignored }

    static let movementThreshold: CGFloat = 10
    // 実機で確認した標準の長押し時間。押下・待機・判定には単調時計を使う。
    static let longPressDuration: Duration = .milliseconds(500)

    let startedAt: ContinuousClock.Instant
    let holdDuration: Duration
    private(set) var hasMoved = false
    private(set) var longPressRecognized = false

    /// 同じ単調時計で取得した押下時刻を基準に、新しい操作を開始する。
    /// 待機時間を注入できるようにし、異なる秒数でも成立時刻をテストする。
    init(startedAt: ContinuousClock.Instant, holdDuration: Duration = Self.longPressDuration) {
        self.startedAt = startedAt
        self.holdDuration = holdDuration
    }

    /// 指を押した時点から、指定された時間が経過するまでの期限。
    var deadline: ContinuousClock.Instant {
        startedAt.advanced(by: holdDuration)
    }

    /// 一度でも移動しきい値を超えたら、ドラッグとして扱う。
    mutating func recordMovement(_ translation: CGSize) {
        guard !longPressRecognized else { return }
        hasMoved = hasMoved || hypot(translation.width, translation.height) >= Self.movementThreshold
    }

    /// 押下中に待機時間が満了した場合に一度だけ長押しを確定する。
    /// しきい値を超えて移動した入力は、元の位置に戻っても長押しにしない。
    mutating func recognizeLongPress(at time: ContinuousClock.Instant) -> Bool {
        guard time >= deadline, !hasMoved, !longPressRecognized else { return false }
        longPressRecognized = true
        return true
    }

    /// 指を離したときは短いタップかドラッグだけを確定する。
    /// 発火済みの長押しと、待機満了とほぼ同時の解放は他の操作に転用しない。
    mutating func finish(at time: ContinuousClock.Instant, translation: CGSize) -> Outcome {
        guard !longPressRecognized else { return .ignored }
        recordMovement(translation)
        if hasMoved { return .drag }
        return time >= deadline ? .ignored : .tap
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


    func title(for choice: Choice, in session: GameSession) -> String {
        switch choice {
        case .placeholder: return selectingKilled ? "【噛まれた人を選択】" : "【吊られた人を選択】"
        case .noDeath: return "GJ"
        case .player(let id): return session.name(of: id)
        }
    }

    mutating func request(day: Int, in session: GameSession) -> RequestOutcome {
        if session.selectDay(day) { return .selected }
        guard day == session.latestDay + 1,
              session.state.players.contains(where: { $0.isAlive }) else { return .ignored }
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

    /// 吊りは1人、噛みはGJ・1人・任意の2人を受け付け、確定に成功した場合だけ日付を進める。
    mutating func finish(selection: [Int]?, in session: GameSession) -> FinishOutcome {
        guard let selection = selection, selection.allSatisfy({ choices.indices.contains($0) }),
              let first = selection.first else { return cancelled() }

        if !selectingKilled {
            guard selection.count == 1, case .player(let id) = choices[first] else { return cancelled() }
            pendingHang = id
            selectingKilled = true
            prepareChoices(in: session)
            return .showKilledPicker
        }

        guard let hanged = pendingHang, (1...2).contains(selection.count) else { return cancelled() }
        let secondChoice = selection.dropFirst().first.map { choices[$0] }
        var killed: [UUID] = []
        switch choices[first] {
        case .placeholder:
            return cancelled()
        case .noDeath:
            if case .some(.player(_)) = secondChoice { return cancelled() }
        case .player(let id):
            killed.append(id)
            if case .some(.player(let second)) = secondChoice { killed.append(second) }
        }

        let advanced = session.advanceDay(hanged: hanged, killed: killed)
        cancel()
        return advanced ? .advanced : .cancelled
    }
}
