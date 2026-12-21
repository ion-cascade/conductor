import runpy
import unittest
from pathlib import Path

compare = runpy.run_path(str(Path(__file__).with_name("check-alchemy-groups.py")))["compare"]


class SampleGroupTests(unittest.TestCase):
    def setUp(self):
        attack = b'\x00\x40\x00' * 2 + bytes(6 * 216000)
        full = bytearray(attack)
        full[192000*6:192100*6] = b'\x00\x10\x00' * 200
        self.args = dict(original=attack, merged=attack, native=full, split=full,
                         reopened=full, muted=attack, undo=attack)

    def test_timing_in_both_channels(self):
        result = compare(**self.args)
        self.assertEqual([(r['first_frame'], r['last_frame']) for r in result], [(192000, 192099)] * 2)

    def test_rejects_substitution_or_missing_release(self):
        for key in ("native", "reopened", "muted", "undo"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                compare(**{**self.args, key: self.args["split" if key in ("muted", "undo") else "original"]})

    def test_rejects_one_channel_leak_outside_note_off(self):
        for frame in (1000, 216000):
            with self.subTest(frame=frame), self.assertRaises(ValueError):
                changed = bytearray(self.args["muted"])
                changed[6 * frame + 3] = 1
                compare(**{**self.args, "muted": changed})
