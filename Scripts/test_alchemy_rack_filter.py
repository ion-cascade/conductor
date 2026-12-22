from pathlib import Path
import runpy
import unittest

checker = runpy.run_path(str(Path(__file__).with_name("check-alchemy-rack-filter.py")))


class RackFilterTests(unittest.TestCase):
    def test_slot_requires_matching_owner_table_and_types(self):
        rows = ["EffectRack = 0", "EffectSlot = 1", "EffectType = 5", "ExtraData = n/a",
                "AutomatableParams = 4", "NonAutomatableParams = 3",
                "FilCut = 0.5500", "FilRes = 0.8000", "FilDrive = 0.0000", "FilMix = 1.0000",
                "FilType = 4", "FilVer = 0.000", "FilFat = 1.000"]
        check = checker["check_slot"]
        check(rows, 4, True)
        for changed in (rows + rows, rows + rows[-1:], rows[:-1],
                        rows[:-2] + ["FilVer = 1.000", rows[-1]],
                        rows[:-3] + ["EffectRack = 2", "EffectSlot = 1"] + rows[-3:],
                        rows[:1] + ["EffectSlot = 2"] + rows[2:]):
            with self.assertRaises(ValueError):
                check(changed, 4, True)
        for number, fat in ((4, False), (21, True)):
            with self.assertRaises(ValueError):
                check(rows, number, fat)

    def test_neither_comparison_accepts_an_incomplete_reset(self):
        for negative in (True, False):
            with self.assertRaisesRegex(ValueError, "Incomplete comparison"):
                checker["check"]({"base": [], "fat": []}, negative)

    def test_audio_must_distinguish_type_and_restore_the_baseline(self):
        def renders(a, b):
            return [{"pcm": a}, {"pcm": b}]
        identical = renders("a", "a")
        positive = dict(base=identical, type=renders("b", "b"), reset=identical)
        check = checker["check_pcm"]
        check(positive, False)
        check(dict(base=identical, fat=identical, reset=identical), True)
        for change in (dict(type=identical), dict(reset=renders("b", "b")),
                       dict(type=renders("b", "c"))):
            with self.assertRaises(ValueError):
                check({**positive, **change}, False)
        with self.assertRaises(ValueError):
            check(dict(base=identical, fat=renders("b", "b"), reset=identical), True)

    def test_extended_comparison_needs_all_four_distinct_sounds(self):
        def renders(value):
            return [{"pcm": value}, {"pcm": value}]
        plan = checker["EXTENDED"]
        self.assertEqual(set(plan), {"base", "reset", "type36", "type29", "type28", "type34"})
        reports = {name: renders(str(number)) for name, (number, _) in plan.items()}
        checker["check_pcm"](reports, False)
        with self.assertRaisesRegex(ValueError, "Indistinguishable"):
            checker["check_pcm"]({**reports, "type34": reports["type29"]}, False)
        with self.assertRaisesRegex(ValueError, "Incomplete comparison"):
            checker["check"]({k: [] for k in plan if k != "type28"}, extended=True)

    def test_render_receipt_requires_same_path_and_measured_peak(self):
        check = checker["check_receipt"]
        original = "/first/Conductor Echo.logicx"
        metrics = {"peak_dbfs": -13.65089}
        check(original, original, -13.651, metrics)
        with self.assertRaisesRegex(ValueError, "project path"):
            check("/other/Conductor Echo.logicx", original, -13.651, metrics)
        for peak in (-13.653, -13.649, float("nan")):
            with self.assertRaisesRegex(ValueError, "peak"):
                check(original, original, peak, metrics)
