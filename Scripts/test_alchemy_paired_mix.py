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

    def test_first_source_preserves_other_sections_and_rejects_a_different_suffix(self):
        for key, suffix in [('SPan', .032), ('SGrDens', .5), ('SStrtch', .08)]:
            target = f'{key} = 0.2500 {suffix:.4f}'.encode()
            raw = self.marker.join([b'header', target+b'\r\n<zone>\r\n'+target, target, target, target])
            replaced = mix['source_rows'](raw, 1, [(key, .25, suffix)])
            self.assertEqual(replaced, raw.replace(b'0.2500', b'0.0000', 1))
            for bad in [target + b' 1', target + b'\r\n' + target, target[:-1] + b'1', target[:-7]]:
                with self.assertRaises(ValueError):
                    mix['source_rows'](raw.replace(target, bad, 1), 1, [(key, .25, suffix)])


class PairedSource(unittest.TestCase):
    def test_granular_changes_and_sampler_control(self):
        check = runpy.run_path(str(Path(__file__).with_name('check-alchemy-paired-source.py')))['check_response']
        dry = [{'pcm': 'a'}] * 4
        wet = [{'pcm': p} for p in 'abba']
        center = (-40, -40)
        check('stretch', '1', dry, [center] * 4)
        with self.assertRaises(ValueError):
            check('stretch', '1', wet, [center] * 4)
        for name, edit in [('pan', (-38, -45)), ('granular.density', (-36.3, -36.3)), ('stretch', (-36.5, -35.7))]:
            levels = [center, edit, edit, center]
            check(name, '0', wet, levels)
            for bad in [dry, wet[:2] + dry[2:], wet[:3] + wet[1:2]]:
                with self.assertRaises(ValueError):
                    check(name, '0', bad, levels)
            with self.assertRaises(ValueError):
                check(name, '0', wet, [center] * 4)
