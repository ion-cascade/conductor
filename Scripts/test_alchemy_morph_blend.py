import math
import runpy
import unittest
from pathlib import Path

checker = runpy.run_path(str(Path(__file__).with_name("check-alchemy-morph-blend.py")))


def stereo(left, right):
    note = bytearray(48000 * 6)
    for i in range(4800, 12000):
        v = 500000 * math.sin(2 * math.pi * 440 * 2**(-21/12) * i / 48000)
        for channel, scale in enumerate((left, right)):
            pos = i * 6 + channel * 3
            note[pos:pos+3] = round(v * scale).to_bytes(3, 'little', signed=True)
    return bytes(note) * 8


class BlendTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        gain = 0.25 * 10**(3.698 / 20)
        centre = stereo(gain, gain)
        off = stereo(0.25, 0.25)
        quarter = stereo(0.92387953, 0.38268343)
        cls.data = dict(zip(checker["NAMES"], (centre, off, off, stereo(1, 0),
                                              stereo(0.75, 0.25), quarter, quarter, centre)))

    def test_reference(self):
        checker["verify"](self.data)

    def test_missing_control_and_wrong_balance(self):
        for changed in ({"left": stereo(1, 0.01)},
                        {"quarter_off": stereo(0.25, 0.75)},
                        {"quarter_on": self.data["quarter_off"], "quarter_reopened": self.data["quarter_off"]},
                        {"centre_on": self.data["centre_off"], "restored": self.data["centre_off"]}):
            with self.subTest(case=list(changed)), self.assertRaises(ValueError):
                checker["verify"](self.data | changed)

    def test_tail_or_late_note_changed(self):
        for key in ("centre_reopened", "quarter_reopened", "restored"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                checker["verify"](self.data | {key: self.data[key][:-1] + b'X'})
        with self.assertRaises(ValueError):
            checker["verify"](self.data | {"quarter_off": self.data["quarter_off"][:-288000] + bytes(288000)})
