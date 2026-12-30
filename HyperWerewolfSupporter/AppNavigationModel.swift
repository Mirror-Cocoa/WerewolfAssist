import Combine
import Foundation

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

    /// 同一対戦の設定と初期配置が共有する編集モデル。画面の再生成では破棄せず、タイトル復帰時に解放する。
    private(set) var setupModel: PlayerSetupViewModel?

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

    /// 配役人数が一致する場合だけ、同じ編集モデルを再利用して初期配置へ遷移する。
    /// 新規モデルの準備は初回だけ行い、画面を戻っても割当・仮名・ドラッグのスコープを維持する。
    func continueToSetup(defaults: UserDefaults = .standard,
                         prepareNewModel: (PlayerSetupViewModel) -> Void = { _ in }) {
        guard case .regulation(let draft) = state,
              let regulation = draft.configuration else { return }
        if let setupModel {
            guard setupModel.updateRegulation(regulation) else { return }
        } else {
            let model = PlayerSetupViewModel(defaults: defaults, regulation: regulation)
            prepareNewModel(model)
            setupModel = model
        }
        // ナビゲーション先を公開する前にモデルを確定し、古いViewのクロージャからも同じ参照を取得できるようにする。
        state = .setup(draft)
    }

    /// 同じレギュレーションのセッションだけを開始し、二重開始や人数・配役不整合を拒否する。
    func start(_ session: GameSession) {
        guard case .setup(let draft) = state, draft.configuration == session.regulation else { return }
        state = .discussion(session)
    }

    /// タイトルへ戻り、編集中の設定・配置・対戦セッションへの参照を手放す。参加者名簿は削除しない。
    func returnToTitle() {
        setupModel = nil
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
