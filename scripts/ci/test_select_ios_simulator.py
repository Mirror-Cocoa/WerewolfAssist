"""ランナーの機種・OS が変わっても選択ロジックが壊れないことを確認する。"""

import unittest

from select_ios_simulator import eligible_ids, select_iphone

FIRST = "11111111-1111-1111-1111-111111111111"
SECOND = "22222222-2222-2222-2222-222222222222"
THIRD = "33333333-3333-3333-3333-333333333333"
FOURTH = "44444444-4444-4444-4444-444444444444"


def device(name: str, udid: str, available: bool = True, state: str = "Shutdown") -> dict:
    """simctl の端末情報を模した独立したテストデータを生成する。"""
    return {"name": name, "udid": udid, "isAvailable": available, "state": state}


class SimulatorSelectionTests(unittest.TestCase):
    def test_eligible_ids_excludes_ineligible_and_placeholder(self):
        """実行できない端末、実機、generic destination は UUID の抽出対象外とする。"""
        text = f"""
Available destinations for the "HyperWerewolfSupporter" scheme:
    {{ platform:iOS Simulator, arch:arm64, id:{FIRST}, OS:26.5, name:iPhone 17 }}
    {{ platform:iOS Simulator, id:dvtdevice-DVTiOSDeviceSimulatorPlaceholder-iphonesimulator:placeholder, name:Any iOS Simulator Device }}
    {{ platform:iOS, id:{SECOND}, name:iPhone }}
Ineligible destinations for the "HyperWerewolfSupporter" scheme:
    {{ platform:iOS Simulator, id:{THIRD}, OS:27.0, name:iPhone 18 }}
"""
        self.assertEqual(eligible_ids(text), {FIRST})

    def test_selects_newest_supported_iphone(self):
        """OS 番号を数値として比較し、対象 Scheme で利用可能な最新 iPhone を選ぶ。"""
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-26-9": [device("iPhone 17", FIRST)],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-10": [
                device("iPhone 17 Pro", SECOND),
                device("iPad", THIRD),
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-27-0": [device("iPhone 18", FOURTH)],
        }
        self.assertEqual(select_iphone(devices, {FIRST, SECOND, THIRD}), (SECOND, "iPhone 17 Pro", "26.10"))

    def test_prefers_booted_device_at_same_version(self):
        """同じ iOS なら起動済み端末を選び、初期化の待ち時間を抑える。"""
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
                device("iPhone 17", FIRST, state="Booted"),
                device("iPhone 17 Pro", SECOND),
            ]
        }
        self.assertEqual(select_iphone(devices, {FIRST, SECOND})[0], FIRST)

    def test_no_usable_iphone_fails(self):
        """利用可能かつ Scheme に適合する iPhone がなければ明示的に失敗する。"""
        devices = {
            "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
                device("iPhone 17", FIRST, available=False),
                device("iPhone 17 Pro", SECOND),
                device("iPad", THIRD),
            ]
        }
        with self.assertRaises(ValueError):
            select_iphone(devices, {FIRST, THIRD})


if __name__ == "__main__":
    unittest.main()
