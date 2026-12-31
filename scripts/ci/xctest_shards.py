"""XCTest の機能別分割と実行漏れ検査。未知の UI テストは dashboard に集約する。"""

import argparse
from pathlib import Path
import re
import sys

UNIT_TARGET = "HyperWerewolfSupporterTests"
UI_TARGET = "HyperWerewolfSupporterUITests"

# PR #92 の成功ログを基準に、各 UI グループの所要時間を約4分に揃える。
# dashboard は残りすべて。新しい UI テストは明示的に割り振るまでこちらで実行される。
GROUPS = {
    "co": {
        "GameFlowUITests/testCOManagement",
    },
    "days-hunter": {
        "GameFlowUITests/testDayDeathRecordingAndAdvancePreference",
        "GameFlowUITests/testHunterDiaryFromCOManagement",
        "GameFlowUITests/testResultTableFrozenHeaders",
    },
    "seat-regulation": {
        "GameFlowUITests/testRegulationCustomRosterAndBack",
        "GameFlowUITests/testSelectParticipantsAndCompleteGame",
        "ParticipantBatchUITests/testSeatDragPlacementAndReturnFromRegulation",
    },
    "participants": {
        "GameFlowUITests/testCannotStartWithoutParticipants",
        "GameFlowUITests/testMarkYourself",
        "GameFlowUITests/testRegisterParticipants",
        "ParticipantBatchUITests/testBulkNamesAndPlaceholderCancellation",
        "ParticipantBatchUITests/testFillEmptySeatsWithTemporaryPlayers",
    },
}
SHARDS = ("unit", *GROUPS, "dashboard")


def assigned_tests() -> set[str]:
    """同じ UI テストを複数グループに割り当てた誤設定を検出する。"""
    result: set[str] = set()
    for group, methods in GROUPS.items():
        if not methods or result & methods:
            raise ValueError(f"Empty or overlapping UI test group: {group}")
        result.update(methods)
    return result


def discover_ui_tests(root: Path) -> set[str]:
    """現在の XCTestCase 形式のソースから UI テストメソッドを列挙する。

    UI テストファイルの規約は「1ファイルに1つの XCTestCase」とする。
    未対応の構造を無視して成功とするより、CI を失敗させて分割方法の見直しを要求する。
    """
    discovered: set[str] = set()
    for path in sorted(root.rglob("*.swift")):
        content = path.read_text(encoding="utf-8")
        classes = re.findall(r"(?m)^\s*(?:\w+\s+)*class\s+(\w+)\s*:\s*XCTestCase\b", content)
        methods = re.findall(r"(?m)^\s*(?:\w+\s+)*func\s+(test\w*)\s*\(\s*\)", content)
        if not classes and not methods:
            continue
        if len(classes) != 1 or not methods:
            raise ValueError(f"Unsupported UI test layout: {path}")
        identifiers = {f"{classes[0]}/{method}" for method in methods}
        if len(identifiers) != len(methods) or discovered & identifiers:
            raise ValueError(f"Duplicate UI test identifier: {path}")
        discovered.update(identifiers)
    if not discovered:
        raise ValueError(f"No UI tests found in {root}")
    missing = assigned_tests() - discovered
    if missing:
        raise ValueError(f"Assigned UI tests not found: {sorted(missing)}")
    return discovered


def arguments(group: str) -> list[str]:
    """単体はターゲット全件、UI は担当分のみを指定する。新規 UI は残余グループへ入る。"""
    if group == "unit":
        return [f"-only-testing:{UNIT_TARGET}"]
    if group == "dashboard":
        return [f"-only-testing:{UI_TARGET}"] + [
            f"-skip-testing:{UI_TARGET}/{test}" for test in sorted(assigned_tests())
        ]
    return [f"-only-testing:{UI_TARGET}/{test}" for test in sorted(GROUPS[group])]


def expected_tests(group: str, discovered: set[str]) -> set[str]:
    """UI グループの期待実行集合を作る。"""
    if group == "dashboard":
        return discovered - assigned_tests()
    return GROUPS[group]


def verify_run(group: str, log: str, discovered: set[str]) -> int:
    """成功ログから実際に通った XCTest を確認し、ゼロ件・重複・実行漏れを拒否する。

    xcodebuild の終了コードに加え、XCTest の Test Case ... passed を用いて検証する。
    ログ形式変更時は、判定を緩めずに抽出ロジックを更新する。
    """
    passed = re.findall(r"Test Case '-\[(\w+)\.(\w+) (test\w*)\]' passed", log)
    expected_target = UNIT_TARGET if group == "unit" else UI_TARGET
    observed = [f"{cls}/{test}" for target, cls, test in passed if target == expected_target]
    if not observed or len(observed) != len(set(observed)):
        raise ValueError(f"{group}: no passing tests or duplicate execution: {observed}")
    if len(observed) != len(passed):
        raise ValueError(f"{group}: unexpected target in XCTest log")
    if group != "unit":
        expected = expected_tests(group, discovered)
        if set(observed) != expected:
            raise ValueError(f"{group}: missing={sorted(expected - set(observed))}, unexpected={sorted(set(observed) - expected)}")
    return len(observed)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=SHARDS)
    parser.add_argument("--ui-root", type=Path, default=Path(UI_TARGET))
    parser.add_argument("--verify-log", type=Path)
    args = parser.parse_args()
    try:
        discovered = discover_ui_tests(args.ui_root)
        if args.verify_log:
            count = verify_run(args.group, args.verify_log.read_text(encoding="utf-8"), discovered)
            print(f"Verified {args.group}: {count} passing tests")
        else:
            print("\n".join(arguments(args.group)))
    except (OSError, ValueError) as exc:
        print(f"XCTest shard validation failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
