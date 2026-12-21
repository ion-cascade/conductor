import runpy
import tempfile
import unittest
import wave
from pathlib import Path

loops = runpy.run_path(str(Path(__file__).with_name('check-alchemy-loops.py')))


class LoopChecks(unittest.TestCase):
    tone = b'\x00\x00\x10' * 2
    baseline = tone * loops['FRAMES']
    once = baseline[:48000 * 6] + bytes(168000 * 6) + baseline[loops['SECOND_ZONE']:]

    def check(self, mode, direct, reopened=None):
        return loops['compare'](mode, self.baseline, direct, direct if reopened is None else reopened)

    def test_one_shot_and_restore(self):
        self.assertNotEqual(self.check(0, self.once), self.check(1, self.baseline))
        with self.assertRaisesRegex(ValueError, 'kept playing'):
            self.check(0, self.baseline)
        with self.assertRaisesRegex(ValueError, 'restore'):
            self.check(1, self.once)

    def test_recall_and_other_zone(self):
        with self.assertRaisesRegex(ValueError, 'reopened'):
            self.check(2, self.once, self.baseline)
        with self.assertRaisesRegex(ValueError, 'second zone'):
            self.check(3, self.baseline[:-1] + b'\x00')

    def test_missing_channel(self):
        with self.assertRaisesRegex(ValueError, 'channel 2'):
            self.check(4, (self.tone[:3] + bytes(3)) * 48000 + self.baseline[48000 * 6:])

    def test_waveform_relationships(self):
        check = loops['check_relationships']
        check('abbcddd')
        with self.assertRaisesRegex(ValueError, 'matching groups'):
            check('abccddd')
        with self.assertRaisesRegex(ValueError, 'matching groups'):
            check('abbcdde')
        with self.assertRaisesRegex(ValueError, 'distinct audio'):
            check('abbbddd')

    def test_crossfade_timing_both_channels_and_reset(self):
        compare = loops['compare_crossfades']
        short = self.baseline[:69600*6] + bytes(480*6) + self.baseline[70080*6:]
        def change(frame, pair):
            return short[:frame*6] + pair + short[(frame+1)*6:]
        long = change(67200, bytes(6))
        self.assertEqual(compare(self.baseline, short, long, self.baseline), [67200, 67200])
        for wrong in (short, change(64000, bytes(6)), change(67200, bytes(3) + self.tone[3:])):
            with self.assertRaisesRegex(ValueError, 'start'):
                compare(self.baseline, short, wrong, self.baseline)
        with self.assertRaisesRegex(ValueError, 'restore'):
            compare(self.baseline, short, long, short)

    def test_independent_files(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            original = path / 'baseline.wav'
            with wave.open(str(original), 'wb') as f:
                f.setparams((2, 3, 48000, 0, 'NONE', ''))
                f.writeframes(self.baseline)
            (path / 'loop0.wav').hardlink_to(original)
            with self.assertRaisesRegex(ValueError, 'reused'):
                loops['check'](path)
