# 参加者登録画面の SwiftUI / MVVM 移行

> この文書は画面単位の移行当時の記録です。後続の [NavigationStack移行](navigation-swiftui.md) で UIKitの接続・遷移部分を置き換え、最低iOS 16に変更しました。最新の起動・画面遷移の説明はそちらを参照してください。

## 責務

- `PlayerRegistry` (Model): UUID・名前・本人IDの管理、入力検証、UserDefaultsへの保存。既存の保存キー・形式・旧データ移行を変えない。
- `ParticipantRegistrationViewModel` (ViewModel): 名簿読み込み、追加・編集・削除・本人指定の操作、編集状態と入力リクエストを管理。`@Published` で状態変更を通知。実データは `PlayerRegistry` のみに保持する。テスト時は専用 UserDefaults を注入できる。
- `ParticipantRegistrationView` (View): `@ObservedObject` で ViewModel を監視して一覧を描画。入力シート内の未確定文字は `@State` にだけ保持する。
- `PersonListViewController`: 既存の Storyboard / UINavigationController の接続とナビゲーション項目を担当。UIHostingController を子として組み込む。画面遷移は変更しない。

UIKit のタイトル画面・初期配置画面・議論画面は変更しない。Swift 5 / iOS 15 の設定を維持し、iOS 16 以降限定の NavigationStack やテキスト入力付き SwiftUI alert は使用しない。

名前入力は従来の UIAlertController から SwiftUI の入力シートへ変更する。無効な名前は入力内容を保持して訂正できる。追加・削除モード、タップによる名前変更、長押しによる本人指定と保存は維持する。並べ替えは元の実装にないので追加しない。

## ViewModel のテスト (Mac)

リポジトリのルートで実行する。既存の GameSession スモークテストとは別の実行ファイル。Combine を使うため macOS の Swift が必要。

```sh
swiftc HyperWerewolfSupporter/Models/GameModels.swift \
  HyperWerewolfSupporter/Models/VillageRegulation.swift \
  HyperWerewolfSupporter/ParticipantRegistration/ParticipantRegistrationViewModel.swift \
  Tests/ParticipantRegistrationSmokeTests.swift -o /tmp/werewolf-participant-tests
/tmp/werewolf-participant-tests
```

## 実機・シミュレーター確認

- [ ] 更新前の名簿と本人指定を保持したまま、タイトルの「参加者を管理」から一覧へ遷移する。
- [ ] 「追加・削除」→「＋」で名前を追加し、OK / キャンセルを確認する。
- [ ] 空欄・重複・前後空白、長い名前での入力と表示を確認する。無効な入力では名簿を変更せず、その場で訂正できる。
- [ ] 名前を短くタップして編集。キャンセルでは名前が変化せず、OK で反映される。
- [ ] 長押しで「あなた」を指定する。名前編集シートが同時に開かない。他の人を長押しすると指定が移る。
- [ ] 編集モードから削除（通常のスワイプ削除も確認）。本人を削除したら本人指定が解除される。
- [ ] 「完了」→戻る→再表示、アプリを再起動した場合も名簿が保存される。
- [ ] 初期配置画面から追加した名前が参加者管理に反映され、登録済みの本人と4人以上でゲームを開始できる。
- [ ] 横向きの小型iPhone・iPadで入力シートとキーボード、リストスクロール、削除、戻る操作、ライトモードを確認する。
- [ ] 新しい ViewModel テストと従来の GameSession テストが通る。
