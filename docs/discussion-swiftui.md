# 議論画面 SwiftUI / MVVM 移行

> この文書は画面単位の移行当時の記録です。後続の [NavigationStack移行](navigation-swiftui.md) で UIKitの接続・遷移部分を置き換え、最低iOS 16に変更しました。最新の起動・画面遷移の説明はそちらを参照してください。

## 変更範囲

- Storyboardの議論画面は遷移先と「終了」ボタンのみ。UIHostingControllerでSwiftUIを表示。
- 既存GameSession、入力規則、表示モデル、期限方式のタイマーを再利用。
- 座席のタップと占いドラッグ、CO・各結果の登録、死亡表示、15日分の結果表を維持。
- 吊り・噛みは1枚のシートで2段階入力。ホイールからメニュー式に変更。
- 横長画面は左右、狭い画面は上下。役職の色は従来の系統を使用し、黒文字・選択枠で視認性を向上。
- 最低iOS15 / Swift 5言語モードを維持。Time Travel (#50)・対戦永続化は未実装。

## 自動スモークテスト（Mac、リポジトリルート）

```sh
swiftc HyperWerewolfSupporter/Models/GameModels.swift \
  HyperWerewolfSupporter/Discussion/DiscussionPresentation.swift \
  HyperWerewolfSupporter/Discussion/DiscussionInteraction.swift \
  HyperWerewolfSupporter/Discussion/DiscussionTimerController.swift \
  HyperWerewolfSupporter/Discussion/DiscussionViewLayout.swift \
  HyperWerewolfSupporter/Discussion/DiscussionViewModel.swift \
  HyperWerewolfSupporter/TableDrawUtil.swift \
  Tests/DiscussionViewModelSmokeTests.swift \
  -o /tmp/werewolf-discussion-tests
/tmp/werewolf-discussion-tests
```

既存のGameSessionSmokeTestsも再実行する。Swift・Xcodeが利用できない環境では実行未確認。

## 実機回帰チェック

- [ ] 初期配置から議論中へ。4人・13人・16人で座席順と文字を確認。
- [ ] 役職を選ぶ→CO→対象をタップ。重複・1人2CO・占/霊各3人までの制限を確認。
- [ ] 占いCOの座席から別の座席へ白/黒/溶をドラッグ。自己・未CO・座席外ドロップは無効。ドラッグ中断でプレビューが残らない。
- [ ] 同日の結果を訂正・別の占い師の結果を追加。表を横/縦にスクロールし進行済みの日数分を確認。
- [ ] 翌日を選び吊り→噛みの2段階を確認。途中キャンセル・未選択・重複噛みが無効。GJ・1人・2人の噛みを確認。
- [ ] 死亡者へのCOや占いの後入力、2日目以降の霊能結果と表への反映、日付を過去/現在に戻す操作（完全なTime Travelではない）。
- [ ] タイマー開始、一時停止・再開、停止、1秒時の操作、600秒上限。スクロール、ホーム画面から復帰、シート表示後も残り時間が正しい。
- [ ] 終了→タイトルへ→新対戦。名簿を維持し、対戦データ・タイマーはリセットされる。
- [ ] iPhone 12 miniの横向きで操作欄をスクロールして結果表も操作可能。タップ可能な領域、文字色、名前省略、VoiceOverの読み上げを確認。

学習ノート: [14. 議論画面の宣言的描画とジェスチャー](architecture-learning-notes.md#14-議論画面の宣言的描画とジェスチャー)

## 結果表の可読性・表示設定（#9）

- 新しい100%は文字11pt・行高28ptを基準とする。倍率80〜160%（10%刻み）で文字とセル寸法を変更し、机・タイマー・役職フッターの大きさは変えない。
- 操作欄は既定で表示。小さいアイコンと44ptのタップ領域を分離する。非表示にすると操作欄の高さを使わず、左上の「…」メニューから再表示・倍率変更・全画面表示が可能。回転途中など極端に高さが不足する場合もメニューから倍率変更できる。
- 倍率・操作欄表示は `@AppStorage` の個人設定として保存する。通常と全画面表示で同じ投影・設定を共有し、対戦データや判定履歴の正本を変更しない。
- 日付行・判定者列・結果を1つの二方向ScrollViewで描画し、直交方向の位置だけ補正する。日付行は横方向に結果と一緒に移動し、縦方向には固定する。左列は縦方向に結果と一緒に移動し、横方向には固定する。左列は標準28pt（全角約2文字＋余白）とし、既存の省略名を維持する。役職スタイルの淡い色を見出し・判定者列に使い、撤回は灰色と文言で残す。選択日は薄い青で表示する。
- 初日は1日目の列のみ表示し、翌日確定時に最新日までの列を追加する。過去日に戻っても列・記録を維持する。固定15日上限を廃止し、進行可否は生存者・現在日など既存ルールで判断する。ピンチ操作は既存の縦横スクロールと競合するため後続検討。

### 実機確認（追加）

- [ ] 80〜160%の両方向、標準へ戻す。ズーム時にも座席・タイマー・フッターが移動しない。
- [ ] 操作欄を非表示にすると表の領域が増え、左上のメニューから再表示・倍率変更が可能。次の対戦・アプリ再起動後にも倍率と操作欄表示が復元される。
- [ ] 全画面表示に入り、同一の判定・撤回履歴を確認、倍率変更して戻る。タイマー・現在日・対戦状態を維持する。
- [ ] 複数CO・複数日で横・縦・斜めにスクロールし、見出しの追従、日付の選択色、役職色、文字が見切れないことをiPhone縦持ち・iPad横持ちで確認。ダークモードでも白背景・文字のコントラストを確認。

自動テスト：BoardLayoutTestsで倍率境界・寸法・固定領域・AppStorageの保存値復元を、GameFlowUITestsの `testResultTableDisplaySettings` で全画面表の拡大縮小・リセット、操作欄の非表示による領域拡張、対戦状態の保持、次の対戦での再表示と倍率の復元を検証する。UIテストのAppStorageも既存の専用UserDefaultsを利用し、実データと分離する。
