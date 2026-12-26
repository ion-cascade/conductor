import runpy
import unittest
from pathlib import Path

audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-field-inventory.py')))


class FactoryFields(unittest.TestCase):
    def test_native_curve_axis_units_order_and_exact_values(self):
        check = audit['curves']
        for kind, key, prefix, axis in [('mseg', 'MsegEnv', 'mseg.1.', 'times'),
                                        ('modmap', 'MmpMap', 'modulation_map.1.', 'positions')]:
            header = f'<{kind}>\r\n{key} = 3 2\r\n'
            data = (header + '0.2\t0.2\t3\t\r\n1\t0.25\t0\t\r\n0.5\t0.2\t0.5\t\r\n').encode()
            params = {prefix + axis: [0.2, 0.2, 3], prefix + 'levels': [1, 0.25, 0],
                      prefix + 'curves': [0.5, 0.2, 0.5]}
            units = dict.fromkeys(params, 'normalized_points')
            if axis == 'times':
                units[prefix + axis] = 'native_time_points'
            state = dict(parameters=params, units=units)
            self.assertEqual(check(data, state), {kind + '_vectors': 3, kind + '_points': 9})
            for bad in [data + header.encode(), data.replace(b'3 2', b'4 2'),
                        data.replace(b'0.2\t0.2', b'0.2\t0.1'), data.replace(b'0.5', b'nan'),
                        data.replace(b'0.25', b'0.26'), data.replace(b'3\t\r', b'3\r')]:
                with self.assertRaises(ValueError):
                    check(bad, state)
            for table, name, value in [('parameters', 'levels', [True, 0.25, 0]),
                                       ('parameters', 'curves', [0.2, 0.5, 0.5]),
                                       ('units', axis, 'seconds'), ('units', 'extra', 'normalized_points')]:
                target = 'mseg.2.times' if name == 'extra' else prefix + name
                with self.assertRaises(ValueError):
                    check(data, {**state, table: {**state[table], target: value}})

    def test_engine_switches_and_zone_names_are_source_local(self):
        switches = 'SOn = 1\nSAdOn = 1\nSSpOn = 0\nSGrOn = 0\nSVAOn = 0\nSNsOn = 0\n'
        source = '<source>\n' + switches
        data = (source + 'SFile = /map.aaz\nZnNum = 2\n<zone>\nZnFile = /left.wav\n'
                '<zone>\nZnFile = /right.wav\n' + (source + 'SFile = \nZnNum = 0\n') * 3).encode()
        params = {f'source.{name}.{stem}enabled': stem in ('', 'additive.') for name in 'abcd'
                  for stem in ('', 'additive.', 'spectral.', 'granular.', 'oscillator.', 'noise.')}
        state = dict(samples={'a': ['map.aaz', 'left.wav', 'right.wav']}, source_digests={'a': 'digest'},
                     parameters=params, units=dict.fromkeys(params, 'bool'))
        check = audit['engine_sources']
        result = check(data, state)
        self.assertEqual(result['sample_references'], 3)
        self.assertEqual(result['multi_zone_sources'], 1)
        self.assertEqual(sum(v for k, v in result.items() if '.enabled=' in k), 24)
        for before, after in [(b'SOn = 1', b'SOn = 0'), (b'SNsOn = 0', b'SNsOn = 0\nSNsOn = 0'),
                              (b'SVAOn = 0', b''), (b'ZnNum = 2', b'ZnNum = 1'),
                              (b'<zone>', b'<other>'), (b'ZnFile = /left.wav', b'ZnFile = /right.wav'),
                              (b'SFile = /map.aaz', b'SFile = /'), (b'<source>', b'<zone>')]:
            with self.assertRaises(ValueError):
                check(data.replace(before, after, 1), state)
        for change in [dict(samples={'b': state['samples']['a']}), dict(source_digests={}), dict(source_digests=['a']),
                       dict(parameters={**params, 'source.c.enabled': 1}),
                       dict(units={**state['units'], 'source.b.enabled': 'switch'})]:
            with self.assertRaises(ValueError):
                check(data, {**state, **change})

    def test_legacy_schema_never_implies_complete_coverage(self):
        rows = audit['review_rows']
        self.assertEqual(rows(b'', {}), {'partial_review_groups_0': 1})
        state = dict(read_only_compatibility={}, read_only_performance={},
                     read_only_spectral_noise_gain=dict(zip('abcd', '0101')))
        data = ('<extensions>\n' + ''.join(f'S{i}LegacySpectralNoiseGain = {v}\n'
                                            for i, v in enumerate('0101', 1))).encode()
        self.assertEqual(rows(data, state), {'partial_review_groups_3': 1,
            'S1LegacySpectralNoiseGain=0': 1, 'S2LegacySpectralNoiseGain=1': 1,
            'S3LegacySpectralNoiseGain=0': 1, 'S4LegacySpectralNoiseGain=1': 1})
        for bad in (data.replace(b'= 1', b'= 0'), data + data, data.replace(b'extensions', b'source')):
            with self.assertRaises(ValueError):
                rows(bad, state)
        state['read_only_saved_settings'] = {}
        with self.assertRaisesRegex(ValueError, 'schema'):
            rows(data, state)
        state['read_only_midi_extensions'] = {}
        with self.assertRaisesRegex(ValueError, 'Incomplete saved settings'):
            rows(data, state)

    def test_modes_are_bound_to_each_source_and_morph_section(self):
        raw = ['<morph>', 'MorAll = 5', 'MorLinMd = 1']
        values = {'morph.mode': '5', 'morph.linear_mode': '1'}
        for i, source in enumerate('abcd'):
            raw.extend(['<source>', f'SGrMode = {i % 2}', f'SAdMode = {i // 2}'])
            values[f'source.{source}.granular.mode'] = str(i % 2)
            values[f'source.{source}.additive.mode'] = str(i // 2)
        data = ('\r\n'.join(raw)+'\r\n').encode()
        choices = {k: ['0', '1'] for k in values}
        choices['morph.mode'] = list('012345')
        choices['morph.linear_mode'] = list('012')
        state = dict(parameters=values, choices=choices, units={k: 'native_mode' for k in values})
        self.assertEqual(audit['modes'](data, state), {k+'='+v: 1 for k, v in values.items()})
        for key, value in values.items():
            for table, bad in [('parameters', int(value)), ('parameters', '0' if value != '0' else '1'),
                               ('choices', [0, 1]), ('choices', choices[key][:-1]), ('units', 'index')]:
                altered = {**state, table: {**state[table], key: bad}}
                with self.subTest(key=key, table=table, bad=bad), self.assertRaises(ValueError):
                    audit['modes'](data, altered)
        for wrong in [data + b'<source>', data + b'<morph>', data + b'SAdMode = 1',
                      data.replace(b'SGrMode = 0', b'SGrMode = 2', 1),
                      data.replace(b'MorAll = 5', b'<other>\nMorAll = 5')]:
            with self.assertRaises(ValueError):
                audit['modes'](wrong, state)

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

    def test_layout_report_requires_complete_installation(self):
        validate = audit['installed_layouts']
        revisions = {'one': 'a' * 64, 'two': 'b' * 64}
        layouts = {'a' * 64: 'c' * 64, 'b' * 64: 'd' * 64}
        report = dict(presets=2, errors={}, layouts=layouts)
        self.assertEqual(validate(report, revisions), layouts)
        for change in (dict(errors={'one': 'missing'}), dict(presets=1), dict(layouts={}),
                       dict(layouts={**layouts, 'b' * 64: 'bad'}), dict(layouts={'a' * 64: 'c' * 64})):
            with self.assertRaises(ValueError):
                validate({**report, **change}, revisions)
