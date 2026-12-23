from copy import deepcopy
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-source-isolation.py')))


class Isolation(unittest.TestCase):
    def setUp(self):
        base = ['<source>', 'SOn = 1', '<zone>', 'SOn = 1'] * 4
        off = base.copy()
        off[9] = 'SOn = 0'
        self.bodies = [base, off, off, base, base]
        self.states = []
        for i, op in enumerate(['load_alchemy_preset', 'edit_alchemy_patch', 'get_alchemy_state',
                                'edit_alchemy_patch', 'get_alchemy_state']):
            enabled = i not in (1, 2)
            self.states.append(dict(parameters={'source.c.enabled': enabled}, operation='plugin.' + op,
                                    verified=True, success=True, state='A', write_attempted=i in (0, 1, 3),
                                    verify_source='native_alchemy_save_copy', sound_fingerprint=str(enabled),
                                    routes=[], samples=[], source_digests={}, sample_digest='x',
                                    project_ref=str(i), instrument_ref=str(i), target_ref=str(i)))

    def test_only_selected_source_flag_can_change(self):
        audit['validate'](self.states, self.bodies, 'c')
        for index in (1, 5, 9, 11, 13):
            bodies = self.bodies.copy()
            bodies[2] = bodies[2].copy()
            bodies[2][index] = 'SOn = 1' if index == 9 else 'SOn = 0'
            with self.subTest(index=index), self.assertRaises(ValueError):
                audit['validate'](self.states, bodies, 'c')

    def test_ambiguous_or_missing_flag(self):
        for header in (['SOn = 1', 'SOn = 1'], ['SOn = 0'], []):
            with self.assertRaises(ValueError):
                audit['disable'](['<source>', *header, '<zone>', 'SOn = 1'] * 4, 'c')

    def test_reopen_requires_fresh_refs_and_same_sound(self):
        for field in ('target_ref', 'project_ref', 'instrument_ref', 'sound_fingerprint',
                      'routes', 'sample_digest', 'parameters', 'write_attempted', 'verified'):
            states = deepcopy(self.states)
            states[4][field] = states[3][field] if field.endswith('_ref') else None
            with self.subTest(field=field), self.assertRaises(ValueError):
                audit['validate'](states, self.bodies, 'c')
