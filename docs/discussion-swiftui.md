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
  HyperWerewolfSupporter/Models/VillageRegulation.swift \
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

- 標準は文字11pt・全行28pt（1列目28pt）。結果表上のピンチイン・アウトで倍率を80〜160%に変更し、机・タイマー・役職フッターは固定。倍率は `@AppStorage` の個人設定として保存し、次の対戦でも使用する。
- 左上の青い丸の「？」から操作方法を確認できる。従来の倍率ボタン列・非表示設定・全画面表示は廃止。VoiceOverの代替操作では拡大・縮小が可能。
- ExcelのB2固定に相当する、日付行と左端列の固定。役職見出しは日付直下で固定され、次の役職見出しに押し出されて切り替わる。極端に高さが不足する場合は結果の閲覧を優先して役職の固定のみ解除する。
- 初日は1日目の列のみ表示し、翌日確定時に最新日までの列を追加する。過去日に戻っても列・記録を維持する。固定15日上限を廃止し、進行可否は生存者・現在日など既存ルールで判断する。
- 噛み入力は1人分で開始し、実際に2人死亡した場合のみ2人目を追加する。GJ、1人死亡、未確定は1セルで、2人死亡の日だけ2セルに分割する。重複・GJとの併用は不可。

### 検証

- BoardLayoutTests：倍率境界・ピンチ倍率計算・固定見出しの切り替え・寸法・保存値復元。
- DiscussionInputTests / DiscussionViewModelTests：GJ・1人・2人の入力、原子性、セル結合と過去日の記録。
- GameFlowUITests：ヘルプ、初日の表示、ピンチ倍率の変化と次の対戦への保存、盤面不変。
- 実機ではiPhone縦持ち・iPad横持ちで、縦横・斜めスクロール、役職見出しの切り替え、ピンチの操作感、名前や？マークの視認性、2人目の追加・削除を確認する。
