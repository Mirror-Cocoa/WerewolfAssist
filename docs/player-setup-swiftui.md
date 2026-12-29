# 初期配置画面の SwiftUI / MVVM 移行

> この文書は画面単位の移行当時の記録です。後続の [NavigationStack移行](navigation-swiftui.md) で UIKitの接続・遷移部分を置き換え、最低iOS 16に変更しました。さらに、人数入力は [レギュレーション設定](regulation-swiftui.md) の独立画面へ移動しました。最新の起動・画面遷移の説明はそちらを参照してください。

## 設計

- `PlayerSetupViewModel`: 名簿読み込み・人数確定・選択/解除・名簿追加と保存・GameSession生成を担当する。既存のPlayerRegistry / GameSessionを再利用する。
- `PlayerSetupState`: 名簿、確定人数、選択順のUUID、開始済みフラグを一つの値として保持する。席の名前と「次へ」の可否は状態から計算し、別のコピーを維持しない。
- `PlayerSetupView`: 選択一覧・選択人数・参加者追加ボタン・盤面を宣言的に表示。横長では盤面と一覧を左右に、小さい幅・縦長では上下に配置する。
- `PlayerSetupBoard`: `GeometryReader` と `ZStack` で表示可能な領域から4:3の机を配置する。座席の相対位置・順序は既存 `TableDrawUtil.seatFrames` の計算を変えずに再利用。座席では従来の省略名、一覧ではフルネームを表示する。
- `InitialisePlayerPositionViewController`: UIHostingController、従来の人数/名前入力・警告のUIKitアラート、ナビゲーションバーの「次へ」、既存segueの実行を担当する。Combineの購読で「次へ」を派生状態に同期する。GameSessionを一度生成して参照を議論画面へ渡す。
- 旧 `UITableView` / UILabel / ボタンのStoryboard接続を初期配置シーンだけ除去。`TableDrawUtil` はUIKitに依存しない座標計算なので、importのみFoundationへ変更した。議論画面側も同じ計算を使用する。

## 維持するルール

- 名簿が空 / 本人未指定 / 不正な人数の警告とタイトルへの戻り方。
- 人数は4〜16。現在はレギュレーション設定で確定し、初期配置では再入力しない。戻ると配役を再編集できる。
- 本人を必ず最初の座席に置き、解除不可。他の参加者は選択した順番で座席を割り当てる。解除すると後ろの席が詰まる。
- 定員を超えて選択できない。定員に達した場合のみ「次へ」が有効。
- 参加者追加は名簿に保存するが自動選択しない。空欄・重複は拒否する。
- GameSession生成後の再実行を防ぎ、既存議論画面へ同じ参照を渡す。他画面やゲームルール、保存形式、署名・Swift 5言語モード・iOS 15設定は変更しない。

UIKitの入力アラートとナビゲーションは今回も残す。SwiftUIに未対応のiOS 15でのテキスト入力付きアラートを無理に再実装せず、今回の変更範囲を盤面・選択・状態管理に限定する。選択人数表示と本人ラベルは操作状況を把握しやすくするために追加した。

## テスト (Mac)

リポジトリのルートで実行する。実際の名簿ではなく専用UserDefaults suiteを使用する。

```sh
swiftc HyperWerewolfSupporter/Models/GameModels.swift \
  HyperWerewolfSupporter/Models/VillageRegulation.swift \
  HyperWerewolfSupporter/TableDrawUtil.swift \
  HyperWerewolfSupporter/PlayerSetup/PlayerSetupViewModel.swift \
  Tests/PlayerSetupSmokeTests.swift -o /tmp/werewolf-setup-tests
/tmp/werewolf-setup-tests
```

## 実機・シミュレーター回帰確認

- [ ] 名簿なし・本人未指定のときは従来どおり警告が出てタイトルに戻る。
- [ ] レギュレーション設定で下限4人・上限16人を超える操作ができず、配役不一致時は次へ進めない。
- [ ] 本人が最初（中央下）の座席に表示され、本人の行を押しても解除できない。
- [ ] 登録順と異なる順番で選択して、盤面に同じ順で出る。選択解除・再選択で座席とチェックマークが一致する。
- [ ] 人数不足では「次へ」が無効、指定人数で有効。定員超過を防ぎ、解除後には再び選択可能。
- [ ] 参加者を追加（長い名前・空欄・同名・キャンセルも確認）して一覧に反映する。新規登録直後は未選択、選択後に盤面へ反映。再起動時も名簿に残る。
- [ ] 4〜16人の座席配置が元の順序に一致している。盤面では省略名、一覧ではフルネームを表示する。
- [ ] ギリギリの人数や登録人数が足りない状態でクラッシュしない。追加後にゲームを開始できる。
- [ ] 「次へ」から議論画面へ一度だけ遷移し、人数・座席順・名前・CO対象が一致する。
- [ ] 対戦終了→タイトル→新規開始で以前の選択・CO・死亡・タイマーを持ち越さない。
- [ ] 横向きの小型iPhone・iPad・縦長/狭い領域で盤面・一覧・参加者追加・戻るを操作できる。VoiceOverの読み上げも確認する。
- [ ] 既存のタイトル・参加者管理・GameSessionスモークテストと今回のPlayerSetupスモークテストが通る。
