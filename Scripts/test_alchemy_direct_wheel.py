from copy import deepcopy
from pathlib import Path
import runpy
import unittest

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-direct-wheel.py')))


class DirectWheel(unittest.TestCase):
    def test_route_cannot_change_assignment_depth_or_other_sources(self):
        key = audit['KEY']
        target = audit['wheel']['TARGET']
        params = {f'performance.macro.{i}': 0 for i in range(1, 9)}
        params.update({key: True, target: 17})
        base = dict(parameters=params, units={key: 'bool', target: 'native_index'},
                    choices={target: list(range(16)) + [17]}, read_only_performance={'PerModWl': '17'},
                    read_only_midi_extensions={'MIDICtrlBipolar': '1', 'MIDICtrlA': '1'},
                    routes=[dict(source='macro.1', destination='source.a.pan', depth=1,
                                 depth_unit='normalized', mod_map=0)])
        edited = deepcopy(base)
        edited['routes'][0]['source'] = audit['FIVE']
        edited['parameters'][key] = False
        edited['read_only_midi_extensions']['MIDICtrlBipolar'] = '0'
        check = audit['check_patch']
        check(base, edited, audit['FIVE'], False)
        for field, value in [('depth', 0.5), ('source', 'macro.1'), ('mod_map', 2),
                             ('destination', 'source.b.pan')]:
            bad = deepcopy(edited)
            bad['routes'][0][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                check(base, bad, audit['FIVE'], False)
        for group, field, value in [('parameters', key, 0), ('parameters', target, 0),
                                    ('read_only_midi_extensions', 'MIDICtrlA', '3')]:
            bad = deepcopy(edited)
            bad[group][field] = value
            with self.subTest(field=field), self.assertRaises(ValueError):
                check(base, bad, audit['FIVE'], False)
