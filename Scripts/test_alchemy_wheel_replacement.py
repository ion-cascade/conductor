from copy import deepcopy
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-wheel-replacement.py')))
target = audit['key']


class WheelReplacement(unittest.TestCase):
    def setUp(self):
        source = dict(parameters={target: 18, 'source.a.pan': 0.5},
                      units={target: 'native_index'}, choices={target: list(range(16)) + [17]},
                      read_only_performance={'PerModWl': '18', 'PerNum': '8'},
                      source_digests={'a': 'a'}, routes=[{'depth': 1}], sample_digest='s',
                      read_only_saved_settings={'mode': '1'}, read_only_effect_settings={},
                      sound_fingerprint='before', project_ref='p', target_ref='t', instrument_ref='i')
        edit = deepcopy(source)
        edit['parameters'][target] = 0
        edit['read_only_performance']['PerModWl'] = '0'
        edit['sound_fingerprint'] = 'after'
        reopened = dict(deepcopy(edit), project_ref='p2', target_ref='t2', instrument_ref='i2')
        self.states = source, edit, reopened

    def test_only_the_assignment_can_change(self):
        audit['check_change'](18, *self.states)
        for stage in [1, 2]:
            for prop, bad in [('parameters', {target: 0, 'source.a.pan': 0.6}),
                              ('parameters', {target: False, 'source.a.pan': 0.5}),
                              ('read_only_performance', {'PerModWl': '0', 'PerNum': '7'}),
                              ('read_only_effect_settings', {'extra': '1'}),
                              ('sound_fingerprint', 'before'), ('source_digests', {}),
                              ('sample_digest', 'other'), ('routes', [{'depth': 0.5}])]:
                changed = deepcopy(self.states)
                changed[stage][prop] = bad
                with self.subTest(stage=stage, prop=prop), self.assertRaises(ValueError):
                    audit['check_change'](18, *changed)

    def test_rejects_stale_references_or_unverified_write_choices(self):
        for prop in ['project_ref', 'target_ref', 'instrument_ref']:
            source, edit, reopened = deepcopy(self.states)
            reopened[prop] = edit[prop]
            with self.assertRaises(ValueError):
                audit['check_change'](18, source, edit, reopened)
        for stage in range(3):
            changed = deepcopy(self.states)
            changed[stage]['choices'][target].append(18)
            with self.assertRaises(ValueError):
                audit['check_change'](18, *changed)
