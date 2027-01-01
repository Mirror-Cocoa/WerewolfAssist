"""UI テストの分割設定と実行漏れ検出を検証する。"""

import unittest
from pathlib import Path

from xctest_shards import (
    GROUPS, UI_TARGET, UNIT_TARGET, arguments, assigned_tests, discover_ui_tests,
    expected_tests, verify_run,
)


def passing_log(target: str, methods: set[str]) -> str:
    """Xcode の XCTest 成功ログを模した文字列を生成する。"""
    return "\n".join(
        f"Test Case '-[{target}.{method.replace('/', ' ')}]' passed (0.1 seconds)."
        for method in sorted(methods)
    )


class XCTestShardTests(unittest.TestCase):
    def test_partition_covers_current_ui_tests_once(self):
        """現在の全 UI テストを漏れ・重複なしで分割する。"""
        discovered = discover_ui_tests(Path(__file__).resolve().parents[2] / UI_TARGET)
        groups = [expected_tests(group, discovered) for group in (*GROUPS, "dashboard")]
        self.assertEqual(set.union(*groups), discovered)
        self.assertEqual(sum(map(len, groups)), len(discovered))

    def test_new_ui_test_is_assigned_to_dashboard(self):
        """未分類の新規テストはターゲット指定と既知メソッドだけの除外で実行する。"""
        new = "NewUITests/testNewFeature"
        discovered = assigned_tests() | {new}
        self.assertEqual(expected_tests("dashboard", discovered), {new})
        self.assertIn(f"-only-testing:{UI_TARGET}", arguments("dashboard"))
        self.assertNotIn(f"-skip-testing:{UI_TARGET}/{new}", arguments("dashboard"))
        self.assertEqual(len(arguments("dashboard")), len(assigned_tests()) + 1)

    def test_unit_target_runs_all(self):
        """単体テストはメソッドの固定リストを使わない。"""
        self.assertEqual(arguments("unit"), [f"-only-testing:{UNIT_TARGET}"])
        self.assertEqual(verify_run("unit", passing_log(UNIT_TARGET, {"ExampleTests/testOne"}), set()), 1)

    def test_explicit_group_result_validation(self):
        """指定メソッド全件の成功だけを受理し、ゼロ・欠落・重複・余計な実行を拒否する。"""
        methods = GROUPS["days-hunter"]
        log = passing_log(UI_TARGET, methods)
        self.assertEqual(verify_run("days-hunter", log, methods), len(methods))
        for invalid in ("", passing_log(UI_TARGET, set(sorted(methods)[1:])), log + "\n" + log,
                        log + "\n" + passing_log(UI_TARGET, {"NewTests/testExtra"}),
                        log + "\n" + passing_log(UNIT_TARGET, {"ExampleTests/testOne"})):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                verify_run("days-hunter", invalid, methods)


if __name__ == "__main__":
    unittest.main()
