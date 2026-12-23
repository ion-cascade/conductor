from pathlib import Path
import runpy
import unittest

checker = runpy.run_path(str(Path(__file__).with_name("check-alchemy-delay-fat.py")))


def stereo(left, right):
    return (left.to_bytes(3, 'little', signed=True) + right.to_bytes(3, 'little', signed=True)) * 512


class DelayFatTests(unittest.TestCase):
    def setUp(self):
        a, b, c, d = [stereo(n, -n) for n in (1048576, 2097152, 4194304, 524288)]
        self.data = dict(zip(checker["NAMES"], [a, b, c, c, d, a]))

    def test_both_channels_are_measured_in_pcm24(self):
        result = checker["verify"](self.data)["difference_rms_dbfs"]
        self.assertEqual(result["first"], [-18.0618, -18.0618])
        self.assertEqual(result["both"], [-12.0412, -12.0412])

    def test_requires_each_change_in_both_channels(self):
        for key, value in (("first", self.data["original"]), ("first", self.data["both"]),
                           ("cutoff", self.data["both"]), ("first", stereo(2097152, -1048576))):
            with self.subTest(key=key), self.assertRaises(ValueError):
                checker["verify"](self.data | {key: value})

    def test_reopened_and_undo_require_all_frames(self):
        for key in ("reopened", "restored"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                checker["verify"](self.data | {key: self.data[key][:-1] + b'X'})

    def test_rejects_full_scale_and_silent_channels(self):
        for peak in (-8388608, -8388607, 8388607, 0):
            for pair in ((peak, 200000), (200000, peak)):
                with self.subTest(pair=pair), self.assertRaises(ValueError):
                    checker["verify"](self.data | {"cutoff": stereo(*pair)})
