from pathlib import Path
import csv
import runpy
import unittest

review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))


class ReviewFields(unittest.TestCase):
    def test_wave_vectors_require_one_identified_owner(self):
        check = review['check_effect_settings']
        effect = ('<effects>\nNumEffects = 1\nEffectRack = 2\nEffectSlot = 3\nEffectType = 23\nExtraData = n/a\n'
                  'AutomatableParams = 5\nNonAutomatableParams = 3\n'
                  'WSMix = 1.0000\nWSPrGain = 0.3374\nWSPrFreq = 0.5037\nWSPoGain = 0.3335\nWSPoFreq = 0.5000\n'
                  'WSPrRoll = 0.500\nWSPoRoll = 0.250\nWsBipolr = 1.000\n')
        curve = ('<waveshaperenv>\nWaveshaperEnvR2S3 = 3 2\n0.00000000\t0.25000000\t1.00000000\t\n'
                 '0.00000000\t0.75000000\t1.00000000\t\n0.87500000\t0.50000000\t0.50000000\t\n')
        slot = 'effects.3.4.type_23'
        params = {slot + '.' + key: value for key, value in dict(
            WSPrRoll=.5, WSPoRoll=.25, WsBipolr=True, positions=[0, .25, 1],
            levels=[0, .75, 1], curves=[.875, .5, .5]).items()}
        units = {k: 'normalized_points' if isinstance(v, list) else 'bool' if type(v) is bool else 'normalized'
                 for k, v in params.items()}
        state = dict(read_only_effect_settings={}, parameters=params, units=units, route_destinations=[])
        saved = dict(parameters={}, read_only_effect_settings={
            slot: dict(WSPrRoll='0.500', WSPoRoll='0.250', WsBipolr='1.000')})
        for suffix in ['', curve * 2, curve.replace('R2S3', 'R3S2'), curve.replace('3 2', '4 2')]:
            check((effect + suffix).encode(), saved)
            with self.assertRaises(ValueError):
                check((effect + suffix).encode(), state)
        data = (effect + curve).encode()
        check(data, state)
        for k in params:
            with self.subTest(key=k), self.assertRaises(ValueError):
                check(data, dict(state, parameters={**params, k: 1}))
            with self.assertRaises(ValueError):
                check(data, dict(state, route_destinations=[k]))
        for mutation in [curve.replace('0.25000000', '0.00000000'), curve.replace('0.87500000', '0.875')]:
            with self.assertRaises(ValueError):
                check((effect + mutation).encode(), state)

    def test_slot_specific_saved_effect_settings(self):
        check = review['check_effect_settings']
        compressor = ('EffectRack = 0\nEffectSlot = 2\nEffectType = 22\nExtraData = n/a\n'
                      'AutomatableParams = 6\nNonAutomatableParams = 1\n'
                      'CoPAttck = 0.7179\nCoPRelse = 0.2935\nCoPThrsh = 0.7604\nCoPRatio = 0.6552\n'
                      'CoPIGain = 0.3714\nCoPOGain = 0.3862\nCoPBasMd = 0.000\n')
        wave = ('EffectRack = 4\nEffectSlot = 2\nEffectType = 23\nExtraData = n/a\n'
                'AutomatableParams = 5\nNonAutomatableParams = 3\n'
                'WSMix = 0.0000\nWSPrGain = 0.3374\nWSPrFreq = 0.5037\nWSPoGain = 0.3335\nWSPoFreq = 0.5000\n'
                'WSPrRoll = 0.500\nWSPoRoll = 0.500\nWsBipolr = 1.000\n')
        data = ('<effects>\nNumEffects = 2\n' + compressor + wave + 'LegacyMap1 = -1\n').encode()
        a, b = 'effects.1.3.type_22', 'effects.5.3.type_23'
        settings = {a: dict(CoPBasMd='0.000'), b: dict(WSPrRoll='0.500', WSPoRoll='0.500', WsBipolr='1.000')}
        state = dict(parameters={}, read_only_effect_settings=settings)
        check(data, state)
        for old, new in [(b'CoPBasMd = 0.000', b'CoPBasMd = 1.000'), (b'WSPrRoll', b'WSPoRoll'),
                         (b'0.500\nWsBipolr', b'0.500\n  Type = 6\nWsBipolr'),
                         (b'EffectType = 23', b'EffectType = 24'), (b'Params = 6', b'Params = 7'),
                         (b'WsBipolr = 1.000', b'WsBipolr = 1.00'), (b'EffectRack = 4', b'EffectRack = 3'),
                         (b'LegacyMap1 = -1', b'WsBipolr = 1.000')]:
            with self.subTest(new=new), self.assertRaises(ValueError):
                check(data.replace(old, new), state)
        with self.assertRaises(ValueError):
            check(data, dict(state, parameters={b + '.WsBipolr': True}))

    def test_rack_filter_setup_is_owned_by_one_slot_and_version(self):
        def slot(rack, version):
            return (f'EffectRack = {rack}\nEffectSlot = 1\nEffectType = 5\nExtraData = n/a\n'
                    'AutomatableParams = 4\nNonAutomatableParams = 3\nFilCut = 0.4500 0.0000 1\n'
                    '  Type = 6\n  Id = 6\n  ModMap = 4\n  Depth = 0.0000\nFilRes = 0.9500\nFilDrive = 0.4000\nFilMix = 1.0000\n'
                    f'FilType = 0\nFilVer = {version}.000\nFilFat = 1.000\n')
        data = ('<effects>\nNumEffects = 2\n' + slot(0, 0) + slot(3, 1) + '<other>\nFilType = 1\n').encode()
        a, b = 'effects.1.2.type_5', 'effects.4.2.type_5'
        settings = {a: dict(FilType='0', FilVer='0.000', FilFat='1.000'),
                    b: dict(FilType='0', FilVer='1.000', FilFat='1.000')}
        controls = {prefix + '.' + key: value for prefix in (a, b)
                    for key, value in dict(FilCut=.45, FilRes=.95, FilDrive=.4, FilMix=1).items()}
        routes = [dict(source='macro.7', destination=prefix + '.FilCut', depth=0,
                       mod_map=4, depth_unit='normalized') for prefix in (a, b)]
        state = dict(rack_filter_settings=settings, parameters={**controls, a + '.FilType': 0},
                     units=dict.fromkeys(controls, 'normalized'), routes=routes, route_sources=['macro.7'])
        check = review['check_rack_filters']
        check(data, state)
        check(data.replace(b'\n', b'\r\n'), state)
        for before, after in [(b'EffectRack = 3', b'EffectRack = 0'), (b'FilType = 0', b'FilType = 00'),
                              (b'FilVer = 1.000', b'FilVer = 0.000'), (b'FilFat = 1.000', b'FilFat = 1'),
                              (b'AutomatableParams = 4', b'AutomatableParams = 7'),
                              (b'NumEffects = 2', b'NumEffects = 1'), (b'FilCut', b'FilMix')]:
            with self.assertRaises(ValueError):
                check(data.replace(before, after), state)
        for key, value in [(a + '.FilType', False), (b + '.FilType', 0),
                           (a + '.FilVer', 0), (b + '.FilFat', True)]:
            with self.assertRaisesRegex(ValueError, 'editable'):
                check(data, dict(state, parameters={**state['parameters'], key: value}))
        with self.assertRaisesRegex(ValueError, 'differ'):
            check(data, dict(state, rack_filter_settings={a: settings[b], b: settings[a]}))

        for before, after in [(b'FilCut = 0.4500', b'FilCut = 0.4501'),
                              (b'FilRes = 0.9500', b'FilRes = 0.5000'),
                              (b'  Depth = 0.0000', b'  Depth = 0.2500'),
                              (b'  ModMap = 4', b'  ModMap = 0'),
                              (b'  Id = 6', b'  Id = 7'),
                              (b'  Type = 6', b'  Type = 1'),
                              (b'FilFat = 1.000', b'FilFat = 1.000\n  Type = 6')]:
            with self.subTest(after=after), self.assertRaises(ValueError):
                check(data.replace(before, after, 1), state)
        for changed in [dict(state, routes=routes[::-1]), dict(state, routes=routes[:1]),
                        dict(state, routes=[dict(routes[0], depth=False), routes[1]]),
                        dict(state, parameters={**state['parameters'], b + '.FilMix': True}),
                        dict(state, parameters={**state['parameters'], 'effects.2.1.type_5.FilRes': .95}),
                        dict(state, units={})]:
            with self.assertRaises(ValueError):
                check(data, changed)

    def test_rack_filter_routes_preserve_depth_children_and_order(self):
        rows = ['FilRes = 0.5000 0.1000 2', '  Type = 4', '  Id = 0', '  ModMap = 2',
                '  Depth = 0.2000 0.0000 1', '    Type = 1', '    Id = 3',
                '    ModMap = 0', '    Depth = 1.0000',
                '  Type = 6', '  Id = 10', '  ModMap = 0', '  Depth = 0.0000']
        name = 'effects.1.1.type_5.FilRes'
        read = review['filter_value']
        value, routes = read(rows, name, ['sequencer.1', 'lfo.4'])
        self.assertEqual(value, .5)
        self.assertEqual([r['source'] for r in routes], ['sequencer.1', 'native.6.10'])
        self.assertEqual(routes[0]['depth_routes'], [dict(source='lfo.4', destination='depth',
                                                         mod_map=0, depth_unit='normalized', depth=1)])
        self.assertEqual(read(rows, name, [])[1][0]['source'], 'native.4.0')
        for kind, module in [(1, 'lfo'), (2, 'envelope'), (3, 'mseg'), (4, 'sequencer'),
                             (6, 'macro'), (7, 'envelope_follower')]:
            child = rows.copy()
            child[5] = f'    Type = {kind}'
            label = module + '.4'
            for sources, expected in [([label], label), ([], f'native.{kind}.3')]:
                result = read(child, name, sources)[1][0]['depth_routes'][0]
                self.assertEqual(result['source'], expected)
        for invalid in [rows[:-1], rows + rows[-4:], rows[:5] + rows[9:],
                        ['FilRes = 0.5000 0.1000 65'] + rows[1:]]:
            with self.assertRaises(ValueError):
                read(invalid, name, [])

    def test_sections_repetition_order_and_precision(self):
        keys = {('perform', 'PerTime'), ('source', 'SMorph')}
        data = (b'<perform>\r\nPerTime = 0.000\r\n  SMorph = 3\r\nSMorph = 2\r\n'
                b'<source>\r\nSMorph = 1\r\n<source>\r\nSMorph = 0\r\n')
        self.assertEqual(review['fields'](data, keys),
                         {('perform', 'PerTime'): ('0.000',), ('source', 'SMorph'): ('1', '0')})

    def test_compare_readback_keeps_source_positions_and_exact_native_text(self):
        midi = dict(MidiMonoMode='1', MidiMonoPitchbendRange='48', MIDICtrlA='1', MIDICtrlB='3',
                    MIDICtrlC='73', MIDICtrlD='74', MIDICtrlBipolar='1', HasMidiCC74AutoAssignment='1')
        perf = dict(PerCur='0', PerNum='8', PerModWl='11', PerOctav='0', PerTime='0.000')
        flags = dict(SMorph=['0']*4, SIntKSw=['0.0000']*4, SPCorMd=['0']*4,
                     LegLogN=['0.000'], LegXfad=['0.000'], LegMorph=['1'], LegPchMr=['0'],
                     LegArpKl=['0'], LegV1Arp=['1'], LegLfoRG=['0', '1'], LegLfRGS=['1', '0'])
        header = 'LegSpGai LegBtRed LegPorta LegClip LegSpVol LegArpSu LegAdGai LegGrFB LegEfAmp'.split()
        flags.update({key: ['0'] for key in header})
        gains = dict(zip('abcd', '0100'))
        state = dict(read_only_midi_extensions=midi, read_only_compatibility=flags,
                     read_only_performance=perf, read_only_spectral_noise_gain=gains)
        source = '<source>\nSMorph = 0\nSIntKSw = 0.0000\nSPCorMd = 0\n'
        data = ('<alchemypreset>\n' + ''.join(f'{key} = 0\n' for key in header) +
                '<arp>\nLegArpKl = 0\nLegV1Arp = 1\n<modulators>\nLfoNum = 2\n'
                '<lfo>\nLegLfoRG = 0\nLegLfRGS = 1\n<lfo>\nLegLfoRG = 1\nLegLfRGS = 0\n'
                '<perform>\n' + ''.join(f'{k} = {v}\n' for k, v in perf.items()) +
                '<morph>\nLegLogN = 0.000\nLegXfad = 0.000\nLegMorph = 1\nLegPchMr = 0\n' + source*4 + '<extensions>\n' +
                ''.join(f'{k} = {v}\n' for k, v in midi.items()) +
                ''.join(f'S{i}LegacySpectralNoiseGain = {v}\n' for i, v in enumerate('0100', 1)))
        check = review['compare_readback']
        check(data.replace('\n', '\r\n').encode(), state)
        for key, values in flags.items():
            for index, value in enumerate(values):
                wrong = values.copy()
                wrong[index] = '0' if value != '0' else '1'
                with self.subTest(key=key, index=index), self.assertRaises(ValueError):
                    check(data.encode(), dict(state, read_only_compatibility={**flags, key: wrong}))
        for key, raw in [('LegClip', '2'), ('LegLogN', '0'), ('SIntKSw', '0.000')]:
            export = data.replace(key + ' = ' + flags[key][0], key + ' = ' + raw).encode()
            other = {**flags, key: [raw] * len(flags[key])}
            with self.subTest(key=key), self.assertRaises(ValueError):
                check(export, dict(state, read_only_compatibility=other))
        for invalid in [dict(flags, unknown=['0']), dict(flags, LegLfoRG=['0']),
                        {k: v for k, v in flags.items() if k != 'LegClip'}]:
            with self.assertRaises(ValueError):
                check(data.encode(), dict(state, read_only_compatibility=invalid))
        for old, new in [('LfoNum = 2', 'LfoNum = 1'), ('<arp>', '<arp>\n<arp>'),
                         ('<lfo>\nLegLfoRG = 1', 'LegLfoRG = 1\n<lfo>'),
                         ('<extensions>', '<extensions>\nLegClip = 0')]:
            with self.subTest(old=old), self.assertRaises(ValueError):
                check(data.replace(old, new).encode(), state)
        key = 'midi.controller_bipolar'
        for flag in [True, False]:
            raw = '1' if flag else '0'
            bound = dict(state, parameters={key: flag}, units={key: 'bool'},
                         read_only_midi_extensions=dict(midi, MIDICtrlBipolar=raw))
            export = data.replace('MIDICtrlBipolar = 1', 'MIDICtrlBipolar = ' + raw).encode()
            check(export, bound)
            for invalid in [dict(parameters={key: int(flag)}), dict(parameters={key: not flag}),
                            dict(units={}), dict(choices={key: [0, 1]}), dict(route_destinations=[key])]:
                with self.assertRaises(ValueError):
                    check(export, dict(bound, **invalid))
        key = 'performance.time'
        bound = dict(state, parameters={key: 0}, units={key: 'normalized'})
        check(data.encode(), bound)
        for invalid in [True, 0.0001, 0.5, '0.000']:
            with self.assertRaises(ValueError):
                check(data.encode(), dict(bound, parameters={key: invalid}))
        for old, new in [('PerModWl = 11', 'PerModWl = 1'), ('PerModWl = 11', ''),
                         ('PerModWl = 11', 'PerModWl = 11\nPerModWl = 11'),
                         ('PerTime = 0.000', 'PerTime = 0'), ('LegXfad = 0.000', ''),
                         ('MIDICtrlA = 1', 'MIDICtrlA = 2'), ('<extensions>', '<other>'),
                         ('2LegacySpectralNoiseGain = 1', '2LegacySpectralNoiseGain = 0'),
                         ('<source>\nSMorph = 0', 'SMorph = 0\n<source>')]:
            with self.subTest(old=old), self.assertRaises(ValueError):
                check(data.replace(old, new, 1).encode(), state)

    def test_source_timing_requires_each_saved_value(self):
        check = review['check_source_timing']
        settings = {'HasExtraLoopAndTempoParameters': '1', 'LegacyCRStartEnd': '0'}
        params = {}
        for i, source in enumerate('abcd'):
            for j, key in enumerate(('End', 'GrTDel', 'GrTInt')):
                value = (i * 3 + j) / 16
                settings[source.upper() + '-' + key] = f'{value:.4f}'
                name = 'end' if j == 0 else 'granular.' + key
                params['source.' + source + '.' + name] = value
        check(settings, params)
        check(settings, {})
        for i, source in enumerate('abcd'):
            value = (i + 1) / 8
            settings[source.upper() + '-SSTempo'] = f'{value:.8f}'
            params['source.' + source + '.SSTempo'] = value
        check(settings, params)
        with self.assertRaises(ValueError):
            check(settings, {k: v for k, v in params.items() if k != 'source.c.SSTempo'})
        with self.assertRaises(ValueError):
            check({**settings, 'C-SSTempo': '0.3750'}, params)
        for key in params:
            for bad in [True, None, -1, 2, params[key] + 0.00001]:
                with self.assertRaises(ValueError):
                    check(settings, {**params, key: bad})
        with self.assertRaises(ValueError):
            check(dict(settings, LegacyCRStartEnd='1'), params)

    def test_saved_settings_compare_exact_values_and_redact_metadata(self):
        with (review['DOCS'] / 'alchemy-review.csv').open(newline='') as f:
            rows = list(csv.DictReader(f))
        rows.extend({'Section': 'extensions', 'Native key': f'{s}-{k}'}
                    for s in 'ABCD' for k in ('End', 'GrTDel', 'GrTInt', 'SSTempo'))
        skip = {'MidiMonoMode', 'MidiMonoPitchbendRange', 'MIDICtrlA', 'MIDICtrlB',
                'MIDICtrlC', 'MIDICtrlD', 'MIDICtrlBipolar', 'HasMidiCC74AutoAssignment'}
        skip.update(f'S{i}LegacySpectralNoiseGain' for i in range(1, 5))
        report = {}
        lines = []
        for section in ['alchemypreset', 'extensions']:
            lines.append('<' + section + '>')
            for row in rows:
                key = row['Native key']
                if row['Section'] != section or key in skip:
                    continue
                val = {'DataLoc': '', 'UserData': 'private', 'PrsetLoc': 'folder',
                       'RmOctKey': '-1', 'A-GrTDel': '0.0000'}.get(key, '1')
                lines.append(f'{key} = {val}')
                report[key] = {'DataLoc': 'empty', 'UserData': 'present', 'PrsetLoc': 'present'}.get(key, val)
        check = review['check_saved_settings']
        data = '\n'.join(lines).encode()
        check(data, report)
        for bad in [dict(report, UserData='private'), dict(report, DataLoc='present'),
                    dict(report, RmOctKey=1), dict(report, extra='0'), {}]:
            with self.assertRaises(ValueError):
                check(data, bad)
        for bad in [data.replace(b'0.0000', b'0'), data.replace(b'<extensions>', b'<other>'),
                    data + b'\nMaxPartials = 1', data.replace(b'RmOctKey = -1', b'')]:
            with self.assertRaises(ValueError):
                check(bad, report)
        with self.assertRaises(ValueError):
            check(data.replace(b'RmOctKey = -1', b'RmOctKey = private'), dict(report, RmOctKey='private'))

    def test_absence_is_not_a_value_and_reopen_changes_take_precedence(self):
        key = ('perform', 'PerTime')
        a, b = {key: ('0.000',)}, {key: ('0',)}
        files = dict(equal=a, added={}, changed=b, removed=a, absent={}, lost=a, gained={})
        pairs = dict(equal=(a, a), added=(a, a), changed=(a, a), removed=({}, {}),
                     absent=({}, {}), lost=(a, {}), gained=({}, b))
        self.assertEqual(list(review['summarize']({key}, files, pairs)),
                         [(*key, 4, 2, 1, 1, 1, 1, 1, 1, 2)])

    def test_published_review_covers_each_unresolved_field_and_pair(self):
        docs = review['DOCS']
        with (docs / 'alchemy-section-coverage.csv').open(newline='') as f:
            keys = {(r['Section'], r['Native key']) for r in csv.DictReader(f) if r['Binding review'] == 'Review'}
        with (docs / 'alchemy-review.csv').open(newline='') as f:
            rows = csv.reader(f)
            self.assertEqual(tuple(next(rows)), review['COLUMNS'])
            rows = list(rows)
        self.assertEqual([(r[0], r[1]) for r in rows], sorted(keys))
        pairs = sum(line.endswith('.acp` |') for line in (docs / 'alchemy-legacy-recall.md').read_text().splitlines())
        self.assertGreater(pairs, 0)
        guide = (docs / 'alchemy-qualification.md').read_text()
        self.assertIn(f'[{pairs} pairs of legacy exports](alchemy-legacy-recall.md)', guide)
        self.assertIn('[field comparison](alchemy-review.csv)', guide)
        varying = {row[1] for row in rows if int(row[3]) > 1}
        self.assertEqual(varying, {'GuiMode', 'Quality', 'LegMorphLinXF', 'MidiMonoMode',
                                   'MidiMonoPitchbendRange', 'PresetMilestone', 'S3LegacySpectralNoiseGain',
                                   'PerNum'})
        self.assertIn(f'{len(varying)} fields had multiple values', guide)
        self.assertEqual({row[1]: int(row[4]) for row in rows if int(row[4]) > 1},
                         {'S1LegacySpectralNoiseGain': 2, 'S2LegacySpectralNoiseGain': 2,
                          'S3LegacySpectralNoiseGain': 2})
        self.assertEqual(sum(int(row[5]) == pairs for row in rows), 9)
        self.assertEqual(sum(int(row[6]) == pairs for row in rows), 41)
        self.assertEqual({row[1]: int(row[7]) for row in rows if int(row[7])},
                         {'GuiMode': 5, 'Quality': pairs})
        for row in rows:
            self.assertEqual(len(row), len(review['COLUMNS']))
            samples, installed, exported, *counts = map(int, row[2:])
            self.assertTrue(0 <= installed <= samples <= 458)
            self.assertTrue(0 <= exported <= pairs)
            self.assertTrue(all(n >= 0 for n in counts))
            self.assertEqual(sum(counts), pairs)
            self.assertEqual(counts[-1], 0)
