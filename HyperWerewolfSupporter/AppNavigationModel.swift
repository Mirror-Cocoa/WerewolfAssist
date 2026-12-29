import Combine

// 画面遷移とレギュレーション・セッションを一つの状態として表し、不整合な組み合わせを防ぐ。
enum AppNavigationState {
    case title
    case participants
    case regulation(RegulationDraft)
    case setup(RegulationDraft)
    case discussion(GameSession)

    /// 現在の遷移状態からNavigationStackの画面経路を導出する。
    var path: [AppRoute] {
        switch self {
        case .title: return []
        case .participants: return [.participants]
        case .regulation: return [.regulation]
        case .setup: return [.regulation, .setup]
        case .discussion: return [.regulation, .setup, .discussion]
        }
    }
}

@MainActor
final class AppNavigationModel: ObservableObject {
    @Published private(set) var state: AppNavigationState = .title

    /// 状態から導出した現在の画面経路。別の可変配列を持たず、不整合を防ぐ。
    var path: [AppRoute] { state.path }

    /// 初期配置へ進んでも編集中の配役を保持し、戻った際に手動変更を復元する。
    var regulationDraft: RegulationDraft {
        switch state {
        case .regulation(let draft), .setup(let draft): return draft
        case .discussion(let session): return RegulationDraft(configuration: session.regulation)
        default: return RegulationDraft()
        }
    }

    /// タイトル画面で選択されたメニューの遷移を実行する。タイトル以外からの連打を拒否する。
    /// - Parameters:
    ///   - route: 参加者登録または対戦開始の意図。
    ///   - initialRegulationCount: 編集開始時の推薦配役に使用する人数。
    func select(_ route: TitleRoute, initialRegulationCount: Int = 12) {
        guard case .title = state else { return }
        switch route.destination {
        case .participants: state = .participants
        case .regulation: state = .regulation(RegulationDraft(totalCount: initialRegulationCount))
        case .setup, .discussion: break
        }
    }

    /// 配役の編集中だけ更新を許可し、初期配置・対戦へ進んだ設定の不意な変更を防ぐ。
    func updateRegulation(_ draft: RegulationDraft) {
        guard case .regulation = state else { return }
        state = .regulation(draft)
    }

    /// 配役人数が一致する場合だけ初期配置へ遷移する。
    func continueToSetup() {
        guard case .regulation(let draft) = state, draft.configuration != nil else { return }
        state = .setup(draft)
    }

    /// 同じレギュレーションのセッションだけを開始し、二重開始や人数・配役不整合を拒否する。
    func start(_ session: GameSession) {
        guard case .setup(let draft) = state, draft.configuration == session.regulation else { return }
        state = .discussion(session)
    }

    /// タイトルへ戻り、編集中の設定や対戦セッションへの参照を手放す。参加者名簿は削除しない。
    func returnToTitle() {
        state = .title
    }

    /// 戻る操作で初期配置から設定へ戻る場合は配役の入力を保持する。開始済みの設定画面への復帰は許可しない。
    func updatePath(_ proposedPath: [AppRoute]) {
        guard proposedPath != path else { return }
        if proposedPath.isEmpty {
            returnToTitle()
        } else if case .setup(let draft) = state, proposedPath == [.regulation] {
            state = .regulation(draft)
        } else if case .discussion = state,
                  proposedPath == [.regulation, .setup] || proposedPath == [.regulation] {
            returnToTitle()
        }
    }
}
