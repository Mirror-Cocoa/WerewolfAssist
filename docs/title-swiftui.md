# タイトル画面の SwiftUI 移行

> この文書は画面単位の移行当時の記録です。後続の [NavigationStack移行](navigation-swiftui.md) で UIKitの接続・遷移部分を置き換え、最低iOS 16に変更しました。最新の起動・画面遷移の説明はそちらを参照してください。

## 設計

- `TitleView`: 既存のタイトルと2つのボタンをSwiftUIで表示。背景の水色、ボタンの紫系、既存フォント(851MkPOP)を継承し、文字コントラストとボタンの高さ・間隔を調整。小型iPhoneの横向きや大きな文字サイズでは縦スクロールできる構成。
- `TitleRoute`: 参加者モード開始と参加者管理の2経路をenumで定義し、既存Storyboardのsegueと対応付ける。
- `DefaultViewController`: UIHostingControllerとUIKitの画面遷移を担当。Storyboardの旧ボタン直結segueをControllerから呼ぶ識別子付きsegueへ変更。遷移先は変更せず、連打ガードを設ける。タイトル画面に戻ったらガードを解除。
- UIに独自のビジネス状態がないため、ViewModelや汎用Coordinatorは追加しない。既存のUINavigationControllerを維持し、SwiftUIから直接pushしない。
- 初期配置画面・参加者管理画面・議論画面、保存形式、アプリ起動方法、Swift言語モード・iOS 15・署名設定は変更しない。全画面のデザイン刷新は別途。

## ルーティングのテスト

リポジトリルートで実行する。ルートの一覧、表示名、型付き遷移先の対応を確認する。実際の画面遷移はこのテストの対象外。

```sh
swiftc HyperWerewolfSupporter/Title/TitleRoute.swift \
  Tests/TitleRouteSmokeTests.swift -o /tmp/werewolf-title-tests
/tmp/werewolf-title-tests
```

## 実機・シミュレーター回帰確認

- [ ] アプリの新規起動・再起動でタイトル画面が表示される。
- [ ] 「参加者を管理」→SwiftUIの名簿画面に遷移。戻る→タイトル→再度名簿へ遷移できる。
- [ ] 「参加者モードを開始」→レギュレーション設定→初期配置画面へ遷移。名簿なし・本人指定なしの場合は従来の警告が表示され、タイトルへ戻れる。
- [ ] レギュレーション設定からタイトルへ戻り、再度開始できる。
- [ ] 4人以上の対戦を開始、議論画面から「終了」でタイトルへ戻り、再度開始できる。
- [ ] タイトルの2ボタンを素早く連打しても画面が二重に積まれない。
- [ ] 既存名簿・本人指定が保持され、他画面のナビゲーションバー・戻る操作が変化していない。
- [ ] 横向き小型iPhone・iPadでタイトル・両ボタンが視認でき、画面の文字サイズを大きくしても操作可能。必要に応じて縦スクロールできる。
- [ ] VoiceOverでタイトル・2ボタンを読み上げ、操作できる（タグ付けだけでは保証しない）。
- [ ] TitleRouteのテストと、既存の参加者登録・GameSessionテストも通る。
