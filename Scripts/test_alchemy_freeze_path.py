import importlib.util
from pathlib import Path
import runpy
import struct
import tempfile
import unittest
import wave

probe = runpy.run_path(str(Path(__file__).with_name('check-alchemy-freeze-path.py')))


@unittest.skipUnless(importlib.util.find_spec('numpy'), 'NumPy required for PCM checks')
class FreezePath(unittest.TestCase):
    def test_alignment_and_noise_floor(self):
        import numpy as np
        compare = probe['compare']
        x = np.zeros((probe['FRAMES'], 2))
        x[3, 1] = .25
        y = x.copy()
        y[3, 1] -= 1/8388608
        self.assertEqual(compare(x, y)['max_residual_lsb'], 1)
        for other in (np.zeros_like(x), np.roll(x, 1, axis=0), x[:, ::-1], x*.99, x[:-1]):
            with self.assertRaises(ValueError):
                compare(x, other)

    def test_native_float_and_pcm24_have_independent_silence_control(self):
        n = probe['FRAMES']
        with tempfile.TemporaryDirectory() as d:
            source, stereo, muted = (Path(d)/name for name in ('source.aif', 'out.wav', 'mute.wav'))
            comm = struct.pack('>HIH10s4s', 2, n+1, 32, bytes.fromhex('400eac44000000000000'), b'fl32')
            audio = bytes(8) + struct.pack('>ff', -.25, .5) + bytes(8*n)
            content = (b'AIFCCOMM'+struct.pack('>I', len(comm))+comm+
                       b'SSND'+struct.pack('>I', len(audio))+audio)
            source.write_bytes(b'FORM'+struct.pack('>I', len(content))+content)
            for path, first in ((stereo, bytes.fromhex('0000e0000040')), (muted, bytes(6))):
                with wave.open(str(path), 'wb') as w:
                    w.setparams((2, 3, 44100, n, 'NONE', ''))
                    w.writeframes(first + bytes((n-1)*6))
            row = probe['audit'](source, stereo, muted)
            self.assertIs(row['factory_qualified'], False)
            self.assertEqual(row['active_frames'], [1, 1])
            with self.assertRaisesRegex(ValueError, 'Mute control'):
                probe['audit'](source, stereo, stereo)
            source.write_bytes(source.read_bytes()[:-1])
            with self.assertRaisesRegex(ValueError, 'intact'):
                probe['audit'](source, stereo, muted)
