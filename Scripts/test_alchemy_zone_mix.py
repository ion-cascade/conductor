import math
import runpy
import tempfile
import unittest
import wave
from pathlib import Path


gate = runpy.run_path(str(Path(__file__).with_name('check-alchemy-zone-mix.py')))


class ZoneMixTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.paths = [Path(folder.name) / f'{n}.wav' for n in range(4)]
        self.lead = bytearray(gate['FRAMES'] * 6)
        self.mix = bytearray(self.lead)
        for ms, hz, note in [(50, 220, 60), (550, 220, 67), (1500, 220, None),
                             (4600, 330 * 2**(-3/12), None), (6100, 330, None)]:
            for i in range(7200):
                t = 2 * math.pi * i / 48000
                tone = round(400000 * math.sin(hz * t))
                control = round(400000 * math.sin(440 * 2**((note-69)/12) * t)) if note else 0
                offset = (ms * 48 + i) * 6
                for data, value in [(self.lead, tone), (self.mix, tone + control)]:
                    data[offset:offset+6] = value.to_bytes(3, 'little', signed=True) * 2

    def write(self, *tracks):
        for path, data in zip(self.paths, tracks):
            with wave.open(str(path), 'wb') as stream:
                stream.setparams((2, 3, 48000, 0, 'NONE', ''))
                stream.writeframes(data)

    def test_recall_requires_independent_exact_prints(self):
        self.write(self.lead, self.mix, self.mix, self.mix)
        self.assertEqual(gate['check'](*self.paths)['frames'], 384000)
        with self.assertRaisesRegex(ValueError, 'distinct'):
            gate['check'](*self.paths[:3], self.paths[1])
        changed = self.mix.copy()
        changed[-1] ^= 1
        for i in (2, 3):
            prints = [self.lead, self.mix, self.mix, self.mix]
            prints[i] = changed
            self.write(*prints)
            with self.assertRaisesRegex(ValueError, 'differs'):
                gate['check'](*self.paths)

    def test_missing_control_or_right_channel_cannot_pass(self):
        for broken in (self.lead, self.mix.copy()):
            if broken is not self.lead:
                for i in range(50*48*6+3, 200*48*6, 6):
                    broken[i:i+3] = self.lead[i:i+3]
            self.write(self.lead, broken, broken, broken)
            with self.assertRaisesRegex(ValueError, 'Missing'):
                gate['check'](*self.paths)

    def test_missing_sampler_and_short_file_cannot_pass(self):
        self.write(self.lead[:-6], self.mix, self.mix, self.mix)
        with self.assertRaisesRegex(ValueError, 'eight seconds'):
            gate['check'](*self.paths)
        silent = bytearray(len(self.lead))
        self.write(silent, silent, silent, silent)
        with self.assertRaisesRegex(ValueError, 'Missing'):
            gate['check'](*self.paths)
