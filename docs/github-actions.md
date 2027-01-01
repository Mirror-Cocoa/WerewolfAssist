# GitHub Actions での XCTest 自動実行

## 目的

これまで Xcode の ⌘U で手動実行していた XCTest を、コード変更時にも自動実行する。Mac を操作していない間も GitHub の macOS ランナーがシミュレータ上でテストする。

## いつ実行するか

- `modernization` をベースにする Pull Request の作成・追加コミット・再オープン・レビュー準備完了時（Draft PR も対象）。
- `modernization` に push したとき（PR のマージ後も対象）。
- PR のない作業ブランチへの push は対象外。初期運用では無関係な古いブランチを対象にしない。

現状のデフォルトブランチは `Hyper_Gecco` のため、今回は手動の `workflow_dispatch` を設けない。Actions 画面の既存実行から Re-run jobs が使える。

## 検証の流れ

~~~mermaid
flowchart TD
    PR["PR作成・更新／modernizationへのpush"] --> Matrix["macOSランナー6ジョブ（並行）"]
    Matrix --> Unit["単体 全件"]
    Matrix --> UI["UI 5グループ"]
    Unit --> Gate["XCTest (iOS Simulator)"]
    UI --> Gate
    Gate -->|全成功| Pass["緑のチェック"]
    Gate -->|失敗・中止等| Fail["赤のチェック"]
    Matrix --> Logs["グループ別 結果・ログ"]
~~~

- Workflow: [ios-ci.yml](../.github/workflows/ios-ci.yml)
- Xcode 共有 Scheme: `HyperWerewolfSupporter`
- macOS ランナー: `macos-26`。イメージ内の既定 Xcode を使い、実際のバージョンと対応端末をログに記録する。Xcode 27.3 固定ではない。
- シミュレータ選択ヘルパー: `scripts/ci/select_ios_simulator.py`。実在し、利用可能かつ Scheme の実行先として列挙された iPhone のうち最新 iOS を使用する。選択ロジックとテスト分割の Python テストも実行する。
- 署名・配布はしない。`CODE_SIGNING_ALLOWED=NO` を CI コマンド内でのみ指定し、既存の実機署名設定や Apple Account に影響を与えない。
- 単体テストはターゲット全件を実行する。UI は `scripts/ci/xctest_shards.py` で明示分割し、未分類のテストは残り全件の dashboard グループへ自動的に含める。新規 UI テスト追加時は原則として同じ規約（1ファイル1 XCTestCase）を維持する。
- UI ソースのテスト一覧と、実際に成功したメソッドの一覧を全グループで照合する。重複・未実行・0件の成功を拒否し、単体も0件なら失敗する。
- 各ジョブは独立した macOS とシミュレータを使用する。ジョブ内の XCUITest は `-parallel-testing-enabled NO` で従来どおり順次実行する。
- ジョブが失敗しても（キャンセル以外）、ログ・テスト結果（生成された場合の `.xcresult`）を `ios-test-results-<グループ>-attempt-<実行回>` として7日間保存する。
- 標準 GitHub ホストランナーによる公開リポジトリの実行は無料。非公開化や有料ランナーへの変更時は課金条件を見直す。

## 結果を見る（スマホ・Macのどちらでも）

1. [GitHub Actions](https://github.com/Mirror-Cocoa/WerewolfAssist/actions) を開く。
2. `iOS CI` の対象コミットの実行、または PR の Checks を選択する。
3. `XCTest (iOS Simulator)` の結果を確認する。
4. 失敗時は失敗したグループの `Build for XCTest` / `Run XCTest group` / `Verify executed tests` のログを開く。環境選択に失敗した場合はその前のステップを開く。
5. Summary の Artifacts から該当グループを取得する。`build.log`、`boot.log`、`xcodebuild.log`、`timings.txt`、`test-selection.txt`、`test-summary.json`（生成できた場合）、`TestResults.xcresult`（生成された場合）が主な確認対象。`.xcresult` は Mac の Xcode から開く。
6. 失敗したジョブだけの Re-run failed jobs を利用できる。全グループの成功が最終チェックに必要で、失敗時に他グループを打ち切らない。

初回は GitHub Actions が有効であること、組織やリポジトリのポリシーで公式 Actions が許可されていることを確認する。外部コントリビューターの PR は GitHub の承認設定に従う。

## 安全に運用する設計

Secrets や Apple Developer の証明書を追加しない。PR のコードは標準ランナーで実行し、トークン権限は contents: read、checkout の資格情報の永続化は無効。使う公式 Action はリリースのコミット SHA で固定する。同じ PR への追加コミット時は古い実行を止め、1ジョブ30分で打ち切る。

テスト失敗を隠さないため、bash の pipefail を使う。xcodebuild が失敗したらジョブも失敗する。従来のチェック名 `XCTest (iOS Simulator)` の集約ジョブは、全グループの成功だけを認める。Artifact の有無や一部テストの成功ではマージ可と判断しない。

## 分割と性能評価（#94）

成功したPR #92の [CI](https://github.com/Mirror-Cocoa/WerewolfAssist/actions/runs/52933066099) を基準に、単体92件とUI15件を下記のように分ける。表の時間は過去ログの各テストケースの合計であり、新CIの壁時計時間ではない。

| グループ | ケース数（基準） | テストケース合計 |
| --- | ---: | ---: |
| unit | 92 | 約6秒 |
| co | 1 | 約257秒 |
| days-hunter（吊り噛み・狩人日記・固定見出し） | 3 | 約252秒 |
| seat-regulation（初期配置・配役） | 3 | 約262秒 |
| participants（名簿・仮名） | 5 | 約248秒 |
| dashboard（残り全件、画面確認・タイマーなど） | 3 | 約228秒 |

UI の順次実行は約1,248秒だったため、各グループを約4分に揃え、同時にランナーが確保できた場合の全体時間10分前後を目標とする。現時点では新方式による短縮効果は未計測。各ジョブの build-for-testing・bootstatus・test-without-building の所要時間を保存し、Actions の開始/終了・キュー時間も併せて比較する。

初期段階は同じランナー内のビルド成果物を使用し、他のランナーとの共有は見送る。複数ランナーの Xcode・アーキテクチャや xctestrun のパスが異なることによる不安定化を避け、転送/展開時間を含めて後から比較する。並列化は壁時計を短縮できても、使用する macOS ランナーの合計時間は増える可能性がある。#94 で数回の結果を比較して、グループ数やビルド共有を見直す。

## 今後

- 初回 CI が成功することを確認してから、必要なら `modernization` に必須チェックを設定する（今回、自動マージやブランチ保護の設定変更はしない）。
- CI が緑でも実機での SwiftUI の見た目・ドラッグ操作・バックグラウンド復帰は別途確認する。UIテストの対象と実行方法は [XCUITest](ui-tests.md) を参照。
- TestFlight / App Store Connect への配布（CD）や実機テストの自動化は別工程。
- CI の Xcode/SDK と実機開発環境のバージョンが異なることがある。対応が必要になったら実行イメージを見直す。

公式情報:
- [GitHub-hosted runners reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- [GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- [macOS 26 runner image](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)
