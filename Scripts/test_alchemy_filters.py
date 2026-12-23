import runpy
import tempfile
import unittest
import wave
from pathlib import Path

filters = runpy.run_path(str(Path(__file__).with_name('check-alchemy-filters.py')))
compare = filters['compare']


def stereo(left, right):
    return b''.join((v * sign).to_bytes(3, 'little', signed=True)
                    for sign in (1, -1) for v in (left, right))


class FilterChecks(unittest.TestCase):
    def setUp(self):
        self.base, self.main, self.both, self.source = [stereo(n, n) for n in (1000, 2000, 4000, 3000)]

    def test_render_format_and_truncation(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'render.wav'
            for rate in (44100, 48000):
                with wave.open(str(path), 'wb') as wav:
                    wav.setparams((2, 3, rate, 0, 'NONE', 'not compressed'))
                    pcm = self.base * (filters['FRAMES'] // 2)
                    wav.writeframes(pcm)
                if rate != 48000:
                    with self.assertRaisesRegex(ValueError, '48 kHz'):
                        filters['load'](path)
                else:
                    self.assertEqual(filters['load'](path), pcm)
                    path.write_bytes(path.read_bytes()[:-6])
                    with self.assertRaisesRegex(ValueError, 'truncated'):
                        filters['load'](path)

    def test_independent_switches(self):
        compare(self.base, self.main, self.both, self.both, self.source, self.base)

    def test_recall_and_reset(self):
        for reopened, reset in [(self.main, self.base), (self.both, self.source)]:
            with self.assertRaisesRegex(ValueError, 'Reopen or reset'):
                compare(self.base, self.main, self.both, reopened, self.source, reset)

    def test_insufficient_difference(self):
        for main, source, reason in [(self.base, self.source, 'Main'), (self.main, self.both, 'Main'),
                                     (self.main, stereo(3000, 1001), 'Source.*channel 2'),
                                     (stereo(0, 2000), self.source, 'missing'),
                                     (self.main, stereo(3000, 8388607), 'Clipped')]:
            with self.assertRaisesRegex(ValueError, reason):
                compare(self.base, main, self.both, self.both, source, self.base)

    def test_single_control(self):
        single = filters['compare_single']
        single(self.base, self.main, self.main, self.base)
        for edit, recall, reset, reason in [
            (self.main, self.base, self.base, 'Reopen'),
            (self.main, self.main, self.main, 'reset'),
            (self.base, self.base, self.base, 'difference'),
            (stereo(2000, 1000), stereo(2000, 1000), self.base, 'channel 2'),
        ]:
            with self.assertRaisesRegex(ValueError, reason):
                single(self.base, edit, recall, reset)
