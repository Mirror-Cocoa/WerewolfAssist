# TestFlight による実機確認

## 設定と設計方針

既存の App Store アプリ「人狼アシスタント」（公開版 1.0）を継続して更新する。
新規アプリの登録や旧アプリの置き換えを目的とした別 ID は作成しない。

| 設定 | アプリ本体 |
| --- | --- |
| Bundle Identifier | `HyperWerewolfSupporter.mycompany.com.WereWolfAssistant` |
| Marketing Version | `2.0` |
| Current Project Version (Build) | `1` |
| Code Signing | Automatic（既存の開発チーム） |
| Deployment Target | iOS 16.0（変更なし） |

Bundle Identifier は App Store Connect で公開済みのアプリと完全に一致させる。
名前やソースコードのモジュール名とは別の、配信・インストール時の識別子である。
Debug と Release のアプリターゲットは同じ ID を使用する。

`Info.plist` の `CFBundleIdentifier`、`CFBundleShortVersionString`、
`CFBundleVersion` は Xcode のビルド設定を参照する。バージョン／ビルド番号は
アプリターゲットの General または Build Settings で管理し、Debug と Release の
値を揃える。TestFlight に新規ビルドをアップロードするときはビルド番号を増やす
（Xcode のアップロード時の自動管理、または将来の CI/CD による一意な採番も可）。

XCTest・XCUITest の Bundle ID、TEST_HOST、TEST_TARGET_NAME は変更しない。
UI テスト専用 UserDefaults の suite 名も、実際の Bundle ID とは独立した
既存のテスト用名前空間として維持する。既存 CI は署名なしのシミュレータテストで、
TestFlight の配信署名やアップロードとは独立している。

## 初回の内部テスト

1. Apple Developer Program の有効化と使用許諾契約への同意を確認する。
2. App Store Connect の既存アプリの Bundle ID が上表と一致することを確認する。
3. Mac の Xcode で対象ブランチを開き、アプリターゲットの Signing & Capabilities
   で有料開発チーム・自動署名・Bundle ID を確認する。証明書やプロビジョニング
   プロファイルの問題がある場合は、個別に解決する（キーチェーンを初期化しない）。
4. General で Version 2.0、Build 1 を確認し、公開済み／アップロード済みの
   ビルドと衝突する場合はビルド番号を増やす。
5. 汎用 iOS 実機を実行先に選択し、Product > Archive を実行する。
6. Organizer の Distribute App から TestFlight Internal Only を選ぶ。
   署名情報と設定を確認してアップロードする。内部専用ビルドは一般公開用に提出できない。
7. App Store Connect > TestFlight で処理結果を確認し、必要な輸出コンプライアンス
   の質問にアプリの実態に沿って回答する。内部テスターグループへビルドと自分を追加する。
8. iPhone/iPad の TestFlight で招待を受け、インストールして実機確認する。

## 検証と注意事項

- PR の XCTest／XCUITest が成功してからマージする。CI はシミュレータのみで、
  実機の署名、Archive、App Store Connect の検証は別途必要。
- 別 ID で開発していた現在の開発版は新しい ID のアプリとは別物として扱われ、
  そのローカル名簿は自動移行されない。旧公開版と同じ ID のアプリが端末に
  インストールされている場合は上書き更新になり得るため、必要なデータを
  保護してから実施する。旧形式からの大規模データ移行は今回の対象外。
- TestFlight への配信と App Store への正式公開は別工程。今回はアプリの
  配信状況・ストア掲載情報・審査提出を変更しない。
- CI/CD 配信は、最初の手動配信が成功してから別 PR で整備する。
  配信用の証明書・秘密鍵・API キーはリポジトリにコミットしない。

参考: [Apple: ベータテストとリリース用の配信](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
