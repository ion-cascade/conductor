"""Regression checks for source-selective Alchemy bounce qualification."""
import math
from pathlib import Path
import runpy
import unittest

check = runpy.run_path(str(Path(__file__).with_name('check-alchemy-sends.py')))


class SendTests(unittest.TestCase):
    def test_separate_four_source_levels(self):
        expected = [0.06, 0.045, 0.03, 0.015]
        samples = [sum(a*math.sin(2*math.pi*f*n/48000) for a, f in zip(expected, check['FREQUENCIES']))
                   for n in range(7200)]
        for value, actual in zip(expected, check['amplitudes'](samples)):
            self.assertAlmostEqual(value, actual, delta=0.0001)

    def test_reject_wrong_recall_or_reused_render(self):
        records = {}
        for name, params in check['CASES'].items():
            ref = 'back' if name == 'reopened' else 'before'
            state = dict(parameters=dict(params), project_ref=ref, instrument_ref=ref, target_ref=ref,
                         routes=[], samples={}, source_digests={}, sound_fingerprint='tone')
            records[name] = (state, 'echo', name, b'audio')
        verify = check['verify_sessions']
        verify(records)
        after, path, run, pcm = records['reopened']
        for key in ('project_ref', 'instrument_ref', 'target_ref'):
            records['reopened'] = ({**after, key: 'before'}, path, run, pcm)
            with self.assertRaises(ValueError):
                verify(records)
        for wrong in [(after, path, 'flat', pcm), (after, path, run, b'wrong'),
                      ({**after, 'sample_digest': 'unexpected'}, path, run, pcm),
                      ({**after, 'samples': {'a': 'audio'}}, path, run, pcm),
                      ({**after, 'routes': ['changed']}, path, run, pcm),
                      ({**after, 'parameters': check['CASES']['zero']}, path, run, pcm)]:
            records['reopened'] = wrong
            with self.assertRaises(ValueError):
                verify(records)

    def test_each_pitch_note_and_channel_matters(self):
        data = {name: [[0.061 * scale for scale in row] for _ in range(16)]
                for name, row in check['TARGETS'].items()}
        data['flat'] = [[0.061]*4 for _ in range(16)]
        verify = check['verify_levels']
        verify(data)
        for name, note, source in [('flat', 0, 1), ('high', 15, 3), ('upper', 5, 2),
                                   ('right', 13, 1), ('reopened', 4, 0)]:
            with self.subTest(name=name):
                value = data[name][note][source]
                data[name][note][source] = 0
                with self.assertRaises(ValueError):
                    verify(data)
                data[name][note][source] = value
        data['lower'][0].reverse()
        with self.assertRaises(ValueError):
            verify(data)
