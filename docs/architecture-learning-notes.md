# WerewolfAssist 設計・技術学習ノート

このノートは、HyperWerewolfSupporter のモダナイゼーションを、iOS開発の学習・転職時の振り返りに活かすためのもの。
用語の辞書ではなく、**何が問題だったか → なぜこの設計にしたか → どのコードに現れているか → どこまで保証できるか**を記録する。

- 初版: 2026-12-24 / 更新: 2026-12-25（GitHub ActionsによるCI追加）
- 対象: `modernization` の [0cca99a](https://github.com/Mirror-Cocoa/WerewolfAssist/commit/0cca99a00a14d1e35578c774a7aa7966f1a3ec7a) と、参加者登録画面の SwiftUI 移行 [91e82a4 / PR #52](https://github.com/Mirror-Cocoa/WerewolfAssist/pull/52)。
- 現時点の状態: 主要4画面のSwiftUI化・XCTest導入済み。本人から回帰テストとXCTestの成功報告あり。iOS 16への引き上げ後、SwiftUI App / NavigationStackへの移行を実装し、ルーティングを含む39件のテスト構成に更新した。移行後のMacでのXCTest・実機確認も本人から成功報告あり。次の段階としてGitHub ActionsでCIを構成する。[16. NavigationStackと状態駆動の画面遷移](#16-navigationstackと状態駆動の画面遷移) を参照。第6〜15章は各段階での設計記録。
- 運用: 今後、新機能・リファクタリングで新しい設計判断やSwiftの概念を使ったら、このノートに追記する。既存の仕様・検証手順は [game-state-migration.md](game-state-migration.md) などの個別ドキュメントも参照する。

## 1. 最初に押さえたい全体像

従来はUIKitのViewControllerが、画面描画、参加者データ、対戦の状態、タイマー、ジェスチャー処理など、多くを同時に担当していた。目標は単にSwiftUIに置き換えることではなく、**UIを変えてもゲームのルールや保存データを変更せずに済む構造**を作ること。

| レイヤー・役割 | 実体 | 担当すること |
| --- | --- | --- |
| Model / Domain | `PlayerRegistry`, `GameSession`, `GameState`, `DiscussionTimerState` | 名簿・永続化・対戦の状態・ルール・時間計算 |
| Presentation / Input | `DiscussionPresentation`, `DiscussionRoleInput`, `DiscussionDayInput` | 表示用データの生成、ユーザー操作の解釈、複数段階の入力 |
| ViewModel（参加者登録） | `ParticipantRegistrationViewModel` | 画面からの操作受付、Modelへの委譲、保存と状態通知 |
| ViewModel（初期配置） | `PlayerSetupViewModel` / `PlayerSetupState` | 人数・名簿・選択順・GameSession生成、派生状態の公開 |
| ViewModel（議論） | `DiscussionViewModel` | 操作を既存のルールへ委譲、表示スナップショット・タイマー・入力途中状態を公開 |
| SwiftUI View（議論） | `DiscussionView`, `DiscussionBoardView`, `DiscussionResultTableView` | 座席・結果表・操作ボタン・ピッカーの描画、ジェスチャー |
| SwiftUI画面の所有者 | `DiscussionScreen` / `PlayerSetupScreen` / `ParticipantRegistrationScreen` | ViewModelの寿命、ツールバー、シート、画面ライフサイクル |
| SwiftUI View（参加者登録） | `ParticipantRegistrationView`, `ParticipantNameEditor` | 状態に応じた一覧・入力画面の宣言 |
| SwiftUI View（タイトル） | `TitleView` | タイトル・2つの選択肢を描画し、ルート選択を通知 |
| SwiftUI View（初期配置） | `PlayerSetupView` / `PlayerSetupBoard` | 名簿・人数表示・座席の宣言的描画、選択操作の通知 |
| ルーティング | `TitleRoute` / `AppRoute` / `AppNavigationModel` | 型付き遷移と対戦セッションの状態管理 |
| アプリと画面遷移の構成 | `WerewolfAssistApp` / `AppRootView` | WindowGroup、NavigationStack、遷移先の構成 |

```mermaid
flowchart TD
    Title["TitleView（SwiftUI）"] -->|"TitleRoute"| Router["AppNavigationModel / AppRootView"]
    Router --> Bridge["ParticipantRegistrationScreen"]
    Router --> SetupBridge["PlayerSetupScreen"]
    SetupBridge --> SetupView["PlayerSetupView（SwiftUI）"]
    SetupView -->|"選択操作"| SetupVM["PlayerSetupViewModel"]
    SetupVM -->|"@Published state"| SetupView
    SetupVM --> Registry
    Bridge --> View["ParticipantRegistrationView<br/>SwiftUI"]
    View -->|"編集・追加・削除・本人指定"| VM["ParticipantRegistrationViewModel"]
    VM -->|"@Published で状態通知"| View
    VM --> Registry["PlayerRegistry"]
    Registry --> Defaults["UserDefaults"]
    SetupVM -->|"GameSessionを生成"| Session
    SetupBridge -->|"生成した参照を渡す"| Discussion["DiscussionScreen"]
    Discussion --> DiscussionView["DiscussionView（SwiftUI）"]
    DiscussionView -->|"操作"| DiscussionVM["DiscussionViewModel"]
    DiscussionVM -->|"@Published"| DiscussionView
    DiscussionVM --> Input["DiscussionRoleInput / DiscussionDayInput"]
    Input --> Session["GameSession"]
    Registry -->|"参加者のスナップショット"| Session
    Session --> Presentation["DiscussionPresentation"]
    Presentation --> DiscussionVM
    DiscussionVM --> Timer["DiscussionTimerController"]
    Timer --> Countdown["DiscussionTimerState"]
```

ここでいうレイヤーは実際の責務を説明する区分であり、プロジェクト全体が厳密なClean ArchitectureやDDDを採用済みという意味ではない。主要画面のコンテンツとアプリ全体のナビゲーションを段階的にSwiftUIへ移行した構成。

## 2. MVC・MVVM・責務分離

### MVC と MVVM の違い

| | MVC | MVVM |
| --- | --- | --- |
| 主な要素 | Model / View / Controller | Model / View / ViewModel |
| 画面の状態 | ControllerがViewの更新を指示することが多い | ViewModelが状態を公開し、Viewが監視する |
| UIKitでの典型例 | `UITableViewDataSource`、`reloadData()`、`IBAction` | UIKitでも採用可能 |
| SwiftUIでの典型例 | SwiftUIでもMVC風の分離は可能 | `ObservableObject`、`@Published`、`@ObservedObject` |
| 注意点 | Controllerが肥大化しやすい | ViewModelに何でも集めると、同じ肥大化が起こる |

MVCが古くてMVVMが常に優れているわけではない。UIの仕組み、機能の複雑さ、テストのしやすさで選ぶ。今回のSwiftUIへの移行は、状態を監視する仕組みと相性がよいためMVVMを使った。

### SRP（一つの変更理由）・SoC（関心の分離）

- **SRP: Single Responsibility Principle** — クラスやモジュールの責務を、同じ理由で変更されるものにまとめる。メソッドを一つにする原則ではない。
- **SoC: Separation of Concerns** — UIの描画、ビジネスルール、保存、時間計算など、異なる関心事を分ける。
- **凝集度 / 結合度** — 関係する処理を近くに集め、異なる責務への依存を必要最小限にする。

議論画面では、`UnderDiscussionViewController` が担当していた操作・描画・時間管理を、個別のコンポーネントへ分離した。結果表のレイアウト変更が時間計算に影響しない、タイマーのテストにUIKitが不要、というのが具体的な利点。分割するためだけにファイルを細分化するのは目的ではない。

Spring BootでのController（HTTPの入出力）とService（処理・ルール）の分離を思い浮かべると入りやすい。ただし、iOSのViewModelはHTTPのServiceではなく画面固有の状態・操作を扱う。今回のModelはRepository層やUseCase層を厳格に分けているわけではない。

関連: [UnderDiscussionViewController.swift](../HyperWerewolfSupporter/UnderDiscussionViewController.swift)、[Discussionディレクトリ](../HyperWerewolfSupporter/Discussion)

## 3. データ設計: ID・状態・永続化

関連: [GameModels.swift](../HyperWerewolfSupporter/Models/GameModels.swift)

### UUIDと識別子（Identity）

名前や配列のインデックスを人の識別子にすると、名前変更、追加、削除、座席順変更のたびに関連が壊れやすい。今回の `Player.id` はUUIDで一度発行すると維持する。

- `PlayerRegistry.players` の登録順と `GameSession.state.players` の座席順は独立可能。
- 自分のID、CO、占い師、占い対象などはUUIDで関連付ける。
- 名前が短縮表示で同じになっても、データ上の人物は区別できる。
- SwiftUIの `ForEach(..., id: \.id)` でも、行の安定した識別子として利用する。
- ただしUUIDだけで入力エラーやデータ整合性が自動的に防げるわけではない。存在確認・重複確認はModelで実施する。

DBでいう主キーと表示名を分ける考え方に近い。行番号や名前は主キーの代わりにはしない。

### Single Source of Truth（状態の唯一の正本）

同じ事実を複数箇所で別々に更新すると、同期漏れが起こる。対戦中のルール・記録は1対戦につき一つの `GameSession` を正本にする。

| 管理するデータ | 所有者 | 保存 |
| --- | --- | --- |
| 登録した名前と本人ID | `PlayerRegistry` | UserDefaultsの `playerRegistry` |
| 座席順、CO、死亡、占い・霊能結果、日付 | `GameSession` → `GameState` | 現仕様では対戦中のみメモリ |
| 表示用の省略名、座席・表のデータ | `DiscussionPresentation` 等 | 必要に応じて生成、保存しない |
| 入力途中の名前や選択中の役職 | View / ViewModel / Input | 一時状態 |

名簿を対戦データから分離したので、対戦終了後に名簿が消えたり死亡情報が持ち越されたりする問題を避ける構造になった。画面間では、UILabelや対戦データのコピーではなく `GameSession` の参照を渡す。

注意: `PlayerRegistry` は値型で画面ごとに読み込むため、同時に複数の画面・Sceneから編集することまで厳密に保証しているわけではない。現在は再表示時に `reload()` する。複数編集を扱うなら共有ストアや競合制御が必要。

### struct（値型）と class（参照型）

| | struct | class |
| --- | --- | --- |
| 代入・引数渡し | 値のコピーという意味論 | 同じインスタンスへの参照を共有 |
| 今回の例 | Player、GameState、PlayerRegistry、DiscussionTimerState | GameSession、ViewModel、TimerController |
| 使いどころ | スナップショット、更新前後の状態、データ | 共有状態、ライフサイクル、監視対象 |
| 注意点 | コピーの中に参照型が含まれると、その内部は共有しうる | 意図しない共有・循環参照・並行更新に注意 |

`GameSession` は共有したいのでclass、名簿は対戦と分離し更新候補を作りたいのでstruct。SwiftのArrayなどにはコピーオンライトによる最適化もあるが、値型としての振る舞いを前提に設計する。

関連するSwiftの機能:
- `private(set)`: 読み取りは許可し、直接の書き込みを制限。状態を変更する入口をModelやViewModelのメソッドに限定。
- `mutating`: structのメソッドが自身の状態を書き換える場合に必要。
- `final class`: 継承を禁止し、今回想定する使い方を明確化。
- Optional（`UUID?`, `DeathInfo?`）: 「本人未指定」「まだ死亡していない」を型で表現。`guard let` で安全に取り扱う。

### CodableとUserDefaults、後方互換性

`Codable` はSwiftの値をエンコード・デコード可能にする仕組み。現在は `JSONEncoder` / `JSONDecoder` で名簿をデータ化してUserDefaultsに保存する。

既存ユーザーの名簿を失わないように、`playerRegistry` → 旧 `gameState` → 旧 `person` の順で読み込む移行経路を用意した。旧キーは削除しない。旧形式にIDがない場合はUUIDを生成して新形式を保存する。

UserDefaultsは小さな設定・名簿に適するが、巨大な履歴・検索・トランザクションを扱うDBではない。Codableは暗号化でもない。対戦履歴を永続化するようになった際は、データ量・移行・整合性を踏まえて別方式も検討する。

旧データ移行、空の名簿が有効であること、旧キーを保持することはテスト対象。すでに失われたデータまで復元できるわけではない。

## 4. ゲームルール・入力・表示の分離

### カプセル化と不変条件（Invariant）

`GameSession.recordCO` / `recordFortune` / `recordSpirit` / `advanceDay` などを経由して状態を変更し、データ整合性を守る。

例: 占い結果は「COした占い師が自分以外を占う」、同じ占い師・同じ日には一件（訂正時は対象レコードのみ置換）。死亡者へのCO・占い結果の後入力は許容する。UIの入力可否だけにルールを依存させない。

現在の4〜16人、15日間、占い・霊能のCO枠各3人、1人2役までといった制限は現行仕様・表示制約。人狼一般の普遍的なルールではない。

### enum・状態遷移・アトミックな更新

`DiscussionAction` はCO/白/黒/溶などの選択肢、`DiscussionDayInput.Choice` は選択なし/GJ/参加者UUIDをenumで表現している。文字列比較や特別な行番号よりも、意図が読み取りやすい。関連値付きenumで「値を持つ場合」を表せる。

吊り・噛みの入力では、吊りを選択した時点で対戦を進めず、噛み対象まで確定した段階で `GameSession.advanceDay` を呼ぶ。

```mermaid
flowchart TD
    Start["翌日を選択"] --> Hang["吊り対象を選択"]
    Hang --> Kill["噛み対象 / GJを選択"]
    Kill --> Check{"全条件を満たす？"}
    Check -->|はい| Commit["吊り・噛み・日付をまとめて更新"]
    Check -->|いいえ| Cancel["入力を破棄・対戦状態を保持"]
    Hang -->|キャンセル| Cancel
    Kill -->|キャンセル| Cancel
```

これは状態遷移（State Machine）の考え方。今は `selectingKilled` や `pendingHang` を持つ構造で、全遷移が単一enumの厳密な状態機械として設計されているわけではない。

**アトミック性（Atomicity）** は、成立条件を満たした操作を全部適用するか、何もしないかという考え方。DBのトランザクションやSnowflakeのDMLをイメージすると理解しやすい。今回は事前条件をすべて検証してから、メモリ上の状態を順に更新する設計であり、DBのACIDトランザクションや並行実行時の原子性を保証するわけではない。

関連: [DiscussionInteraction.swift](../HyperWerewolfSupporter/Discussion/DiscussionInteraction.swift)

### Presentation Model / Projection（表示用の射影）

`DiscussionPresentation(session:)` は `GameSession` から座席と結果表の描画に必要な情報だけを組み立てる。描画側が「どの占い師の結果をどの行に出すか」を計算しなくてよい。

```swift
// DiscussionViewModel.swift の処理を抜粋
private func refreshPresentation() {
    presentation = DiscussionPresentation(session: session)
}
```

PresentationはModelから生成したスナップショットであって、別の正本ではない。表示情報はViewへ渡すDTOに似ているが、用途はUI向けの射影。ViewModelとは別に、状態を持たない表示データを組み立てる型として採用した。

省略名はこの段階で生成し、名簿の元データは変更しない。SQLのSELECTで必要な列・計算結果を射影するイメージに近い。

関連: [DiscussionPresentation.swift](../HyperWerewolfSupporter/Discussion/DiscussionPresentation.swift)、[DiscussionRenderers.swift](../HyperWerewolfSupporter/Discussion/DiscussionRenderers.swift)

## 5. タイマー・ライフサイクル・DI

### 時間計算と表示イベントを分離する

以前はタイマー通知が止まると経過時間も止まる問題があった。#65で導入した `DiscussionTimerState` は「何回Timerが発火したか」ではなく、保存済みの経過時間と稼働開始時刻から経過時間・残り時間を求める。

```swift
// 概念を示す簡略例（実装には開始/停止状態、期限超過、上限、端数処理がある）
let elapsed = elapsedWhenPaused + max(0, now.timeIntervalSince(runningSince))
let remaining = max(0, countdownLimit - elapsed)
```

- `DiscussionTimerState`: 時間の計算・開始・一時停止・停止・表示モードの切替を1つの状態で扱う。
- `DiscussionTimerController`: 表示更新を通知、Timerの管理。
- SwiftUI側: Sceneのバックグラウンド移行・復帰を通知する。ViewModelが公開する秒数を表示し、個人設定のモード選択をAppStorageに保存する。
- `RunLoop.main.add(timer, forMode: .common)`: 通常モードだけでなくスクロール等で使うモードでも表示更新しやすくする。

**バックグラウンドでTimerが必ず動き続ける設計ではない。** OSがプロセスを一時停止しても稼働開始時刻と経過時間を保持し、復帰したときに正しい計測値を計算する。強制終了後のタイマー復元や期限到達時の通知・音は未実装。現在はwall clockの `Date` を使うため、端末時刻変更で影響を受けうる。厳密な経過時間にはmonotonic clock等も検討余地がある。

### 依存性の注入（DI: Dependency Injection）

タイマーは現在時刻を外から受け取れる。

```swift
// DiscussionTimerController.swift
init(mode: DiscussionTimerMode = .defaultMode, now: @escaping () -> Date = { Date() }) {
    state = DiscussionTimerState(mode: mode)
    self.now = now
}
```

本番は実際の時刻、テストでは任意の時刻を返す関数を注入する。30秒経つのを実際に待たなくても経過時間をテストできる。参加者登録ViewModelも `UserDefaults` を注入でき、テストでは専用suiteを使うので普段の名簿を変更しない。

Springでのコンストラクタインジェクションに似ている。DIコンテナ（Springのような仕組み）は不要で、引数から依存先を受け取るだけでもDIになる。すべての型をプロトコルに抽象化する必要はない。

### クロージャ、ARC、weak self

タイマーは `onUpdate: ((Int, Bool) -> Void)?` で結果を通知する。クロージャは処理を値として渡す仕組み。`@escaping` は関数の呼び出しが終了した後も利用するクロージャを示す。

```swift
// UnderDiscussionViewController.swift
timerController.onUpdate = { [weak self] seconds, running in
    self?.renderTimer(seconds: seconds, running: running)
}
```

ARC（Automatic Reference Counting）は参照型の所有関係を数えてメモリを管理する。ControllerがTimerControllerを所有し、TimerControllerがクロージャを保存、そのクロージャがControllerを強参照するような構造では循環参照になりうる。`[weak self]` はControllerへの強参照を避け、解放済みなら処理しない形にする。すべてのクロージャに無条件でweakを使うのではなく、所有関係と寿命を考えて判断する。

関連: [DiscussionTimerController.swift](../HyperWerewolfSupporter/Discussion/DiscussionTimerController.swift)、[GameModels.swift](../HyperWerewolfSupporter/Models/GameModels.swift)

## 6. SwiftUI / MVVM: 参加者登録画面

対象コミット: [91e82a4](https://github.com/Mirror-Cocoa/WerewolfAssist/commit/91e82a4ea9c45e0368c1d43269749339d24df76a)

コード:
- [ParticipantRegistrationViewModel.swift](https://github.com/Mirror-Cocoa/WerewolfAssist/blob/91e82a4ea9c45e0368c1d43269749339d24df76a/HyperWerewolfSupporter/ParticipantRegistration/ParticipantRegistrationViewModel.swift)
- [ParticipantRegistrationView.swift](https://github.com/Mirror-Cocoa/WerewolfAssist/blob/91e82a4ea9c45e0368c1d43269749339d24df76a/HyperWerewolfSupporter/ParticipantRegistration/ParticipantRegistrationView.swift)
- [PersonListViewController.swift](https://github.com/Mirror-Cocoa/WerewolfAssist/blob/91e82a4ea9c45e0368c1d43269749339d24df76a/HyperWerewolfSupporter/PersonListViewController.swift)

### 命令的UIと宣言的UI

UIKitでは、名簿更新後に `reloadData()` を呼び、セルを描画し、本人指定ラベルを設定するという「どのように画面を更新するか」をControllerが指示していた。

SwiftUIでは「今の状態ならどんな見た目になるか」をViewに宣言する。

```swift
// 実装の要点を示す抜粋・簡略化
@ObservedObject var viewModel: ParticipantRegistrationViewModel

var body: some View {
    List {
        ForEach(viewModel.registry.players, id: \.id) { player in
            Text(player.name)
        }
    }
}
```

状態の変化をSwiftUIが検知して必要なUIを更新する。Viewのbodyは何度も評価されうるため、bodyで名簿を保存したり副作用を起こしたりしない。必ずしも全画面が毎回描画されるという意味ではない。

### プロパティラッパーと状態の所有者

| 概念 | 意味 | 今回の利用 |
| --- | --- | --- |
| `ObservableObject` | 変更通知を購読できる参照型 | ParticipantRegistrationViewModel |
| `@Published` | プロパティの変更を通知 | registry / isEditing / editor |
| `@ObservedObject` | 外部が所有するObservableObjectを監視 | SwiftUI側のviewModel |
| `@State` | Viewの同一性・寿命に結び付けられる一時状態 | 入力中の名前、エラー表示 |
| `@Binding` / `$name` | 他の場所が所有する状態への読み書きの接続 | TextFieldへ `$name` を渡す（独自の@Binding宣言はまだ未使用） |
| `@Environment` | View階層から提供される値を取得する | シートの `dismiss` |
| `@StateObject` | SwiftUI側がObservableObjectを所有する場合に利用 | 今回は未使用 |
| `@MainActor` | メインアクターに分離し、UI状態へのアクセスを整理 | ViewModel / SwiftUI View |

所有関係が重要: 今回のViewModelは `PersonListViewController` が生成・所有する。そのためSwiftUI側は `@ObservedObject` を選んだ。SwiftUIが所有する構造へ変えるなら `@StateObject` などを検討する。

`@MainActor` はUI関連状態をメインアクターに隔離するためのSwift Concurrencyの機能であり、すべての非同期処理を自動的に安全にする魔法ではない。現時点で名簿操作は同期処理。async/await・Taskを使った非同期処理は未導入で、今後の通信や重い処理で学ぶ。

### データの流れとViewModelの責務

1. Viewで入力する。名前入力中のテキストは `@State` にのみある。
2. OKでViewModelの `saveName(_:for:)` を呼ぶ。
3. ViewModelがコピーした `PlayerRegistry` に追加/編集を依頼する。空欄・重複の検証はModelに任せる。
4. 保存処理が成功したら公開状態を更新する。
5. `@Published` を通じてViewが更新され、成功時に入力シートを閉じる。

```swift
// ParticipantRegistrationViewModel.swift から抜粋
private func commit(_ updated: PlayerRegistry) -> Bool {
    guard updated.save(to: defaults) else { return false }
    registry = updated
    return true
}
```

ポイントは、Viewから直接UserDefaultsを書き換えないこと、ViewModelに同じ名前検証を重複実装しないこと、保存に渡した更新候補だけを公開状態にすること。なお現在のsaveの真偽はJSONエンコードとUserDefaultsへの設定を表すもので、ディスクへの同期的な確定・永続性を厳密に保証するものではない。

`ParticipantNameRequest: Identifiable, Equatable` は追加と編集をenumで表現する。編集対象はUUIDを持つため、選択してからリストの行番号に依存しない。`.sheet(item: $viewModel.editor)` はリクエストの有無に基づいて表示する。画面状態が「シートを出すか」だけのBoolと、別の編集IDに分散しにくい。

### UIKitとSwiftUIの共存（段階的移行）

`UIHostingController(rootView:)` でSwiftUIのViewをUIKitのViewControllerとして扱う。既存の `PersonListViewController` に子Controllerとして追加し、Auto Layoutでsafe area内に配置している。Storyboardの既存segue・UINavigationControllerを維持できる。

UIKitのControllerはタイトル・追加ボタン・編集ボタン、ライフサイクルを担当し、一覧の描画やデータ操作はSwiftUIとViewModelへ移した。戻る・完了の画面遷移も大きく変えず、他の画面はまだUIKit。

iOS 15を最低対応OSとして維持するため、名前入力にはSwiftUIのシートを用い、シート内のナビゲーションには `NavigationView` を使用。iOS 16以降の `NavigationStack` を前提とした全面的なナビゲーション移行、iOS 17以降のObservation（`@Observable`）への移行は今回の対象外。

### ジェスチャーとアクセシビリティ

長押しとタップを `LongPressGesture(...).exclusively(before: TapGesture())` で排他的に扱い、本人登録と名前編集が同時に発生しないようにした。`accessibilityAction` にも本人指定と編集を設定している。

アクセシビリティAPIを使っただけでVoiceOverや全端末・文字サイズでの使用性が完全に保証されるわけではない。別途実機で確認する。

## 7. iOSのライフサイクル・開発環境

- **AppDelegate / SceneDelegate / UIScene**: アプリ全体のイベントと、画面・ウィンドウのライフサイクルを分けて扱う。新しいSDKで起動時にSceneの採用が必要になったため、`AppDelegate.swift` にSceneDelegateを追加し、Info.plistにScene Manifestを設定した。
- **Info.plist**: アプリの構成・動作に必要なメタデータ。現時点ではライトモード固定（`UIUserInterfaceStyle = Light`）。ハードコードされた明色背景とOSの動的色が混ざり、文字が読みにくくなる問題への暫定的な対応であり、正式なダークモード対応ではない。
- **Deployment Target**: サポート対象の最低iOSバージョン。12.0から15.0に変更した。新しいSDKを使うことと、最低OSを最新にすることは別の判断。
- **Swiftのバージョン**: プロジェクトのSwift言語モードは5.0。Xcode付属コンパイラのバージョンと `SWIFT_VERSION`（言語モード）は別。Swift 6言語モードへ移行済みという意味ではない。
- **Storyboard / Segue**: UIと遷移をXcodeで定義する仕組み。初期配置の「次へ」の修正では、ボタンのActionから `performSegue` を一度だけ呼ぶ形に整理した。Storyboardは段階移行の間は残す。

関連: [AppDelegate.swift](../HyperWerewolfSupporter/AppDelegate.swift)、[Info.plist](../HyperWerewolfSupporter/Info.plist)

## 8. テストと安全なモダナイゼーション

### テストの分け方

| テスト | 何を確認するか | このプロジェクトでの例 |
| --- | --- | --- |
| モデル / コンポーネント | ゲームルール、状態遷移・時間計算、保存データ | `Tests/GameSessionSmokeTests.swift` |
| ViewModel | 名簿の追加・更新・削除、本人指定、状態通知、入力拒否、保存 | `Tests/ParticipantRegistrationSmokeTests.swift`（PR #52） |
| UI / 実機回帰 | 画面遷移、ジェスチャー、端末サイズ、キーボード、再起動 | 個別ドキュメントのチェックリスト |

従来は `@main` 付きの実行ファイルとpreconditionを使ったスモークテストだった。今回は `HyperWerewolfSupporterTests` ターゲットに33個のXCTestメソッドを追加し、共有SchemeのTest Actionから⌘Uで実行できる構成にした。従来のスモークテストは独立したCLIチェックとして残す。XCUITest、Swift Testing、CIは未導入であり、実行環境側の動作確認も必要。

モデルの依存をUIKitから切り離すことで、画面を操作しなくてもルールを検証できる。一方、実機のUI操作・レイアウト・ライフサイクルはコンパイルやモデルテストだけでは保証できない。両方が必要。

標準テスト: [XCTestの実行手順](xctest.md)。旧スモークテストのコマンド: [game-state-migration.md](game-state-migration.md)、[参加者登録の確認手順（PR #52時点）](https://github.com/Mirror-Cocoa/WerewolfAssist/blob/91e82a4ea9c45e0368c1d43269749339d24df76a/docs/participant-registration-swiftui.md)。Xcodeがない環境の静的検証をビルドや自動テストの成功と混同しない。

### 段階的移行（Incremental Migration）

既存のゲームルールを保ったまま小さな単位ごとに変更する。機能追加・デザイン刷新・ライブラリ全面更新を同時に実施すると、何が不具合の原因か特定しにくい。

今回の流れ:
1. UUID・GameSession・名簿永続化を整理。
2. SDK対応、タイマー改善、ライトモード固定。
3. 議論画面の描画・時間計算・入力を分離。
4. 参加者登録画面をSwiftUI/MVVMへ移行。
5. タイトル画面をSwiftUIへ移行し、型付きルートで既存のsegueを実行する。
6. 初期配置をSwiftUI/MVVMへ移行し、選択状態から座席と開始可否を導出する。
7. 議論画面をSwiftUI/MVVMへ移行し、既存の入力・描画用データ・タイマー処理を再利用する（本更新の対象）。
8. ナビゲーション全体の移行は後続の候補。

Gitでは作業ブランチ → PR → 動作確認 → modernizationへ取り込む。これにより変更単位を追跡し、原因切り分け・レビュー・必要に応じた差し戻しをしやすくする。

## 9. 転職・面接向けメモ

単に「MVVMを使った」「SwiftUIを使った」と言うより、**問題 → 判断 → 実装 → 確認 → 残課題**で話すと、自分で設計意図を理解したことが伝わる。以下は練習用の要点であり、実装支援を利用した事実や検証範囲も説明できるようにする。

| 想定質問 | 説明の軸 |
| --- | --- |
| なぜSwiftUIに移行した？ | 状態に基づく宣言的UIを取り入れ、既存UIKitと共存して段階的に移行した。Modelを先に分離した。 |
| MVCとMVVMは何が違う？ | UI状態を誰が持ち、どのようにViewへ伝えるか。今回のObservableObjectと@Publishedの実例で説明。 |
| なぜUUIDを使った？ | 名前・座席順・表示と人物の識別子を分離し、COや占い結果の参照を安定させた。 |
| structとclassの選択理由は？ | 名簿や表示データは値、対戦セッションは一つの参照を共有。 |
| タイマーがバックグラウンドで正しい理由は？ | Timerの発火回数ではなくdeadlineから残り時間を計算。ただしプロセス停止中の常時実行・強制終了からの復元は未対応。 |
| DIは何に役立った？ | 時刻や保存先を外から渡して、待機不要・安全なテストができる。 |
| どこでルールを検証する？ | Modelで不変条件を維持。UIでの入力制御に頼らず、無効な更新では状態を変えない。 |
| 改修による影響をどう確認した？ | モデル・ViewModelのテスト、StoryBoard/ビルド設定の静的確認、実機の回帰テスト。実行したものと未実行のものを区別する。 |
| AIとどのように開発した？ | AIを実装支援に使い、仕様や設計の方向性を決め、差分を確認し実機検証。採用した概念の意味・トレードオフを理解して説明する。 |

### 復習課題（自分の言葉で説明してみよう）

- 長押しで自分を指定したとき、UUID・ViewModel・Model・Viewの順にどんな変化が起きるか。
- 名前変更時に `@Published` を外したら、何が起こりうるか。
- Viewが `@StateObject` で別のViewModelを作ったら、UIKit側が所有するインスタンスとどう異なるか。
- 吊りの選択後にキャンセルしたとき、どの変数が未更新でなければならないか。
- タイマーのテストで30秒待つ必要がない理由を説明する。
- UserDefaultsにゲーム履歴を大量に保存する方式の利点と欠点は何か。

## 10. 今後の学習・設計判断（未実装）

| 次の候補 | 学ぶ概念 | 判断を保留している理由 |
| --- | --- | --- |
| Time Travel（[#50](https://github.com/Mirror-Cocoa/WerewolfAssist/issues/50)） | 時点整合性、履歴データからの読み取り射影 | 現在、過去日付を選んでも完全な過去盤面にはならない。COに日付がなく、仕様検討が必要 |
| テスト基盤の拡張 | XCUITest / CI / テストカバレッジ | XCTestのユニットテストは追加済み。UI操作の自動検証やCIは別途導入する |
| Swift 6言語モード | Sendable、Actor isolation、Strict Concurrency | 現在のSwift 5言語モードを維持。まとめて変更しない |
| 対戦履歴・保存方式 | 永続化、DB、スキーマの移行 | 現在の仕様は対戦中のみメモリ |

このリストは予定であり、実装済みの技術として扱わない。

## 11. このノートの更新テンプレート

新しい技術や設計判断を採用したときは、該当セクションを更新するか、以下の形式で追記する。

- 日付・対象PR/コミット:
- 解決した課題:
- 採用した設計・概念（一般的な意味）:
- このアプリでの具体的な使い方（ファイル・メソッド・短いコード）:
- 採用理由・代替案・トレードオフ:
- テスト結果と未確認事項:
- 自分の言葉で説明するためのポイント:

ドキュメントとコードを同時に更新することで、後から実装意図を追えるようにする。


## 12. タイトル画面のルーティング

更新日: 2026-12-24。タイトル画面のSwiftUI移行PRで追加。既存のタイトル文字、参加者モード開始、参加者管理の機能を維持し、表示のコントラスト・レイアウトを調整した。

関連: [TitleView.swift](../HyperWerewolfSupporter/Title/TitleView.swift)、[TitleRoute.swift](../HyperWerewolfSupporter/Title/TitleRoute.swift)、[DefaultViewController.swift](../HyperWerewolfSupporter/DefaultViewController.swift)、[回帰確認手順](title-swiftui.md)

### Navigation（画面遷移）と Routing（遷移の意図）

`UINavigationController` は画面のスタックを管理する。画面をpushすると先頭に積み、popすると一つ前へ戻る。今回もUIKitがスタックの所有者で、SwiftUIはその内部のViewとして動作する。メニューの「参加者モードを開始」「参加者を管理」から直接UIKitの遷移を実行せず、`TitleRoute` の選択をクロージャで通知する。

```mermaid
flowchart TD
    T["TitleView（SwiftUI）"] -->|"onSelect(TitleRoute)"| R["DefaultViewController"]
    R -->|"performSegue（識別子）"| N["UINavigationController"]
    N -->|"startParticipantMode"| G["初期配置画面（UIKit）"]
    N -->|"manageParticipants"| P["参加者管理画面（SwiftUI）"]
    G -->|"キャンセル / 終了後に戻る"| T
    P -->|"戻る"| T
```

```swift
// TitleRoute.swift
enum TitleRoute: String, CaseIterable, Hashable {
    case startGame
    case manageParticipants

    var segueIdentifier: String {
        switch self {
        case .startGame: return "startParticipantMode"
        case .manageParticipants: return "manageParticipants"
        }
    }
    // 実際の実装には buttonTitle もある。
}
```

遷移の選択肢をenumで表すると、ViewがStoryboardの文字列を直接知る必要がない。 `switch` を網羅的に書くことができ、新しいcaseを追加したときに対応漏れを検知しやすい。ただしStoryboard側の識別子は依然として文字列であり、型付きルートだけで接続ミスをコンパイル時に保証できるわけではない。静的なStoryboard照合と実機遷移テストを併用する。

`CaseIterable` は全caseを `allCases` として取得する仕組み。 `ForEach(TitleRoute.allCases, id: \.self)` と組み合わせれば、2つのボタンを一つの宣言で生成できる。Hashableはここでの識別子に必要であり、人物のIDには従来どおりUUIDを用いる。

### Coordinatorパターンと過剰設計の回避

Coordinatorは、画面の生成・遷移・戻り方などを画面の表示ロジックから切り離し、専用のオブジェクトに担当させる設計手法。ナビゲーション経路が増えたり、複数の画面から同じフローを開始したりする場合に有効。

現時点では、タイトルから2つの画面へ遷移するだけなので、UIKitとの橋渡しをする `DefaultViewController` に遷移処理を集約する。専用Coordinatorやタイトル専用ViewModelは追加しない。画面が複雑化して必要になった段階で検討する。

この判断もSRPやKISS（Keep It Simple）/ YAGNI（You Aren't Gonna Need It）の考え方。あらゆる画面にMVVMやCoordinatorを機械的に適用すると、かえってファイル数・依存・学習コストが増える。設計パターンを使うことではなく、問題を解消することが目的。

### コールバック、ビューの合成、適応的レイアウト

- `onSelect: (TitleRoute) -> Void` はSwiftUI側が選択を通知するコールバック。UIKitの具体的な型やsegueの実行をViewから隠す。呼び出し元のクロージャでは `[weak self]` を使う。
- `VStack` と `ForEach` でコンテンツを合成する。 `ButtonStyle` はボタンの表示・押下フィードバックを一か所で定義し、2つのボタンで使い回す。
- `GeometryReader` と `ScrollView` で、利用可能な表示領域を基準に中央寄せする。大きな文字サイズや小さな横向き画面では、無理に文字やタップ領域を縮めずスクロールできるようにする。 `Font.custom(..., relativeTo: .largeTitle)` で既存フォントを動的な文字サイズに対応させる意図を示す。
- 画面の見た目は以前の水色・紫系・既存フォントを継承する。押せる操作はそのまま、文字コントラストとタップ領域を改善する。全体のデザイン刷新・画像追加は別途。
- `isNavigating` と現在のNavigation Controllerの先頭画面の確認により、遷移中の2重pushを防ぐ。タイトルに復帰する `viewDidAppear` でロックを解除する。これはUIのライフサイクルで範囲を区切ったガードで、すべての画面に共通の並行処理制御ではない。

### 学習ポイント・残課題

- なぜタイトル画面にViewModelを作らなかったか説明できるようにする。
- SwiftUIが `UINavigationController` に直接依存せず、ルートを通知する仕組みを説明する。
- ルートの型チェックが防げるバグと、Storyboard実体・UIテストでしか発見できないバグを区別する。
- 最低iOS15を維持するため、アプリ全体のNavigationStackへの移行は未実施。UIKitとSwiftUIが混在している間は既存のナビゲーションスタックを維持する。
- 追加したTitleRouteスモークテストはルートと表示名の対応を確認するもの。実際の遷移・連打・終了後の再開始は実機で確認する。


## 13. 初期配置と派生状態

更新日: 2026-12-24。初期配置画面のSwiftUI/MVVM移行PRで追加。

関連: [PlayerSetupViewModel.swift](../HyperWerewolfSupporter/PlayerSetup/PlayerSetupViewModel.swift)、[PlayerSetupView.swift](../HyperWerewolfSupporter/PlayerSetup/PlayerSetupView.swift)、[InitialisePlayerPositionViewController.swift](../HyperWerewolfSupporter/InitialisePlayerPositionViewController.swift)、[TableDrawUtil.swift](../HyperWerewolfSupporter/TableDrawUtil.swift)、[回帰確認手順](player-setup-swiftui.md)

### Derived State（派生状態）と Single Source of Truth

旧初期配置画面は、選択済み参加者ID、座席のUILabel、UITableViewのチェックマーク、ナビゲーションボタンの有効/無効を別々に更新していた。画面の各部品に同じ情報を複製して管理すると、更新漏れが起こりやすい。

新しいViewModelは `@Published private(set) var state: PlayerSetupState` を持ち、名簿・人数・選択順・開始済みを一つの値として変更する。座席の名前・チェックマーク・「次へ」の押下可否はその値から導出し、別の正本にしない。

例として、「指定人数を選んだか」などの条件を `canStart` の計算プロパティにする。

```swift
// 概念を示す簡略例（実際は人数範囲・本人ID・重複・存在も確認）
var canStart: Bool {
    guard let count = seatCount else { return false }
    return !hasStarted && selectedPlayerIDs.count == count
}
```

この場合、参加者の選択・解除ごとに `canStart = true` などと手動更新する必要がない。規則が変わっても計算の入口が一つで、同期漏れを抑えられる。

```mermaid
flowchart TD
    Tap["参加者を選択・解除"] --> VM["PlayerSetupViewModel"]
    VM --> State["更新した PlayerSetupState"]
    State --> Seats["seatNames：座席の表示"]
    State --> List["selectedPlayerIDs：チェックマーク"]
    State --> CanStart["canStart：次へボタン"]
    State --> Count["選択人数表示"]
```

`hasStarted` はセッション生成を一度に制限するための実際の状態なので保持する。何でも計算で作るのではなく、操作の結果として保存すべき事実と、事実から導出できる値を区別する。

### Combineの購読とUIKit / SwiftUIの同期

SwiftUI側は `@ObservedObject` でViewModelを監視するが、既存のナビゲーションバーはUIKitが所有している。UIKitの「次へ」も同じ状態に同期できるよう、CombineのPublisherを購読する。

```swift
// InitialisePlayerPositionViewController.swift
stateSubscription = viewModel.$state.sink { [weak self] state in
    self?.nextButton.isEnabled = state.canStart
}
```

- Publisher: 値の変更を流す。
- Subscriber: 流れてきた値を受け取る。ここでは `sink`。
- `AnyCancellable`: 購読の寿命を管理する。Controllerが所有し、解放時に購読も終了する。
- `@Published` の通知は値が保存される前に発生するので、クロージャ内ではViewModelを再読込せず、引数として受け取った新しいstateを使う。
- ViewModelはメインアクターに隔離しているので、本実装の状態変更と購読もメイン側で行う。

これはリアクティブな状態管理の一例。SwiftUIとUIKitの混在期間でも、手作業の `reloadData()` やラベルの更新処理を増やさずに共通の状態を反映できる。Combineを使っていても、ここではバックグラウンドスレッドへの処理移行や非同期通信を行っているわけではない。

### 座席の同一性・座標系・レイアウト

人物一覧のIDにはUUIDを利用する。一方、机の各座席は「何番目の席か」が同一性なので、座席のViewには固定スロットのインデックスを使う。座席から人物を入れ替えても座席そのもののIDは変わらない。

`GeometryReader` はViewに割り当てられたローカルの表示サイズを取得する。使える領域内に4:3の長方形を配置し、そのCGRectを `TableDrawUtil.seatFrames` に渡す。`ZStack` の中に机と座席を重ね、座席の中心座標 `midX / midY` を指定する。`frame(width:height:)` はサイズ、`position(x:y:)` は親の座標系での中心位置。

従来の座標計算のimportだけFoundationへ変え、4〜16人の相対的な配置・順序は変更していない。旧UIKitはAuto Layoutで確保された領域から座標変換を行い、新SwiftUIは盤面View内の同じローカル座標系で計算・描画する。ピクセル位置を完全に引き継ぐのではなく、同じ座席番号と相対配置を異なる画面サイズに適用する。

座席では省略名、一覧ではフルネームを表示する。見かけが同じ省略名でも人物の識別はUUIDで行い、座席のVoiceOver用ラベルには元の名前を渡す。実機で文字の視認性と読み上げも確認する。

横長の画面は左右2ペイン、縦長・狭い幅は上下に配置する。画面サイズに応じて構造を変更することも適応的レイアウトの一つ。

### ナビゲーションと状態の受け渡し

`PlayerSetupViewModel.startSession()` は既存 `GameSession` の生成条件を満たす場合だけ インスタンスを返す。発火元のControllerはStoryboardの `underDiscussion` segueの `sender` にこの参照を渡し、`prepare(for:sender:)` で議論画面に設定する。ViewModelはゲーム開始可否とセッション生成までを担当し、画面遷移そのものを実行しない。

`hasStarted` により一度だけ生成する。初期配置を終わらせて新規対戦する場合は、新しい初期配置画面・ViewModel・GameSessionを生成する。画面同士でUILabelや選択一覧のコピーを同期する必要はない。

今回もiOS 15の入力ダイアログとUIKitのナビゲーションバーは維持する。すべての画面を同じ時点で完全なSwiftUIに置き換えることが目的ではない。初期配置の状態処理を切り離せば、後で入力UIやナビゲーション方式だけを変更できる。

### 復習ポイント

- 「次へ」の有効/無効を派生状態とする利点を説明する。
- 選択解除で後ろの座席が詰まっても、名簿のUUIDや名前を変えなくてよい理由を説明する。
- `@Published` の通知時点と発行された新しい値の利用を説明する。
- `ForEach` で座席にはスロット番号、人物にはUUIDを使う違いを説明する。
- 4人〜16人の座席形状と境界を確認する単体テストと、端末上のレイアウトやsegueを確認する実機テストは別であることを説明する。


## 14. 議論画面の宣言的描画とジェスチャー

更新日: 2026-12-24。議論画面移行PR。既存のゲームルール、4〜16人の配置、15日分の結果表、日付操作とタイマーを変更せずにUIを置き換える。

関連: [DiscussionViewModel.swift](../HyperWerewolfSupporter/Discussion/DiscussionViewModel.swift)、[DiscussionView.swift](../HyperWerewolfSupporter/Discussion/DiscussionView.swift)、[DiscussionRenderers.swift](../HyperWerewolfSupporter/Discussion/DiscussionRenderers.swift)、[DiscussionViewLayout.swift](../HyperWerewolfSupporter/Discussion/DiscussionViewLayout.swift)、[確認手順](discussion-swiftui.md)

### ViewModelは新しいゲームエンジンではない

`DiscussionViewModel` は `GameSession` を唯一の対戦データとして参照し、`DiscussionRoleInput` / `DiscussionDayInput` / `DiscussionTimerController` に処理を委譲する。既存のルールをViewModelへコピーしない。表示スナップショットは操作が成功した場合に再生成し、Viewは `@ObservedObject` で監視する。

```mermaid
flowchart LR
    View["SwiftUI View"] -->|"タップ・ドロップ・確定"| VM["DiscussionViewModel"]
    VM --> Input["既存の入力ルール"]
    Input --> Session["GameSession"]
    Session --> Projection["DiscussionPresentation"]
    Projection --> VM
    VM -->|"@Published"| View
```

入力規則と画面を分離済みだったからこそ、UIKitからSwiftUIへUIを置き換えても、`GameModels.swift` を変更せずに済んだ。これは依存を小さくすることの実例。ControllerはUIHostingController、Sceneの通知と終了遷移に限定する。

### Gestureと座標系、ヒットテスト

`DragGesture` と `TapGesture` は `exclusively(before:)` で排他的に認識する。ドラッグ中の表示は `@GestureState` で保持し、中断や終了時に自動で初期値へ戻す。CO・霊能結果はタップ、占い結果はCO済みの本人から対象へのドラッグ。リリース位置が有効な座席であり、既存ルールを通過した場合だけ記録する。

座標を `coordinateSpace(name: "discussionBoard")` に統一すると、ドラッグ中の指の位置と座席CGRectを同じ基準で比較できる。 `DiscussionBoardLayout.playerID(at:)` が位置をUUIDに変換する。画面の座標計算とルールを結合しない。

### Projectionと結合セル、Equatable

`DiscussionGridProjection` は結果表のスナップショットを、列番号・結合幅（span）・表示文字列からなる行へ変換する。日付行と吊り行は2列結合。結果表は `ScrollView` で縦横にスクロールする。UIと独立した値なので31論理列などを個別に確認できる。 `Equatable` と `.equatable()` により、タイマーだけが更新された場合に結果表のデータが同じなら不要なView更新を抑えられる。性能向上の程度は実測していない。

### 一時的な入力状態とシート

吊り・噛みの2段階は1つのシートとして表示する。入力途中のPicker選択はViewの `@State`、次の段階・候補一覧はViewModel、吊りの仮選択と確定ルールは既存の `DiscussionDayInput` が担当。 `.id(picker.selectingKilled)` によって段階切り替え時にPickerの選択状態をリセットする。キャンセルや無効な選択の場合は既存ルールに従い、対戦データを変更しない。

### 実装上の判断と未確認事項

- iOS15互換を維持し、メニュー式PickerとNavigationViewを使用。見た目は従来のホイール式と異なる。
- 色と省略名の方針は維持、文字・操作状態のコントラストを調整。タイマー・日付のUIはSF SymbolsとSwiftUIのStepperを使用。
- Time Travel（#50）、ゲーム履歴保存、ナビゲーション全体の移行は対象外。過去日付を選んでも現時点の盤面を表示する既存仕様を維持。
- 自動テスト・Xcodeビルド・実機のドラッグ操作および小型端末のUIはMacで確認する。特にVoiceOverでのドラッグ操作、文字サイズ、広い結果表の操作性は別途検証が必要。

### 面接用の復習

- UIKitの描画を捨てても既存のModelやInputを使い続けられた理由は？
- `@State` / `@GestureState` / `@Published` をどう使い分けた？
- 画面の座標変換とゲームの永続的な人物IDをどう切り分けた？
- なぜ吊り対象の選択時点でゲーム状態を変更しない？


## 15. XCTestと自動テスト基盤

更新日: 2026-12-24。XCTest導入PR。関連: [テスト実行・構成](xctest.md)、[HyperWerewolfSupporterTests](../HyperWerewolfSupporterTests)。

### スモークテストとユニットテスト

スモークテストの名前は、電子機器に通電して煙が出ないか確かめる試験に由来するとされる。ソフトウェアでは、ビルドや変更のあとに主要機能が致命的に壊れていないかを素早く調べるテスト。ユニットテストは、モデルやメソッドなど小さな単位の振る舞いを検証する。両者は排他的な分類ではない。

以前は `swiftc` で `Tests/…SmokeTests.swift` とアプリの一部を実行ファイルへまとめ、`precondition` で確認していた。失敗するとプロセスが停止するため、どのシナリオが失敗したのか分かるよう、XCTestの独立したテストメソッドを用意した。

| JUnitとの対応（概念） | XCTest |
| --- | --- |
| テストクラス | XCTestCaseを継承 |
| テストメソッド | `test` から始まるメソッド（今回の形式） |
| assertEquals | XCTAssertEqual |
| assertTrue / assertFalse | XCTAssertTrue / XCTAssertFalse |
| assertNull / assertNotNull | XCTAssertNil / XCTAssertNotNil |
| BeforeEach / AfterEach | setUp / tearDown（今回はfixtureとdeferを主に使用） |
| テストランナーと失敗レポート | Xcode Test Navigator / xcodebuild test |

### テストターゲットとテスト対象の分離

アプリをテスト対象として別の `HyperWerewolfSupporterTests.xctest` バンドルを作る。共有SchemeのDebug Test Actionでテストを実行する。アプリ本体へのテストファイルの追加は行わず、Test Targetはテスト時にビルドするよう指定する。アプリの `ENABLE_TESTABILITY` と `@testable import HyperWerewolfSupporter` によって内部（internal）型へアクセスするため、テストのためにModelをpublicに変更する必要がない。

アプリをホストにする方式のため、シミュレータ上でアプリが起動することはある。ただしUIをタップして操作するXCUITestではなく、テストコードからModel/ViewModelのメソッドを直接呼ぶ。端末のUIやジェスチャーの検証は引き続き人間による回帰テストが必要。

### Given / When / Then と独立したfixture

```swift
func testNameValidationAndStableIdentity() throws {
    // Given: テスト専用の名簿を用意
    var registry = try TestFixtures.registry(names: ["A", "B"])
    let first = try XCTUnwrap(registry.players.first).id
    // When: 名前を変更
    XCTAssertTrue(registry.rename(id: first, name: " 自分 "))
    // Then: UUIDを維持したまま名前が変わる
    XCTAssertEqual(registry.player(id: first)?.name, "自分")
}
```

実際には追加条件も検証する。Arrange / Act / Assert（準備・実行・検証）とも呼ばれる。fixtureはテスト用の前提データを作る仕組み。各テストが別のGameSessionやUserDefaultsのsuiteを持つので、実行順に依存しにくい。 `XCTUnwrap` は期待したOptionalがnilなら現在のテストを失敗させ、強制アンラップによるクラッシュを避ける。

タイマーには以前から注入可能な `now` を使い、時間を進めるために実際に30秒待たなくてよい。名簿保存には `UUID` で名前を作った専用UserDefaultsを渡し、`defer` で削除する。 `@MainActor` のViewModelへは非同期テスト内の `MainActor.run` でアクセスする。この形はアプリ側がメインアクターに隔離しているという契約を守るためで、処理をわざとバックグラウンド化する目的ではない。

### カバレッジの意味と残課題

33個のテストメソッドの追加は、コードカバレッジ100%やすべてのバグを発見できることを意味しない。結果表の射影やドロップ座標の判定はテスト対象だが、実際のSwiftUIジェスチャー、レイアウト、Scene復帰は別途実機で確認する。旧CLIスモークテストは削除せず、両者は当面共存する。将来、CI・XCUITestを導入した段階で共通する検証を整理する。

このPRでXcodeのプロジェクトとSchemeを静的に確認したが、Swift/Xcodeがない実装環境ではビルドとXCTestの実行は未確認。テストの実行結果はMacで確認してから記録する。

### 復習

- JUnitとXCTestの対応を説明できるか。
- なぜ実際の名簿保存先ではなく独立したsuiteを使うか。
- 現在時刻を注入するとどんなテストが安定するか。
- XCTestでルールが通っても、実際の画面でドラッグできる保証にはならない理由は？


## 16. NavigationStackと状態駆動の画面遷移

### 宣言的なナビゲーション、Router / Coordinator

UIKitでは `performSegue` や `pushViewController` で画面を命令的に積み重ねる。SwiftUIのNavigationStackは、`path` に入っている型付きの値をもとに画面を構成する。今回の `AppNavigationModel` はアプリ全体の経路を管理する小さなRouter（Coordinatorの役割）であり、各ViewModelのビジネスロジックと分離した。

- `TitleRoute` はユーザーの選択、`AppRoute` は実際の画面を示す。
- `AppNavigationState` は状態機械（State Machine）として、タイトル・参加者管理・初期配置・議論を表す。議論のcaseは同じGameSessionの参照を伴う。必要なデータをassociated valueにすることで、議論中なのにセッションがない状態を構造上防ぐ。
- SwiftUIに渡すpathは状態から計算する（Derived State）。画面パスと対戦参照を別々の変数に格納すると不整合が起きうるので、一つの状態として公開する。
- 開始ボタンを二重に押す、別の画面から対戦を開始するなどの不正な状態遷移はguardで拒否する。終了時はタイトル状態に戻す。

### @StateObject とライフサイクル

過去の段階ではUIKitがViewModelの所有者だった。今回は各画面のScreenが `@StateObject` でインスタンスを所有し、コンテンツViewは `@ObservedObject` で借りる。SwiftUIがViewの値を再生成しても同じ画面階層の同一性が続く限りモデルを維持できる。終了・画面の削除で対戦用のモデルを手放す。

`@Environment(\.scenePhase)` を使うと特定の画面のSceneの状態（active / inactive / background）を読める。描画更新が必要なのは画面が表示され、Sceneがactiveのときだけ。タイマーの期限計算そのものは既存ロジックで管理する。

### Build Settings の継承

PROJECTに最低OSを設定し、アプリターゲット・テストターゲットの重複設定を消す。設定の正本を一元化すると、アプリだけ16.0、テストだけ15.0という不一致を防ぎやすい。これはDRYをコード以外の構成管理にも適用した例。DebugとRelease双方の設定を確認する。

### テスト・復習

- 画面遷移をモデルのテストとして6件追加。実際の表示・シート・ジェスチャー・ライフサイクルは実機確認が必要。
- なぜGameSessionをルートのassociated valueに持たせると不整合を防げる？
- なぜ各ViewModelからNavigationStackを直接操作しない？
- `@StateObject` と `@ObservedObject` の所有関係は？
- iOS16対応のためNavigationStackを採用したが、iOS17以降限定のObservationは今回導入しない。

実装・回帰確認: [navigation-swiftui.md](navigation-swiftui.md)


## 17. CI（Continuous Integration）と GitHub Actions

### なぜ CI を導入するのか

テストコードがあっても、誰かが実行し忘れると不具合を取り込む可能性がある。CI は変更を統合する前後に自動でビルド・テストし、その結果を PR に表示する仕組み。今回は PR の変更内容と modernization に反映された内容を検証する。

### Pipeline / Workflow / Job / Step

Workflow は YAML で定義した自動処理。イベントに応じて Job が開始され、Runner（実行環境）内で Step が順に動く。

- `on`: PR作成・更新・レビュー準備完了、modernization への push をトリガーにする。
- `runs-on: macos-26`: Mac 上でしか実行できない Xcode / iOS Simulator のための GitHub ホストランナーを選ぶ。
- `steps`: コード取得、環境確認、実行先選択、XCTest、結果保存。
- `xcodebuild test`: 共有 Scheme のアプリをビルドし、テストターゲットを実行する。ローカルの ⌘U に相当する。
- **Artifact**: CI 実行後も参照できるログ・成果物。今回のテスト結果や xcresult を保存する。

### 再現可能性とセキュリティ

第三者 Action は公式リリースのコミット SHA で固定し、トークン権限は最小の読み取り権限にする。シミュレータの機種名・OS バージョンはイメージ更新で変わるため、Xcode と simctl の一覧を照合して動的に選ぶ。ランナーの既定 Xcode はパッチ更新されうるのでバージョンをログに出す。

テスト結果を tee でログに残すとき、pipefail を使わないと最後の tee が成功したことで xcodebuild の失敗を見逃す可能性がある。CI では失敗がジョブに伝播することが重要。タイムアウト・並行実行の取り消しも、CI の運用負荷を抑えるための仕組みである。

### CI と CD の違い、および残る確認

CI は検証の自動化。CD（Continuous Delivery / Deployment）は配布やデプロイを自動化する考え方。今回は CI だけを導入する。TestFlight や App Store への自動配布は署名・審査・配布条件を整えてから検討する。

CI は実機画面の視認性やジェスチャーを検証するものではない。既存39件の XCTest とシミュレータのビルドに加え、UI変更時は実機で確認する。CI初回成功の確認後に必要ならブランチ保護（Required status checks）を検討する。

### 復習

- 「テストコードがある」と「CI がある」はどう違う？
- なぜテスト結果とログを保存する？
- なぜ公開リポジトリの PR には Secrets や Apple 署名情報を入れない？
- CI が成功しても実機確認が必要になるのはなぜ？

詳しい実行・確認手順: [GitHub Actions](github-actions.md)


## 18. XCUITest と UI スモークテスト

### ユニットテストとの違い

XCTest は Apple のテストフレームワーク。XCUITest（XCTest の UI テスト API）はアプリ本体とは別のテストランナーから `XCUIApplication` を起動し、`XCUIElement` をタップしたり入力したりして検証する。Model/ViewModel を直接呼ぶユニットテストがルールの正しさを検証する一方、UI テストは画面・状態・遷移が実際につながることを検証する。Selenium に近い考え方だが、iOS ではアクセシビリティツリーから操作対象を見つける。

- **Smoke Test**: 重要な経路が動くかを少数のテストで確かめる。登録 → 本人指定 → 初期配置 → 議論 → 終了の正常系と、空の名簿で開始できない異常系を採用した。
- **Accessibility Identifier**: OS・表示文言・座標の変更に影響されにくい識別子。読み上げ内容（label / value）とは別。参加者行は UUID を含む識別子で見つけ、テストで入力した名前で絞り込む。
- **条件待ち / Flaky Test**: 固定秒数の sleep ではなく、要素の存在・操作可否・表示状態が期待を満たすのを待つ。環境の速度による偶発的な失敗を抑える。
- **Dependency Injection（依存性の注入）**: 既存 ViewModel に注入できる UserDefaults を AppRootView から画面へ渡す。Debug で `--ui-testing` が指定された場合だけテスト専用 suite を初期化し、通常の名簿には触れない。名簿登録・本人指定・配置選択のテストは実画面を操作する。議論画面のテストでは、Debug専用フィクスチャの正規の Model/ViewModel API による名簿と配置の準備だけを許し、対戦開始や検証対象のCOなどは実画面で操作する。
- **Test Isolation**: UI テストを機能別に分割し、独立したアプリ起動から始め、専用名簿を毎回指定の初期状態にする。空の名簿から確認する登録テストと、準備済みの状態から始める議論テストを分けることで、先行操作の失敗が後続ケースを妨げないようにする。並列テストは既存 CI と同じく無効。実際のデータを消すような初期化は行わない。

### ターゲットと CI

UI テストの product type は `com.apple.product-type.bundle.ui-testing`。アプリにロードされるユニットテストの `TEST_HOST` ではなく、`TEST_TARGET_NAME` に対象アプリを指定する。最低対応 OS は PROJECT の 16.0 を継承する。共有 Scheme の Test Action に追加したので、ローカルの ⌘U と CI の `xcodebuild test` で両方を実行できる。

初回 PR の CI と Mac での実行で実際の画面操作を確認する。画面の見た目、ドラッグ操作、タイマーの厳密な時間計算、実機のバックグラウンド復帰、全役職の入力は今回の UI スモークテストの範囲外。ユニットテストおよび必要な手動テストを併用する。

### 復習

- Selenium の locator と accessibilityIdentifier の対応は？
- ユニットテストと UI テストでは、検出できる不具合はどう違う？
- テスト用の保存先を注入する理由は？
- 固定の sleep ではなく状態を待つ利点は？

実行手順と検証範囲: [ui-tests.md](ui-tests.md)

## 19. COの撤回・履歴保持と動的な結果表

- **論理削除に近い状態管理**: ゲーム中の撤回は誤登録の削除とは違う業務操作であり、COを消さずに無効状態へ移す。過去の結果は推理の根拠なので保持する。実際の入力ミスだけ、確認後に対象役職の宣言履歴と、その判定者が同じ役職で入力した結果を物理削除する。
- **履歴（Audit Trail）**: `RoleCO` にゲーム内日付と有効状態の変更履歴を保持する。同じ参加者UUID・役職の再COは新規行ではなく履歴に追記する。現在の状態は最後に登録された変更で決まる。撤回中は新規判定入力を拒否する。結果の同日訂正は従来どおり上書きであり、すべての操作を保存するイベントソーシングではない。
- **動的なコレクション**: SwiftのArrayはもともと可変長にできる。今回は配列を別の型へ変えるのではなく、固定行番号・固定3人枠を取り除き、登録データから行を生成する。役職ごとのCO人数の上限は廃止するが、1人の有効COは従来どおり2役職までとする。
- **安定した識別子（Stable Identity）**: 役職ヘッダー、参加者UUIDと役職の組、吊り・噛みを異なる行IDにする。行の挿入・削除に伴って番号がずれても、別の行のデータと混同しない。SwiftUIのForEachにも同じIDを渡す。
- **射影（Projection）**: GameSessionを正本にし、DiscussionPresentationが表示用の行を導出する。Viewはその行を描画するだけ。結果表のレイアウトを変更してもゲーム内の判定結果は削除されない。

今回は結果表のCO者行だけを可変長にする。日付列の上限・占い/霊能の標準表示は従来どおり。表示する役職・順序・永続化を設定データから変更する機能は #22/#29、過去日の状態再現（Time Travel）は #50 で扱う。現在の撤回フラグは、選択日を変更しても過去時点の状態に戻らない。

### テスト方針
- Model: 撤回・再CO・誤登録削除の対象範囲、撤回中の判定入力拒否、旧COデータの読み込み。
- ViewModel/Projection: 4人以上・最大16名のCOの行衝突がないこと、撤回履歴・他行・日付入力の分離。
- XCUITest: 座席タップでCOし、長押しで撤回・再CO・削除確認を操作する。実機で長押しと占いドラッグの競合、結果表のスクロールと読みやすさを確認する。

### 復習
- CO撤回と誤登録削除を同じメソッドにしない理由は？
- 行番号と役職・UUIDに基づく識別子は、追加・削除時にどう違う？
- 変更履歴とイベントソーシングはどう違う？

### 座席操作の競合を避ける

CO管理追加直後のCIではモデルの44テストは成功したが、画面のCO登録テストが失敗した。座席に対して複数のジェスチャーを入れ子にする代わりに、1つの入力（最小移動距離0の DragGesture）を観測する設計へ変更した。移動が10pt以上ならドラッグ、小さな移動のまま0.5秒以上なら長押し、それ以外は通常タップとする。当初は指を離した時に管理画面を開いていたが、押下中の設定時間経過時点で開く方式に変更した。移動後に元の位置へ指を戻してもタップとして扱わず、入力中断はGestureStateのリセットで検知する。アクセシビリティ要素の範囲も座席の実サイズに合わせる。

判定規則は DiscussionSeatTouch に分離し、ユニットテストで境界値を確認する。XCUITestでは通常タップ、重複タップ、実際の座席間ドラッグ、長押し、撤回後の判定保持を確認する。修正後のCIで実際の動作を確認する。

### オーバーレイ・インスペクタ（Overlay / Inspector）と状態の引き上げ

CO管理を画面全体のSheetから右側のインスペクタ型ペインへ変更した。横並びのHStackにペインを入れると、残りの領域を再配分して盤面や結果表が縮む。今回は `overlay(alignment: .trailing)` を使い、元のレイアウトとは別のZ軸上に350pt（画面が狭い場合は利用可能幅まで）のパネルを重ねる。背後の表示サイズを変更しないことが目的で、パネル内だけを縦スクロール可能にし、完了ボタンを固定する。

開閉状態は子View固有の状態から親のDiscussionScreenに引き上げ、子にはBindingで渡す（**State Lifting / Single Source of Truth**）。親はペインが開いている間の対戦終了を無効にでき、子は同じ状態から背景入力・アクセシビリティ・表示を制御できる。ゲームデータとタイマーを管理するViewModelにペインのUI状態を混在させない。ペインの開閉で対戦セッションやタイマーは破棄しない。

背景の入力は無効化して誤タップを防ぎ、閉じる契機は完了ボタンに限定する。誤登録削除は引き続き確認Alertを挟む。右からスライドするアニメーションは「視差効果を減らす」設定を尊重する。幅のクランプを単体テスト、開閉と座席位置・操作可否をUIテストで検証する。


### 長押しの即時反応とキャンセル

押下中にペインを開くには、解放時の経過時間判定だけでは足りない。押下ごとのUUIDをキーにSwiftUIの `task(id:)` で非同期に設定時間（標準0.5秒）まで待機し、移動・指の解放・ビューの破棄でタスクをキャンセルする。完了時にも押下IDと移動状態を照合し、長押しを消費済みとしてから表示する。これにより古いタスクの発火、二重表示、長押し後に指を離すことでCO・占い操作が実行される不具合を防ぐ。UIテストでは0.9秒保持してから指を移動し、解放する前に長押しが成立していることを間接的に検証する。


占い操作では白・黒・溶を選択して指を置いた後にドラッグすることがあるため、長押しの待機時間を0.5秒から1秒に延ばした。役職・入力モードによって異なるジェスチャー時間を覚える必要がないよう、全座席で同一のしきい値を採用する。当時は白入力で0.65秒保持してからドラッグし、黒入力のまま1.35秒保持してペインを開くテストを追加した（最終的なしきい値は後述）。ダブルタップは通常タップでのCO・霊能入力との競合を増やすため今回採用しない。


### 単調時計による長押し時間の保証

実機で設定時間を5秒に変更しても約0.5秒でペインが開くという報告があり、CIでも短いCO登録タップが失敗していた。以前はDragGesture.Value.timeとDateの現在時刻を比較して待機時間を求めていたため、イベント時刻と壁時計の基準の違いなどによって残り時間が0になる可能性があった。端末の時計変更にも影響される。

`ContinuousClock` に統一し、押下と解放は同じ時計のInstant、待機はその押下時刻にDurationを加えた期限までsleepする。タスクの完了時にもモデルで期限に達したかを照合するため、待機値が誤って短くなっても早期に成立しない。設定を5秒とした境界値（0.5秒、4.999秒、5秒）をユニットテストで確認する。UIテストの短時間静止・ドラッグ・しきい値以上の長押しも維持する。時計修正後の実機で動作をユーザーが確認したため、標準しきい値を0.5秒に戻した。ユニットテストで499ms/500msと5秒の境界値を検証し、UIテストは0.2秒静止、0.15秒からドラッグ、黒モードで0.9秒長押し後に撤回する。


### レイアウトの設計値と受け入れ条件を区別する

350ptはペインの推奨幅で、操作性を保証するための絶対条件ではない。XCUITestのアクセシビリティコンテナのframeは実際の描画領域と一致しない場合がある。実機で400pt、CIで418ptと判定され、幅だけでUIテストが失敗したため、350ptという固定値のアサーションを廃止する。幅の計算は既存の単体テストで確認し、UIテストは完了ボタンが右側にあり、撤回・再CO・誤登録削除のボタンと説明文が必要に応じてスクロールして画面内に収まること、それぞれの操作が成功することを検証する。既存の背景操作の無効化・開閉後の座席位置・判定保持の検証は残す。

ボタンラベルと履歴・説明文は横幅に応じて折り返し、縦方向の必要な高さを確保する。AXのlabelやframeだけでは描画された文字が完全に読めることを保証できないため、撤回前後の説明文を含むスクリーンショットをテスト結果に添付し、必要に応じて実機でも確認する。


## 20. 適応型レイアウトと固定フッター（UI再設計 Phase 1）

### 既存レイヤーの再利用
iPhoneのInfo.plistでPortraitを先頭に追加し、従来のLandscapeRightは維持。iPadは従来どおり全方向をサポートする。縦長の表示領域では机を上・結果表を下、横長で十分な幅がある領域では机を左・操作と結果表を右に置く。機種名や回転イベントではなく、利用可能なサイズから判定する。Split View等の表示サイズにも同じ設計で対応する。

- **Adaptive Layout**: `DiscussionDashboardLayout` はフッターとSafe Areaを除いた利用可能サイズから、盤面・操作欄・結果表の寸法だけを決定する値型。ViewModel、CO人数、日付、タイマー、役職選択状態を受け取らないため、表示データが変化しても盤面の寸法は変わらない。
- **Single Source of Truth**: `DiscussionBoardLayout` が従来どおり4:3の机、座席と状態表示、ヒットテストを共通の座標で計算する。Gesture、GameSession、判定、撤回、タイマー処理は変更しない。
- **固定フッターと独立したスクロール領域**: 画面本体とRole ToolbarをSafe Area内のVStackで分離する。フッターは画面遷移のTab Barではなく既存の役職入力モードを変更するだけ。役職配列が幅に収まらなければ横にスクロールし、結果表の縦横スクロールに巻き込まれない。 フッターでは絵文字と役職名を組み合わせ、盤面では従来の省スペースな漢字バッジを維持する。表示形式は `DiscussionRoleStyle` で管理し、操作・読み上げ・テスト用識別子と分離する。
- **Progressive Enhancement**: 操作欄は通常3行分を確保するが、極端に低い横長領域や文字サイズで収まらない場合に独立して縦スクロールでき、結果表の最低限の表示領域も残す。COの右ペインは本体とフッター全体に重ねる。将来のBottom Sheet化は #64 で扱う。
- **責務の分離**: 今回はView・レイアウト計算・向きの設定を変更し、設定/役職追加/タイマーモードなどの業務機能は後続PRに分ける。

### テスト
レイアウト寸法の収まり、iPhone/iPad相当の表示サイズでの上下/左右分岐、4〜16席の机の比率・座席/ヒットテストをXCTestで検証する。XCUITestでは縦画面でタイトル→名簿→初期配置→議論へ進み、役職切替・結果表スクロール・CO登録で座席が動かずフッターが残ること、長押し/撤回/再CO/削除、タイマー稼働中の横向きへの回転と縦向きへの復帰を検証する。端末ごとの画像上の文字やタップの快適さは実機とスクリーンショットで確認する。

### 復習
- 端末種類と実際の利用可能領域のどちらでLayoutを判断すべきか？
- 盤面の寸法をCO人数や選択状態から独立させる理由は？
- Tab BarとRole Toolbarは何が異なる？
- 表示レイアウトの純粋な計算をViewModelやGameSessionに持たせないことで何をテストしやすくなる？


## 21. ボトムインスペクタと実測レイアウト（UI再設計 Phase 2 / #64）

### Anchor Preference と座標系

Phase 1の盤面と固定フッターはそのまま使い、iPhone縦持ちではCO管理を下端から重ねる。横長で十分な幅がある場合は従来の右ペインを使う。SwiftUIの標準Sheetで画面全体を覆うのではなく、同じ `COManagementPane` をオーバーレイとして再利用する。

- **Anchor Preference**: `positionedBoard` が、座席・状態欄を含む盤面の実際の境界を `.anchorPreference` で親へ伝える。`overlayPreferenceValue` はそのAnchorを自身の `GeometryProxy` で解決する。フッターの高さや座標原点を推測せず、回転・Safe Area・文字サイズに追従する。子から親へ `@State` の寸法を書き戻さないので、レイアウト変更が再計算を引き起こす循環を作らない。
- **Pure layout / Presentation**: `DiscussionInspectorLayout` は画面内サイズ・盤面境界・上下/左右の分岐だけからペインの矩形を導出する値型。縦画面では盤面の下からSafe Areaの下端まで、横画面では盤面より右で最大350ptを使う。盤面の寸法を再配分しない。回転中の空き領域がない場合も負の寸法を返さない。
- **Component reuse**: 固定ヘッダー（完了ボタン）とスクロールする役職別カード、撤回・再CO・削除確認は同じView。開閉状態はDiscussionScreenのBindingのまま、ゲーム状態や長押しの0.5秒判定には変更を加えない。背景は見えるがHit TestingとVoiceOverの対象から除外し、終了も無効にする。Reduce Motionではスライドの代わりにフェードを使う。
- **設計上の選択**: 最初の実装では高さのドラッグ変更や全画面拡張は追加しない。机の視認性を最優先し、管理ペインのコンテンツが長いときは内部スクロールで対応する。iPad横画面は右ペイン、縦長のSplit Viewはボトムインスペクタ。本体のSafe Area内に収める。

### テスト
純粋な矩形計算で縦長/小型・横長/iPad相当の盤面とペインが重ならず、画面外に出ないことをXCTestで確認する。XCUITestでは縦の完了・撤回ボタンの位置とスクロールの存在、横の右側ボタン、開閉後の座席位置、背景入力と対戦終了の無効化、従来のCO履歴・結果保持・長押し/ドラッグの競合を検証する。スクリーンショットで机の視認性と実際の文字折り返しも確認する。実機では小型端末・大きい文字・iPad横向きでの操作性、ペインを開いたままの回転も確認する。

### 復習
- GeometryReaderで同じサイズを再計算する代わりに、Anchor Preferenceで実際の盤面境界を取得する理由は？
- SwiftUIのoverlayとVStack/HStackへの子View追加では、親の寸法への影響がどう違う？
- なぜ盤面の矩形計算はModelやViewModelに持たせない？
