import math
import runpy
import unittest
from pathlib import Path

checker = runpy.run_path(str(Path(__file__).with_name("check-alchemy-round-robin.py")))


def signal(left, right):
    data = bytearray(384000 * 6)
    starts = range(2400, 384000, 48000) if len(left) == 8 else (2400, 218400, 290400)
    for ch, tones in enumerate((left, right)):
        for start, hz in zip(starts, tones):
            for n in range(7200):
                pos = (start+n)*6 + ch*3
                value = int(500000 * math.sin(2*math.pi*hz*n/48000))
                data[pos:pos+3] = value.to_bytes(3, 'little', signed=True)
    return data


class RotationTests(unittest.TestCase):
    def test_requires_correct_order_in_both_channels(self):
        note_order = [330, 440*2**(4/12), 220*2**(7/12)]
        baseline = signal(note_order, note_order)
        self.assertEqual(checker["verify"](baseline, "231"), [[330.0], [554.365], [329.628]])
        for order in ("312", "221", "11", "1", "12", "12345", "both", "merged"):
            with self.subTest(order=order), self.assertRaises(ValueError):
                checker["verify"](baseline, order)
        for altered in ([220, note_order[1], 330 * 2**(7/12)], [330, 0, note_order[2]]):
            with self.assertRaises(ValueError):
                checker["verify"](signal(note_order, altered), "231")

    def test_two_group_wrap(self):
        notes = [220, 330*2**(4/12), 220*2**(7/12)]
        self.assertEqual(checker["verify"](signal(notes, notes), "12"),
                         [[220.0], [415.774], [329.628]])

    def test_requires_all_four_steps_and_repeat(self):
        notes = [550, 220, 330, 440] * 2
        self.assertEqual(checker["verify"](signal(notes, notes), "4123", eight=True), [[n] for n in notes])
        for position in (3, 4, 7):
            wrong = list(notes)
            wrong[position] = notes[position - 1]
            with self.subTest(position=position), self.assertRaises(ValueError):
                checker["verify"](signal(wrong, notes), "4123", eight=True)
