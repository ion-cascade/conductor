import importlib.util
from pathlib import Path
import runpy
import tempfile
import unittest
import wave

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-restricted-audio.py')))


class RestrictedAudio(unittest.TestCase):
    def test_inventory_includes_historical_and_current(self):
        rows = audit['restricted']()
        self.assertEqual(len(rows), 61)
        self.assertEqual(sum('wav_files' in row for row in rows.values()), 7)
        self.assertEqual(len({r['preset'] for r in rows.values()}), 61)

    def test_missing_extra_or_wrong_revision_rejected_before_read(self):
        index = dict.fromkeys(audit['restricted'](), ['a', 'b'])
        index['other'] = ['a', 'b']
        for n in (62, 61, 60):
            with self.assertRaisesRegex(ValueError, '61 original'):
                audit['replay'](index)
            del index[next(iter(index))]

    @unittest.skipUnless(importlib.util.find_spec('numpy'), 'NumPy required for spectral checks')
    def test_quiet_but_identical_is_still_restricted(self):
        import numpy as np
        frames = np.arange(384000)
        x = np.rint(np.sin(2*np.pi*80*frames/48000)*4096).astype('<i4')
        y = np.rint(np.sin(2*np.pi*250*frames/48000)*3072).astype('<i4')
        data = np.stack([x, y], axis=1).view(np.uint8).reshape(-1, 2, 4)[:, :, :3].tobytes()
        expected, _ = audit['pair']['analyze_pcm'](data)
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)/'case.wav'
            with wave.open(str(path), 'wb') as out:
                out.setparams((2, 3, 48000, 384000, 'NONE', ''))
                out.writeframes(data)
            result = audit['diagnose'](path, expected)
            self.assertTrue(result['near_silent'])
            self.assertIsNone(result['first_active'])
            self.assertEqual(result['active_frames'], 0)
            self.assertEqual(result['top_two_hz'], [80, 250])
            self.assertEqual(result['top_two_hz_by_second'], [[80, 250]]*8)
            self.assertGreater(result['mean_square_below_100_lr'][0][0], 1e-8)
            self.assertLess(result['mean_square_below_100_lr'][0][1], 1e-14)
            self.assertGreater(result['mean_square_from_100_lr'][0][1], 1e-8)
            with self.assertRaisesRegex(ValueError, 'Wrong original PCM'):
                audit['diagnose'](path, dict(expected, pcm='0'*64))
            with self.assertRaisesRegex(ValueError, 'historical WAV'):
                audit['diagnose'](path, expected, '0'*64)

    @unittest.skipUnless(importlib.util.find_spec('numpy'), 'NumPy required for signal checks')
    def test_stereo_gain_shift_and_changed_release_are_distinct(self):
        import numpy as np
        compare = audit['signal_difference']
        x = np.zeros((2048, 2))
        x[10, 1] = .25
        x[100, 0] = -.125
        self.assertIsNone(compare(x, x)['first_change'])
        self.assertEqual(compare(x, .75*x)['residual_max_lsb'], 0)
        y = np.roll(x, 512, axis=0)
        self.assertEqual(compare(x, y)['exact_delay'], 512)
        self.assertEqual(compare(y, x)['exact_delay'], -512)
        self.assertIsNone(compare(x, np.roll(x, 513, axis=0))['exact_delay'])
        y[-1, 0] = .01
        self.assertIsNone(compare(x, y)['exact_delay'])
        x[-1, 0] = .01
        y[-1, 0] = 0
        self.assertIsNone(compare(x, y)['exact_delay'])
        self.assertGreater(compare(x, y)['residual_max_lsb'], 2)
