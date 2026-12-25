import runpy
import unittest
from pathlib import Path

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-field-inventory.py')))


class FactoryFields(unittest.TestCase):
    def test_slot_and_switch_identity(self):
        data = (b'<effects>\nNumEffects = 1\nEffectRack = 2\nEffectSlot = 1\nEffectType = 7\n'
                b'ExtraData = n/a\nAutomatableParams = 2\nNonAutomatableParams = 1\n'
                b'ComAmnt = 0.1250\nComRelse = 0.7500\nComPhat = 1.000\n')
        prefix = 'effects.3.2.type_7.'
        params = {prefix+'ComAmnt': .125, prefix+'ComRelse': .75, prefix+'ComPhat': True}
        state = dict(parameters=params, routes=[], route_sources=[],
                     units={k: 'bool' if k.endswith('Phat') else 'normalized' for k in params})
        self.assertEqual(audit['effects'](data, state), {'ComAmnt': 1, 'ComRelse': 1, 'ComPhat': 1})
        for old, new in [(b'Rack = 2', b'Rack = 1'), (b'0.1250', b'0.1200'),
                         (b'Type = 7', b'Type = 6'), (b'ComPhat', b'BEnhPhat')]:
            with self.assertRaises(ValueError):
                audit['effects'](data.replace(old, new), state)
        params[prefix+'ComPhat'] = 1
        with self.assertRaises(ValueError):
            audit['effects'](data, state)

    def test_group_positions_are_inverse_playback_order(self):
        group = 'GpTrig = 1\nStNum = 1\nStType = 1\nStLgcOp = 0\nStRRPos = '
        data = ('<source>\n' * 3 + 'GpNum = 3\nZnNum = 3\n'
                + ''.join(group + str(i) + '\n' for i in (2, 3, 1))
                + '<zone>\nZnFile = a.wav\n' * 3 + '<source>\n').encode()
        state = {'round_robin_orders': {'c': [3, 1, 2]}}
        self.assertEqual(audit['rotations'](data, state), {'populated_positions': 3})
        for wrong in [{'a': [3, 1, 2]}, {'c': [2, 3, 1]}, {'c': [3, True, 2]}, {}]:
            with self.assertRaises(ValueError):
                audit['rotations'](data, {'round_robin_orders': wrong})
        with self.assertRaises(ValueError):
            audit['rotations'](data.replace(b'Pos = 1', b'Pos = 2'), state)

    def test_only_empty_disabled_slot_can_omit_single_position(self):
        data = (b'<source>\nGpNum = 1\nZnNum = 1\nSGrOn = 0\nGpTrig = 1\nStNum = 1\n'
                b'StType = 1\nStLgcOp = 0\nStRRPos = 1\n<zone>\nZnFile = \n' + b'<source>\n' * 3)
        state = {'round_robin_orders': {}}
        self.assertEqual(audit['rotations'](data, state), {'empty_zone': 1})
        for old, new in [(b'File = ', b'File = note.wav'), (b'On = 0', b'On = 1')]:
            with self.assertRaises(ValueError):
                audit['rotations'](data.replace(old, new), state)
