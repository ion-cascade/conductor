import runpy
import unittest
from pathlib import Path

check = runpy.run_path(str(Path(__file__).with_name('check-alchemy-waveshaper.py')))


class WaveshaperEvidence(unittest.TestCase):
    def setUp(self):
        self.values = dict(check['BASE'])
        self.lines = [
            '<alchemypreset>', 'Name = Example', 'Attribs = 1', '<effects>', 'CoPBasMd = 0.000',
            'WSPrRoll = 0.500', 'WSPoRoll = 0.500', 'WsBipolr = 1.000', '<waveshaperenv>',
            'WaveshaperEnvR0S1 = 3 2', '0.00000000\t0.49686310\t1.00000000\t',
            '0.00000000\t0.49605194\t1.00000000\t', '0.28070265\t0.67131078\t0.50000000\t',
            '<source>', 'SOn = 1',
        ]

    def test_exactly_one_vector_change(self):
        rows = check['native_rows']
        reference = rows(self.lines, self.values)
        edited = self.lines.copy()
        edited[11] = '0.00000000\t0.75000000\t1.00000000\t'
        levels = dict(self.values, levels=[0, .75, 1])
        self.assertEqual(rows(edited, levels), reference)
        with self.assertRaises(ValueError):
            rows(edited, self.values)
        edited[-1] = 'SOn = 0'
        self.assertNotEqual(rows(edited, levels), reference)

    def test_reject_wrong_slot_duplicate_missing_and_non_native_precision(self):
        for i, replacement in [(9, 'WaveshaperEnvR1S1 = 3 2'), (8, '<modmap>'), (12, ''),
                               (10, self.lines[10].rstrip()), (5, 'WSPrRoll = 0.5'),
                               (7, 'WsBipolr = 0.000'), (13, 'WSPoRoll = 0.500')]:
            lines = self.lines.copy()
            lines[i] = replacement
            with self.subTest(i=i), self.assertRaises(ValueError):
                check['native_rows'](lines, self.values)

    def test_wire_types_and_bypass(self):
        params = {check['parameter'](key): v for key, v in self.values.items()}
        units = {key: 'normalized_points' if isinstance(v, list) else 'bool' if type(v) is bool else 'normalized'
                 for key, v in params.items()}
        params.update({'effects.1.1.enabled': True, 'effects.1.2.enabled': True, check['WAVE'] + 'WSMix': 1,
                       'source.a.oscillator.phase': 0, 'source.a.oscillator.enabled': True})
        params.update({'source.' + s + '.enabled': s == 'a' for s in 'abcd'})
        verify = check['check_values']
        verify(params, units, self.values)
        for k, v in [('effects.1.1.enabled', False), ('source.b.enabled', True),
                     (check['parameter']('WsBipolr'), 1), (check['parameter']('CoPBasMd'), 0),
                     (check['parameter']('positions'), [0, .5, 1]), (check['WAVE'] + 'WSMix', .5)]:
            with self.subTest(key=k), self.assertRaises(ValueError):
                verify({**params, k: v}, units, self.values)
        with self.assertRaises(ValueError):
            verify(params, {**units, check['parameter']('levels'): 'normalized'}, self.values)

    def test_require_base_change_and_reset(self):
        for plan in (['base', 'reset'], ['levels', 'reset'], ['base', 'levels'], ['base', 'unknown', 'reset']):
            with self.subTest(plan=plan), self.assertRaisesRegex(ValueError, 'Incomplete comparison'):
                check['check'](dict.fromkeys(plan))
