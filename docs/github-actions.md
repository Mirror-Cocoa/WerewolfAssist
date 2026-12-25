# GitHub Actions での XCTest 自動実行

## 目的

これまで Xcode の ⌘U で手動実行していた XCTest（ユニットテスト39件、XCUITest 2件）を、コード変更時にも自動実行する。Mac を操作していない間も GitHub の macOS ランナーがシミュレータ上でテストする。

## いつ実行するか

- `modernization` をベースにする Pull Request の作成・追加コミット・再オープン・レビュー準備完了時（Draft PR も対象）。
- `modernization` に push したとき（PR のマージ後も対象）。
- PR のない作業ブランチへの push は対象外。初期運用では無関係な古いブランチを対象にしない。

現状のデフォルトブランチは `Hyper_Gecco` のため、今回は手動の `workflow_dispatch` を設けない。Actions 画面の既存実行から Re-run jobs が使える。

## 検証の流れ

~~~mermaid
flowchart TD
    PR["PR作成・更新／modernizationへのpush"] --> Runner["GitHubのmacOSランナー"]
    Runner --> Checkout["対象コミットの取得"]
    Checkout --> Sim["Xcode対応のiPhoneシミュレータ選択"]
    Sim --> Test["xcodebuild test"]
    Test -->|成功| Pass["緑のチェック"]
    Test -->|失敗| Fail["赤のチェック"]
    Pass --> Logs["結果・ログの保存"]
    Fail --> Logs
~~~

- Workflow: [ios-ci.yml](../.github/workflows/ios-ci.yml)
- Xcode 共有 Scheme: `HyperWerewolfSupporter`
- macOS ランナー: `macos-26`。イメージ内の既定 Xcode を使い、実際のバージョンと対応端末をログに記録する。Xcode 27.3 固定ではない。
- シミュレータ選択ヘルパー: `scripts/ci/select_ios_simulator.py`。実在し、利用可能かつ Scheme の実行先として列挙された iPhone のうち最新 iOS を使用する。選択ロジックの Python テスト4件も実行する。
- 署名・配布はしない。`CODE_SIGNING_ALLOWED=NO` を CI コマンド内でのみ指定し、既存の実機署名設定や Apple Account に影響を与えない。
- XCTest の件数をワークフローにハードコードしない。新しいテストを共有 Scheme に追加すれば対象になる。XCUITestも同じ Scheme とシミュレータで実行する。
- ジョブが失敗しても（キャンセル以外）、ログ・テスト結果（生成された場合の `.xcresult`）を `ios-test-results` として7日間保存する。
- 標準 GitHub ホストランナーによる公開リポジトリの実行は無料。非公開化や有料ランナーへの変更時は課金条件を見直す。

## 結果を見る（スマホ・Macのどちらでも）

1. [GitHub Actions](https://github.com/Mirror-Cocoa/WerewolfAssist/actions) を開く。
2. `iOS CI` の対象コミットの実行、または PR の Checks を選択する。
3. `XCTest (iOS Simulator)` の結果を確認する。
4. 失敗時は `Build and run XCTest` のログを開く。環境選択に失敗した場合はその前のステップを開く。
5. 実行の Summary にある Artifacts から `ios-test-results` を取得する。`xcodebuild.log`、`destinations.txt`、`test-summary.json`（生成できた場合）、`TestResults.xcresult`（生成された場合）が主な確認対象。`.xcresult` は Mac で Xcode から開く。

初回は GitHub Actions が有効であること、組織やリポジトリのポリシーで公式 Actions が許可されていることを確認する。外部コントリビューターの PR は GitHub の承認設定に従う。

## 安全に運用する設計

Secrets や Apple Developer の証明書を追加しない。PR のコードは標準ランナーで実行し、トークン権限は contents: read、checkout の資格情報の永続化は無効。使う公式 Action はリリースのコミット SHA で固定する。同じ PR への追加コミット時は古い実行を止め、1ジョブ30分で打ち切る。

テスト失敗を隠さないため、bash の pipefail を使う。xcodebuild が失敗したらジョブも失敗する。Artifact の有無ではなくチェック結果で成功を判断する。

## 今後

- 初回 CI が成功することを確認してから、必要なら `modernization` に必須チェックを設定する（今回、自動マージやブランチ保護の設定変更はしない）。
- CI が緑でも実機での SwiftUI の見た目・ドラッグ操作・バックグラウンド復帰は別途確認する。UIテストの対象と実行方法は [XCUITest](ui-tests.md) を参照。
- TestFlight / App Store Connect への配布（CD）や実機テストの自動化は別工程。
- CI の Xcode/SDK と実機開発環境のバージョンが異なることがある。対応が必要になったら実行イメージを見直す。

公式情報:
- [GitHub-hosted runners reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- [GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- [macOS 26 runner image](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)
