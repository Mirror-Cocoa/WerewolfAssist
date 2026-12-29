# XCTestの実行手順

## GitHub Actions（CI）

`modernization` 向けのPR作成・更新と `modernization` へのpushを契機に、GitHubのmacOSランナーで既存のXCTestを自動実行する。結果・ログの見方は [GitHub Actionsの実行手順](github-actions.md) を参照。

## Xcode（ローカル確認）

1. 作業ブランチを取得し、`HyperWerewolfSupporter.xcodeproj` を開く。
2. Schemeが **HyperWerewolfSupporter** になっていることを確認。
3. 実行先をインストール済みの **iPhoneシミュレータ** にする（実機のテスト署名設定は今回扱わない）。
4. **Product > Test（⌘U）** を実行。
5. Test Navigatorで成功・失敗・テストメソッド名を確認する。失敗した行を選ぶと原因箇所へ移動できる。

Schemeの設定確認が必要な場合は Product > Scheme > Edit Scheme の Test で、`HyperWerewolfSupporterTests` がテスト対象であり、Debug構成であることを確認する。

## ターミナル

リポジトリルートで利用可能なシミュレータを確認し、そのUDIDを指定する。

```sh
xcodebuild -project HyperWerewolfSupporter.xcodeproj \
  -scheme HyperWerewolfSupporter -showdestinations

xcodebuild -project HyperWerewolfSupporter.xcodeproj \
  -scheme HyperWerewolfSupporter \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=ここにシミュレータのUDID' \
  test
```

## ユニットテスト構成（60メソッド・Debug）

| ファイル | 件数 | 検証内容 |
| --- | ---: | --- |
| PlayerRegistryTests.swift | 7 | 名簿保存・UUID・名前変更・旧データ移行・一意な省略名・座席番号 |
| GameSessionTests.swift | 9 | 対戦開始・CO上限・撤回/再CO・誤登録削除・旧CO互換・占い訂正・吊り噛み・霊能・再開始 |
| DiscussionTimerTests.swift | 3 | 期限・一時停止・時間設定・復帰 |
| ParticipantRegistrationTests.swift | 5 | 登録編集・保存・Combineの通知・再読込 |
| VillageRegulationTests.swift | 6 | おすすめ配役、範囲、カスタム編集、確定、GameSessionへの引き継ぎ |
| PlayerSetupTests.swift | 6 | 人数・選択順・開始可否・二重開始防止・Debug UIフィクスチャの前提と準備範囲 |
| TitleRouteTests.swift | 1 | 型付きルート・遷移先・表示名 |
| AppNavigationTests.swift | 6 | 戻る・重複遷移・参照同一性・対戦終了・新規開始・不正遷移 |
| DiscussionInputTests.swift | 8 | 座席のジェスチャー判定・長押しの境界と消費、CO・占い・霊能入力、吊り噛みの原子的な進行、射影、判定者の識別と履歴の安定性 |
| DiscussionViewModelTests.swift | 6 | 入力の委譲・動的結果表・撤回/再CO・日付・タイマー |
| BoardLayoutTests.swift | 9 | 4〜16人の座席・ヒットテスト・表示境界・CO管理ペイン幅・縦横レイアウト・盤面4:3比率・ボトム/右ペインと盤面の非重複・空き領域の境界値 |

`TestFixtures.swift` は共通のテスト用データ生成・独立したUserDefaults suiteを提供する。通常のアプリ名簿の `.standard` をテストコードで更新しない。テストはアプリホスト型のユニットテスト。Debugの `ENABLE_TESTABILITY` と `@testable import` を利用する。XCTestファイルはアプリターゲットのSourcesに追加せず、Archiveではテストターゲットをビルドしない。

## UIテスト（7メソッド）

長い操作シナリオを7件の独立したケースに分割し、必要な前提だけを Debug 専用フィクスチャから準備する。失敗が他の機能の検証を妨げないようにする。ケース一覧と個別実行手順は [UIテスト](ui-tests.md) を参照。

## 旧テストと未確認事項

旧 `Tests/*SmokeTests.swift` は引き続き既存ドキュメントの `swiftc` 手順で実行できる。新ターゲットには追加しない（`@main` が競合するため）。XCTestを使う通常の開発では⌘Uで新しいテストを実行する。

- XCTest導入時のPRではプロジェクトのターゲット・依存関係・Scheme・ソース登録を静的に確認。Xcode環境がないため、コンパイルとテスト実行は未確認。
- 実機でのUI・ジェスチャー・バックグラウンド復帰は従来の回帰確認手順を使用する。
- CI は GitHub Actions でユニットテストと XCUITest を実行する。Swift Testing、カバレッジ目標は後続の候補。

設計の説明: [学習ノート第15章](architecture-learning-notes.md#15-xctestと自動テスト基盤)

NavigationStack移行後の追加確認: [navigation-swiftui.md](navigation-swiftui.md)。最低iOS 16.0はPROJECTの設定をアプリとテストが継承する。
