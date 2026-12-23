import math
import runpy
import tempfile
import unittest
import wave
from pathlib import Path


voices = runpy.run_path(str(Path(__file__).with_name('check-alchemy-voices.py')))


class VoiceBounces(unittest.TestCase):
    def test_priority_orders(self):
        expected = voices['expected_notes']
        self.assertEqual(expected((57, 64, 60), 3, True), (48, 57, 69, 88))
        self.assertEqual(expected((60, 53, 57), 3, True), (45, 60, 65, 84))
        self.assertEqual(len(set(expected((60, 53, 57), 3, False))), 12)

    def test_priority_at_capacity(self):
        newest, oldest = (list(voices['windows'](mode)) for mode in ('newest', 'oldest'))
        self.assertEqual(newest[0], oldest[0])
        self.assertEqual(oldest[1][1], tuple(range(48, 80)))
        self.assertEqual(newest[1][1], tuple(range(49, 81)))

    def test_each_tone_required_without_other_voices(self):
        count = voices['FRAMES']
        window = voices['check_window']
        def sine(hz):
            return [0.1 * math.sin(2 * math.pi * hz * n / 48000) for n in range(count)]
        a, b, c = (sine(hz) for hz in (220, 440, 880))
        pair = [x + y for x, y in zip(a, b)]
        self.assertAlmostEqual(window(pair, (57, 69)), 1, places=3)
        for samples in (a, b, [x + y for x, y in zip(pair, c)], [0] * count, [1] * count, pair[:-1]):
            with self.assertRaises(ValueError):
                window(samples, (57, 69))

    def test_initialized_control_requires_each_saw_note(self):
        windows = list(voices['windows']('control'))
        self.assertEqual(windows, [(14400, (48,)), (225600, (52,)), (297600, (55,))])
        check = voices['check_saw_window']
        for _, (note,) in windows:
            hz = 440 * 2**((note - 69) / 12)
            phases = [(n * hz / 48000 + 0.37) % 1 for n in range(voices['FRAMES'])]
            saw = [0.1 * (2 * phase - 1) for phase in phases]
            sine = [0.1 * math.sin(2 * math.pi * phase) for phase in phases]
            self.assertGreater(check(saw, note), 0.8)
            with self.assertRaises(ValueError):
                check(saw, note + 1)
            bleed = [x + 0.08 * math.sin(n * math.pi / 60) for n, x in enumerate(saw)]
            for bad in (sine, bleed, saw[:-1], [0] * len(saw), [1] * len(saw)):
                with self.assertRaises(ValueError):
                    check(bad, note)

    def test_right_channel_is_independently_required(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'one-sided.wav'
            with wave.open(str(path), 'wb') as out:
                out.setparams((2, 3, 48000, 384000, 'NONE', ''))
                cycle = bytearray()
                for n in range(4800):
                    value = sum(math.sin(2 * math.pi * hz * n / 48000) for hz in (110, 220, 440, 880))
                    cycle.extend(int(500000 * value).to_bytes(3, 'little', signed=True))
                    cycle.extend(bytes(3))
                out.writeframes(cycle * 80)
            with self.assertRaisesRegex(ValueError, 'channel 2'):
                voices['check'](path, 'priority')
