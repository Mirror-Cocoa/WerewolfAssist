# NavigationStack と SwiftUI App への移行

## 設計

`WerewolfAssistApp` の `WindowGroup` がルートViewを作る。Storyboard・AppDelegate・SceneDelegate・4つのUIHostingController用ViewControllerを外し、起動画面だけ `LaunchScreen.storyboard` を維持する。従来のBundle ID、署名、名簿の保存形式、横向き設定、ライトモード固定は維持する。

```mermaid
flowchart TD
    Root["WerewolfAssistApp / WindowGroup"] --> Stack["AppRootView / NavigationStack"]
    Stack --> Title["タイトル"]
    Title -->|"参加者を管理"| Participants["参加者登録"]
    Title -->|"参加者モードを開始"| Regulation["レギュレーション設定"]
    Regulation -->|"配役確定"| Setup["初期配置"]
    Setup -->|"GameSession を生成"| Discussion["議論"]
    Discussion -->|"終了・セッション破棄"| Title
    Participants -->|"戻る"| Title
    Setup -->|"戻る・設定保持"| Regulation
    Regulation -->|"戻る"| Title
```

- `AppNavigationModel`: 画面遷移の唯一の正本。 `AppNavigationState` はタイトル・参加者登録・レギュレーション・初期配置・議論（GameSession参照）の5状態を表す。NavigationStackに渡す型付き `[AppRoute]` は状態から導出する。
- `AppRootView`: NavigationStackのBindingとnavigationDestinationで表示先を結び付ける。ゲームルールを持たない。
- `AppScreens.swift`: 各画面のViewModelを `@StateObject` で所有。ツールバー、入力シート、警告、画面の出入りを担当。既存の描画用Viewは `@ObservedObject` で参照する。
- 卓人数・配役は独立した [レギュレーション設定](regulation-swiftui.md) 画面で確定する。初期配置では追加参加者入力だけSwiftUIのシートを使用する。参加者編集・吊り噛み入力の既存シート内もNavigationStackに統一する。シートやツールバーの外観はUIKit時代と異なる場合がある。
- 議論画面の終了でタイマーを停止し、ストアをタイトル状態に戻して対戦参照を保持しない。戻るボタンを非表示にし、仮に戻る通知が届いても開始済み初期配置を再表示しない。名簿はUserDefaultsに保存されるが対戦の永続化はしない。
- `scenePhase` と表示有無でタイマーの描画更新を停止・再開する。バックグラウンドでも期限から残り時間を計算する方式は維持する。OSが停止中に処理を継続するという意味ではない。
- iOS Deployment TargetはPROJECTのDebug/Releaseで16.0に設定し、アプリ・XCTestの個別設定を削除して継承する。将来はPROJECTで一括変更する。Swift 5言語モードは変更しない。

## 検証

ルーティングのXCTestは、レギュレーションの入力・確定・戻る操作・セッションの整合を含む。タイトルの経路テストも文字列IDから遷移先の型の検証に置換する。

- [ ] Xcodeで⌘Uを実行し、全件成功する（シミュレータ推奨）。
- [ ] 実機でアプリを起動し、タイトル画面が表示される。
- [ ] 参加者登録：戻る、追加・削除、完了、長押しによる本人指定、名前入力シートのOK・キャンセル。
- [ ] レギュレーションと初期配置：名簿なし・本人未指定の警告、人数上限/下限、配役の不一致・戻る操作の保持、名前追加の正誤、人数が揃った場合だけ次へ。
- [ ] 「次へ」の連打で議論画面が二重にならない。議論入力・結果表・吊り噛みシート・タイマーを確認する。
- [ ] タイマー動作中にホームへ戻り、30秒後に復帰。期限を基準に正しい残り時間が表示される。シート表示中のタイマーも確認する。
- [ ] 議論の終了→タイトル→新規開始で以前のCO・死亡・座席選択・タイマーを持ち越さない。名簿と本人指定は保持される。
- [ ] 実機横向き／iPadで戻る・各ツールバー・入力シートの操作性を確認する。
- [ ] Build SettingsのLevelsでアプリ・テストのResolved値が16.0、Projectから継承されていることを確認する。

Xcodeがない環境で作成したため、実際のビルド・XCTest・UI確認は未実施。旧画面別の確認項目は各ドキュメントも参照。

学習ノート: [16. NavigationStackと状態駆動の画面遷移](architecture-learning-notes.md#16-navigationstackと状態駆動の画面遷移)
