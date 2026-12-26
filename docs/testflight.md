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
（Xcode のアップロード時の自動管理、または Xcode Cloud の自動採番を利用する）。

XCTest・XCUITest の Bundle ID、TEST_HOST、TEST_TARGET_NAME は変更しない。
UI テスト専用 UserDefaults の suite 名も、実際の Bundle ID とは独立した
既存のテスト用名前空間として維持する。既存 CI は署名なしのシミュレータテストで、
TestFlight の配信署名やアップロードとは独立している。

## 輸出コンプライアンス

アプリ本体の `Info.plist` に Boolean 型で `ITSAppUsesNonExemptEncryption = false`
を設定する。現在のアプリのソースコードとプロジェクト設定では、独自の暗号化処理や
外部の暗号化ライブラリを使用していないことを確認しているため、Apple の定義に沿って
非免除の暗号化を使用しないと宣言し、アップロードごとの質問を省略する。
将来、通信・暗号化機能や外部ライブラリを追加する場合は、実際の配布内容を確認し、
この宣言を再評価する。実際のアーカイブでの設定反映は初回 CD で検証する。

参考: [Apple: ITSAppUsesNonExemptEncryption](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption)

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

## Xcode Cloud による内部配信 (CD)

手動での TestFlight 2.0 (1) の配信・インストール確認は完了済み。
2026-12-26 に App Store Connect の Xcode Cloud で以下のワークフローを設定した。
初回の CD 配信は本変更のマージ後に検証する。

| 設定 | 値 |
| --- | --- |
| ワークフロー | `TestFlight CD` |
| 開始条件 | 手動開始（`modernization` を選択） |
| プロジェクト／スキーム | `HyperWerewolfSupporter.xcodeproj`／`HyperWerewolfSupporter` |
| アクション | Archive - iOS |
| 配信準備 | TestFlight（内部テストのみ） |
| ポストアクション | TestFlight 内部テスト - iOS |
| 成果物 | Archive - iOS |
| 内部グループ | App Store Connect Users |

1. PR の GitHub Actions の CI 成功を確認し、レビューして `modernization` にマージする。
2. マージ後の CI 成功を確認する。
3. App Store Connect > Xcode Cloud > ビルド > ビルドを開始を選び、
   `TestFlight CD` と `modernization` を指定する。
4. Xcode Cloud のアーカイブ・配信処理の完了を確認する。
5. TestFlight に新しいビルドが追加され、輸出コンプライアンスの質問が不要であること、
   内部テスターに配信されること、実機で更新・起動できることを確認する。

Xcode Cloud は配信用ビルド番号を自動採番する。既存の手動配信 2.0 (1) と
重複しない番号（2 以上）であることを初回 CD の前に確認する。
衝突する場合は Xcode Cloud > 設定 > ビルド番号 で次の番号を調整する。
プロジェクト内の現在のビルド番号は本変更では変更しない。

初回の CD 検証後、必要に応じて開始条件に `modernization` のブランチ変更を追加できる。
ただし GitHub Actions と Xcode Cloud は独立して起動するため、その設定だけでは
マージ後の CI の成功を待たずに配信され得る。マージ後の CI 成功まで配信条件に
含めたい場合は、引き続き手動開始するか、別途 CI 成功を条件とする起動方法を設計する。

参考:
- [Apple: Xcode Cloud の開始条件](https://developer.apple.com/documentation/xcode/configuring-start-conditions)
- [Apple: Xcode Cloud のビルド番号](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds)

## 検証と注意事項

- PR の XCTest／XCUITest が成功してからマージする。CI はシミュレータのみで、
  実機の署名、Archive、App Store Connect の検証は別途必要。
- 別 ID で開発していた現在の開発版は新しい ID のアプリとは別物として扱われ、
  そのローカル名簿は自動移行されない。旧公開版と同じ ID のアプリが端末に
  インストールされている場合は上書き更新になり得るため、必要なデータを
  保護してから実施する。旧形式からの大規模データ移行は今回の対象外。
- TestFlight への配信と App Store への正式公開は別工程。今回はアプリの
  配信状況・ストア掲載情報・審査提出を変更しない。
- GitHub Actions を CI、Xcode Cloud を内部配信用 CD として運用する。
  配信用の証明書・秘密鍵・API キーはリポジトリにコミットしない。

参考: [Apple: ベータテストとリリース用の配信](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
