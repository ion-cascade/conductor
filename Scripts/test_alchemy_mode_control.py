from copy import deepcopy
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-mode-control.py')))


class ModeControl(unittest.TestCase):
    def setUp(self):
        self.states, self.bodies = [], []
        for i, label in enumerate(audit['STAGES']):
            source = label[0] if label.endswith(('_edit', '_reopen')) else None
            factory = label in ('factory', 'restored')
            write = not label.endswith('_reopen')
            operation = 'edit_alchemy_patch' if write else 'get_alchemy_state'
            if i == 0:
                operation = 'load_alchemy_preset'
            params, choices, body = {}, {}, []
            for s in 'abcd':
                mode = str(int(source != s))
                prefix = f'source.{s}.additive.'
                choices[prefix+'mode'] = ['0', '1']
                params[prefix+'mode'] = mode
                params[prefix+'pitch_variation'] = int(factory)
                body.extend(['<source>', 'SOn = 1', 'SAdOn = 1', 'SAdMode = '+mode,
                             f'SAdPVar = {int(factory)}.0000', '<zone>', 'SAdPVar = 1.0000'])
            self.bodies.append(body)
            self.states.append(dict(parameters=params, choices=choices, routes=[], verified=True,
                state='A', success=True, operation='plugin.'+operation, write_attempted=write,
                sound_fingerprint='factory' if factory else source or 'control',
                verify_source='native_alchemy_save_copy', samples={s: [s+'.aaz'] for s in 'abcd'},
                source_digests=dict(zip('abcd', '1234')), sample_digest='all',
                instrument_ref=str(i), project_ref=str(i), target_ref=str(i)))

    def test_all_sources_and_both_restorations(self):
        audit['check_states'](self.states, self.bodies)
        for i, field, bad in [(1, 'verified', False), (2, 'parameters', self.states[1]['parameters']),
                              (3, 'project_ref', '0'), (6, 'instrument_ref', '5'), (9, 'target_ref', '1'),
                              (4, 'sound_fingerprint', 'factory'), (10, 'routes', [1]),
                              (13, 'samples', {}), (14, 'source_digests', {})]:
            states = deepcopy(self.states)
            states[i][field] = bad
            with self.subTest(i=i, field=field), self.assertRaises(ValueError):
                audit['check_states'](states, self.bodies)

    def test_wrong_source_or_extra_native_edit(self):
        for i in (1, 5, 11, 14):
            bodies = deepcopy(self.bodies)
            bodies[i][6] = 'SAdPVar = 0.0000'
            with self.assertRaises(ValueError):
                audit['check_states'](self.states, bodies)
        with self.assertRaises(ValueError):
            audit['expected_rows'](self.bodies[0][:1]+['SAdPVar = 1.0000']+self.bodies[0][1:])

    def test_audio_requires_every_edit_reopen_and_reset(self):
        metrics = [dict(pcm=x) for x in 'FXAAXBBXCCXDDXF']
        audit['check_audio'](metrics)
        for i in range(15):
            changed = deepcopy(metrics)
            changed[i]['pcm'] = 'other'
            with self.subTest(i=i), self.assertRaises(ValueError):
                audit['check_audio'](changed)
        metrics[8:10] = [dict(pcm='X')]*2
        with self.assertRaises(ValueError):
            audit['check_audio'](metrics)
