# XCUITest（UI スモークテスト）

## テストケース

`HyperWerewolfSupporterUITests/GameFlowUITests.swift` に、基本動作をカバーする2件を追加。

| テスト | 確認内容 |
| --- | --- |
| `testCannotStartWithoutParticipants` | 空の名簿から開始 → 警告を確認 → タイトルへ戻る |
| `testRegisterParticipantsAndCompleteGame` | 4人登録 → 本人指定 → 人数入力 → 必要人数に満たないと次へが無効 → 3人選択 → 議論（固定フッター・スクロール・CO管理・占いドラッグ） → タイマー開始から横向き回転・一時停止・再開・停止・縦向き復帰 → 終了 → タイトル → 名簿と本人指定を再確認 |

今回の対象は主要な操作経路であり、全ユースケースや画像比較の自動検証ではない。結果表・COや占いドラッグの主要経路は自動化済みだが、全役職、全人数/日数、画面の見た目、システムのバックグラウンド復帰は引き続き適宜手動確認する。タイマーの秒数計算は既存ユニットテストで検証する。

## Mac での実行

1. Xcode で `HyperWerewolfSupporter` Scheme と iPhone シミュレータを選ぶ。
2. ⌘U（Product > Test）で既存のユニットテストと UI テストを実行する。シミュレータ上のアプリが自動で操作されるので、完了まで手で操作しない。
3. Test Navigator（⌘6）で `HyperWerewolfSupporterUITests` 以下の結果を確認する。個別のテストを選んで実行することもできる。
4. 失敗時は Report Navigator から失敗したアサーションと画面の記録を確認する。

CLIでUIテストだけを実行する例（利用可能なシミュレータのIDを指定）:

```sh
xcrun simctl list devices available
xcodebuild -project HyperWerewolfSupporter.xcodeproj \
  -scheme HyperWerewolfSupporter -configuration Debug \
  -destination 'platform=iOS Simulator,id=<シミュレータのUDID>' \
  -parallel-testing-enabled NO \
  -only-testing:HyperWerewolfSupporterUITests test
```

## GitHub Actions

既存の iOS CI の共有 Scheme を更新したため、PR と modernization への反映時に UI テストも実行される。ワークフローはユニットテストも含めて成功しなければ緑にならない。UI 操作の時間を考慮してタイムアウトを30分に変更した。失敗時の `xcodebuild.log`、`.xcresult`、テストサマリーは引き続き Artifacts から取得できる。

## テストデータの安全性

Debug アプリに `--ui-testing` を渡した場合だけ、専用の UserDefaults suite `com.mycompany.HyperWerewolfSupporter.ui-testing` を初期化して空の名簿を保存する。標準 UserDefaults は削除・変更しない。AppRootView から参加者登録・初期配置の ViewModel に同一の保存先を渡す。通常起動は今までどおり標準 UserDefaults を使う。Debug 以外では UI テストの実行をスキップする。テストはシミュレータでの実行を推奨する。

## なぜ座標を固定しないか

SwiftUI の表示や端末の大きさが変わっても操作できるように、ボタン等にアクセシビリティ識別子を付ける。行には UUID を含め、表示名とは分離する。画面が表示されるタイミングは存在・操作可能・値変更の条件待ちで扱う。失敗時はテストを止め、後続操作による分かりにくい二次エラーを避ける。


## 縦画面対応・Phase 1（#63 / #26 / #27）

- UIテストでは起動前にPortraitを指定し、縦持ちのタイトル・参加者登録・初期配置・議論画面を通過する。
- 役職フッターは `discussion.roleToolbar`、結果表は `discussion.results`、操作欄は `discussion.controls`。主要な既存ボタンの識別子は維持。
- モード変更・結果表の横スクロール・CO行の追加で座席やフッターが変位しないことを確認する。
- 従来のCO管理・長押し・ドラッグ・履歴保持・削除確認を継続検証。タイマー稼働中にLandscapeRightへ回転し、同じ対戦・タイマー状態で操作してPortraitへ戻す。
- iPad横向きは寸法計算のユニットテストでカバー。CIはiPhoneシミュレータのため、iPad実機・最小サイズ・大きい文字設定・各役職の操作性は目視/手動回帰を併用する。添付 `議論画面・縦向き`・`議論画面・横向き` でレイアウトを確認できる。


## CO管理オーバーレイ・Phase 2（#64）

- 縦長領域では完了ボタン・撤回ボタンが本人の最下段座席より下にあること、`co.content` が存在することを確認する。AXコンテナの固定幅/高さは合格条件にしない。
- 既存の撤回・再CO・削除確認・判定保持、短押し/長押し/ドラッグの競合、座席位置の不変を継続検証する。背景役職の操作と終了を抑止し、完了で操作に戻る。
- タイマー稼働中の横画面でも長押しで右ペインを開き、閉じる前後で座席位置が変わらないことを確認する。
- 添付 `CO管理・縦向きボトムシート` と `CO管理・横向き右ペイン` で、机の可視性と操作要素の見切れを確認する。最小画面・大きい文字設定・iPad実機・ペイン表示中の回転は手動確認も行う。
