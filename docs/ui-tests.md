# XCUITest（UI スモークテスト）

## テストケース

長い一連のUIスモークテストを機能別に分割する。各ケースは独立して起動し、他のテストの成功や実行順序に依存しない。

| テスト | 初期状態 | 確認内容 |
| --- | --- | --- |
| `testCannotStartWithoutParticipants` | 空名簿 | 開始時の警告 → タイトルに戻る |
| `testRegisterParticipants` | 空名簿 | 4人を実入力・保存 → 再表示で名簿を確認 |
| `testMarkYourself` | 名簿4人、本人未指定 | 長押しで本人指定 → 名前編集が開かない → 再表示で保持を確認 |
| `testSelectParticipantsAndCompleteGame` | 本人指定済み名簿 | レギュレーション設定 → 不足時は次へが無効 → 3人選択 → 対戦開始・終了 → 本人指定保持 |
| `testRegulationCustomRosterAndBack` | 本人指定済み名簿 | おすすめ・カスタム配役、空き・過剰時の制限、配置から戻った際の保持 |
| `testPortraitDashboard` | 初期配置準備済み | 役職フッター・結果表のスクロール・座席位置 |
| `testResultTableDisplaySettings` | 初期配置準備済み | ヘルプ・ピンチ・倍率保存 |
| `testResultTableFrozenHeaders` | 12人・7日分・占霊各8CO | ネイティブのパン操作で結果セルの移動を確認し、日付行との同量の横移動・左端列の固定、占い→霊能→占いの固定見出し切り替えを座標で検証 |
| `testDayDeathRecordingAndAdvancePreference` | 初期配置準備済み | 吊りだけ保存、噛み死亡なしを追加、翌日進行、過去日表示、キャンセル、進行設定の再対戦への保持 |
| `testCOManagement` | 初期配置準備済み | CO、短押し/長押し/ドラッグ、撤回、結果保持、再CO、削除確認 |
| `testTimerAndLandscapeDashboard` | 初期配置準備済み | CO登録 → タイマー開始・回転・右ペイン・一時停止・再開・停止・縦向き復帰 |

空の名簿から議論・終了までを一つのテストで通すのではなく、登録した名簿の保存と、保存名簿から対戦を完了する経路をそれぞれ検証する。議論系も実際の「対戦開始」「次へ」から遷移し、COやタイマーの操作前に結果状態を注入しない。固定ヘッダーのテストだけは十分な縦横スクロール量を確保するため、Debug専用に通常のGameSession APIで記録を準備する。失敗した機能と後続の機能の検証を切り離すためであり、各操作の期待値を緩める変更ではない。

今回の対象は主要な操作経路であり、全ユースケースや画像比較の自動検証ではない。結果表・COや占いドラッグの主要経路は自動化済みだが、全役職、全人数/日数、画面の見た目、システムのバックグラウンド復帰は引き続き適宜手動確認する。タイマーの秒数計算は既存ユニットテストで検証する。

## Mac での実行

1. Xcode で `HyperWerewolfSupporter` Scheme と iPhone シミュレータを選ぶ。
2. ⌘U（Product > Test）で既存のユニットテストと UI テストを実行する。シミュレータ上のアプリが自動で操作されるので、完了まで手で操作しない。
3. Test Navigator（⌘6）で `HyperWerewolfSupporterUITests` 以下の結果を確認する。個別のテストを選んで実行することもできる。
4. 失敗時は Report Navigator から失敗したアサーションと画面の記録を確認する。状態待機の失敗時は画面とアクセシビリティ階層を添付する。

CLIでUIテストだけを実行する例（利用可能なシミュレータのIDを指定）:

```sh
xcrun simctl list devices available
xcodebuild -project HyperWerewolfSupporter.xcodeproj \
  -scheme HyperWerewolfSupporter -configuration Debug \
  -destination 'platform=iOS Simulator,id=<シミュレータのUDID>' \
  -parallel-testing-enabled NO \
  -only-testing:HyperWerewolfSupporterUITests test
```

個別のケースを実行するには、上記の `-only-testing:HyperWerewolfSupporterUITests` を例えば `-only-testing:HyperWerewolfSupporterUITests/GameFlowUITests/testCOManagement` に変更する。

## GitHub Actions

既存の iOS CI の共有 Scheme を更新したため、PR と modernization への反映時に UI テストも実行される。ワークフローはユニットテストも含めて成功しなければ緑にならない。UI 操作の時間を考慮してタイムアウトを30分に変更した。失敗時の `xcodebuild.log`、`.xcresult`、テストサマリーは引き続き Artifacts から取得できる。

## テストデータの安全性

Debug アプリに `--ui-testing` を渡した場合だけ、専用の UserDefaults suite `com.mycompany.HyperWerewolfSupporter.ui-testing` を毎回初期化し、`--ui-fixture=` で指定された名簿を保存する。

| フィクスチャ | 用意する前提 |
| --- | --- |
| `empty` | 空の名簿（指定なしでもこの状態） |
| `roster` | 固定名の4人、本人未指定 |
| `markedRoster` | 4人と本人指定 |
| `readySetup` | 4人と本人指定、人数4・座席選択済み |
| `resultTable` | 12人・座席選択済み。対戦開始時に通常のAPIで占霊各8CO・7日分の占い結果を登録 |

`readySetup` は実画面でレギュレーションを確定し、ViewModel APIによる参加者選択だけを準備済みにする。対戦セッションは実画面から生成する。フィクスチャの初期状態と準備範囲はユニットテストでも検証する。標準 UserDefaults は削除・変更しない。AppRootView から画面へ同一の専用保存先を渡す。通常起動は標準 UserDefaults を使う。Release にはフィクスチャ処理を含めず、UI テストは Debug 以外ではスキップする。専用領域を毎回初期化するため、CI は従来どおり並列実行を無効にする。

## なぜ座標を固定しないか

SwiftUI の表示や端末の大きさが変わっても操作できるように、ボタン等にアクセシビリティ識別子を付ける。行には UUID を含め、表示名とは分離する。画面が表示されるタイミングは存在・操作可能・値変更の条件待ちで扱い、名前入力後は入力シートとキーボードの終了を待つ。CO管理の完了後はペインと完了ボタンの消失、対戦終了ボタンの再有効化を待ってから盤面を操作する。閉じない場合は共通の30秒上限で失敗し、スクリーンショットとAX階層を記録する。固定sleepや自動再試行を追加せず、待機上限も変更しない。失敗時はテストを止め、後続操作による分かりにくい二次エラーを避ける。


## 縦画面対応・Phase 1（#63 / #26 / #27）

- UIテストでは起動前にPortraitを指定し、縦持ちのタイトル・参加者登録・初期配置・議論画面を機能別に検証する。
- 役職フッターは `discussion.roleToolbar`、結果表は `discussion.results`、操作欄は `discussion.controls`。主要な既存ボタンの識別子は維持。
- モード変更・結果表の横スクロール・CO行の追加で座席やフッターが変位しないことを確認する。
- 従来のCO管理・長押し・ドラッグ・履歴保持・削除確認を継続検証。タイマー稼働中にLandscapeRightへ回転し、同じ対戦・タイマー状態で操作してPortraitへ戻す。
- iPad横向きは寸法計算のユニットテストでカバー。CIはiPhoneシミュレータのため、iPad実機・最小サイズ・大きい文字設定・各役職の操作性は目視/手動回帰を併用する。添付 `議論画面・縦向き`・`議論画面・横向き` でレイアウトを確認できる。


## CO管理オーバーレイ・Phase 2（#64）

- 縦長領域では完了ボタン・撤回ボタンが本人の最下段座席より下にあること、`co.content` が存在することを確認する。AXコンテナの固定幅/高さは合格条件にしない。
- 既存の撤回・再CO・削除確認・判定保持、短押し/長押し/ドラッグの競合、座席位置の不変を継続検証する。背景役職の操作と終了を抑止し、完了で操作に戻る。
- 撤回ボタンの右側余白（幅の85%）と左側文字部（15%）をそれぞれ1回タップし、CO見出しとボタンの切替を確認する。表示位置の安定を待ち、タップ直前の画像・実座標・スクロール領域を添付する。固定sleep・再タップは行わない。Debugログでは撤回／再COの処理開始とモデルの受理結果を確認できる。
- タイマー稼働中の横画面でも長押しで右ペインを開き、閉じる前後で座席位置が変わらないことを確認する。
- 添付 `CO管理・縦向きボトムシート` と `CO管理・横向き右ペイン` で、机の可視性と操作要素の見切れを確認する。最小画面・大きい文字設定・iPad実機・ペイン表示中の回転は手動確認も行う。


## 判定者の省略名（#11）

- 判定者の表記は、全座席から一意となる最短の先頭部分を4文字まで使用する（高木・高橋・佐藤 → 高木・高橋・佐）。死亡やCO撤回、日付変更で省略名を変更しない。
- 完全同名、長い共通部分、他の名前の先頭に一致する名前などは座席順の `#1`〜`#16` を使う。該当座席には番号と従来の名前表示を併記し、結果表にも同じ番号を用いる。名簿の元の名前やUUID、保存データは変更しない。
- `testCOManagement` は共通の頭文字 `UI ` を持つ参加者の判定が `UI A○` となり、撤回後も `UI A○(撤)` と保持されることを確認する。
- 実機では高木・高橋の複数判定、完全同名相当の番号付き表示、長い共通部分、絵文字、16人の狭い座席での文字の見切れを確認する。文字の視認性は自動テストでは保証できない。

固定ヘッダーの横・縦スクロールにはUIKitのUIScrollViewを使い、UIScrollViewDelegateで実際の移動量を取得する。ピンチは別のUIPinchGestureRecognizerで認識する。既存の倍率保存テストも継続する。
