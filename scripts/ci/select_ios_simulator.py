"""Xcode が利用可能と判断した iPhone シミュレータを選ぶ CI 用ヘルパー。"""

import json
import re
import sys
from pathlib import Path
from uuid import UUID


def eligible_ids(destinations: str) -> set[str]:
    """xcodebuild -showdestinations の利用可能欄から、実在する iOS Simulator の UUID を抽出する。

    Ineligible destinations 欄や generic/placeholder は選択対象にしない。
    """
    ids = set()
    available = re.split(r"Ineligible destinations", destinations, maxsplit=1)[0]
    for line in available.splitlines():
        if not re.search(r"platform:\s*iOS Simulator\s*,", line):
            continue
        match = re.search(r"\bid:\s*([0-9a-fA-F-]{36})(?=\s*[,}])", line)
        if match:
            try:
                ids.add(str(UUID(match.group(1))).upper())
            except ValueError:
                continue
    return ids


def select_iphone(devices: dict, supported: set[str]) -> tuple[str, str, str]:
    """利用可能な iPhone から、最新 iOS の実行先を決定する。

    Args:
        devices: simctl list devices available --json の devices 辞書。
        supported: 対象 Scheme が利用可能と判断したシミュレータの UUID 集合。
    Returns:
        シミュレータ UUID、機種名、OS バージョンの組。
    Raises:
        ValueError: 利用可能な iPhone が存在しない場合。
    """
    candidates = []
    for runtime, entries in devices.items():
        version_match = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
        if not version_match:
            continue
        version = tuple(int(n) for n in version_match.group(1).split("-"))
        for device in entries:
            name = device.get("name", "")
            udid = device.get("udid", "").upper()
            if not device.get("isAvailable") or udid not in supported:
                continue
            if not name.startswith("iPhone"):
                continue
            # 同じ OS なら起動済みの端末を優先し、それ以外は名前と UUID で安定した順序にする。
            candidates.append((version, device.get("state") == "Booted", name, udid))
    if not candidates:
        raise ValueError("対象 Scheme で使用できる iPhone シミュレータがありません。")
    version, _, name, udid = max(candidates)
    return udid, name, ".".join(map(str, version))


def main() -> int:
    """CI から渡された二つの一覧ファイルを照合し、標準出力に UUID だけを書き出す。

    選択理由は標準エラーに出力し、候補がない場合は失敗終了して後続テストを実行させない。
    """
    if len(sys.argv) != 3:
        print("Usage: select_ios_simulator.py SIMULATORS_JSON DESTINATIONS_TXT", file=sys.stderr)
        return 2
    try:
        devices = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))["devices"]
        supported = eligible_ids(Path(sys.argv[2]).read_text(encoding="utf-8"))
        udid, name, version = select_iphone(devices, supported)
    except (OSError, KeyError, ValueError) as err:
        print(f"Simulator selection failed: {err}", file=sys.stderr)
        return 1
    print(f"Selected {name} (iOS {version}): {udid}", file=sys.stderr)
    print(udid)
    return 0


if __name__ == "__main__":
    sys.exit(main())
