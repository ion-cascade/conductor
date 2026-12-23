"""Check the two-value source mix independently of the server parser."""
from pathlib import Path
import runpy
import unittest

mix = runpy.run_path(str(Path(__file__).with_name('check-alchemy-paired-mix.py')))


class PairedMix(unittest.TestCase):
    marker = b'\r\n<source>\r\n'
    control = b'SAmp = 0.4050 0.0100\r\nSPan = 0.5000 0.0100'

    def fixture(self, source):
        return self.marker.join([b'<alchemypreset>', self.control, self.control,
                                 source + b'\r\n<zone>\r\nZnFile = original', self.control])

    def test_only_source_c_primary_values_are_masked(self):
        before = self.fixture(self.control)
        revised = self.fixture(b'SAmp = 0.5500 0.0100\r\nSPan = 0.2500 0.0100')
        expected = mix['mix_rows'](before, .405, .5)
        self.assertEqual(expected, mix['mix_rows'](revised, .55, .25))
        for old, new in [(b'0.4050', b'0.5500'), (b'original', b'other')]:
            self.assertNotEqual(expected, mix['mix_rows'](revised.replace(old, new, 1), .55, .25))

    def test_refuse_duplicates_offsets_scalar_substitution_and_routes(self):
        for bad in [self.control * 2, self.control + b'\r\n' + self.control,
                    self.control.replace(b'0.0100', b'0.0200'), self.control.replace(b' 0.0100', b''),
                    self.control + b' 1', self.control.replace(b'0.4050', b'0.405')]:
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                mix['mix_rows'](self.fixture(bad), .405, .5)

    def test_level_and_pan_must_both_change_before_and_after_reopening(self):
        correct = [(-52, -52), (-44, -44), (-44, -44), (-42, -49), (-42, -49), (-52, -52)]
        mix['check_response'](correct)
        for i, replacement in [(0, (-52, -49)), (1, (-52, -52)), (2, (-52, -52)),
                               (3, (-49, -42)), (4, (-44, -44)), (5, (-42, -49))]:
            changed = correct.copy()
            changed[i] = replacement
            with self.assertRaises(ValueError):
                mix['check_response'](changed)
