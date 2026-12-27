from copy import deepcopy
from pathlib import Path
import hashlib
import runpy
import unittest

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))


class FactoryPair(unittest.TestCase):
    def setUp(self):
        self.first = dict(preset='Example', project_ref='p', target_ref='t', instrument_ref='i',
                          operation='plugin.load_alchemy_preset', success=True, verified=True,
                          write_attempted=True, state='A', verify_source='native_alchemy_save_copy',
                          sound_fingerprint='b'*64, parameters={'level': 1}, routes=[], samples=[],
                          sample_digest=hashlib.sha256(b'a=' + b'c'*64).hexdigest(),
                          source_digests={'a': 'c'*64}, read_only_pairs={}, read_only_zone_values={})
        self.second = dict(self.first, project_ref='p2', target_ref='t2', instrument_ref='i2',
                           operation='plugin.get_alchemy_state', write_attempted=False)
        self.first['loaded_preset'] = dict(name='Example', category='z_Legacy/Pad', origin='factory', sha256='a'*64)
        location = hashlib.sha256(b'factory/z_Legacy/Pad/Example.acp').hexdigest()
        self.references = ({location: 'a'*64}, {'a'*64: 'b'*64})

    def test_effect_readback_survives_reopening(self):
        setup = {'effects.1.1.type_22': {'CoPBasMd': '0.000'}}
        a = dict(self.first, read_only_effect_settings=setup, rack_filter_settings={})
        for b in (self.second, dict(self.second, read_only_effect_settings={}),
                  dict(self.second, read_only_effect_settings={'effects.1.1.type_22': {'CoPBasMd': 0}})):
            with self.assertRaisesRegex(ValueError, 'read-only effect settings'):
                pair['compare_state'](a, b, *self.references)

    def test_rack_filter_readback_must_survive_reopening(self):
        compare = pair['compare_state']
        settings = {'effects.1.2.type_5': dict(FilType='0', FilVer='1.000', FilFat='0.000')}
        a = dict(self.first, rack_filter_settings=settings, read_only_saved_settings={})
        for b in (self.second, dict(self.second, rack_filter_settings={})):
            with self.assertRaisesRegex(ValueError, 'rack filter settings'):
                compare(a, b, *self.references)

    def test_midi_extensions_require_both_complete_native_reports(self):
        midi = dict(MidiMonoMode='1', MidiMonoPitchbendRange='48', MIDICtrlA='1', MIDICtrlB='3',
                    MIDICtrlC='73', MIDICtrlD='74', MIDICtrlBipolar='1', HasMidiCC74AutoAssignment='1')
        compare = pair['compare_state']
        first = dict(self.first, read_only_midi_extensions=midi)
        back = dict(self.second, read_only_midi_extensions=midi)
        compare(first, back, *self.references)
        settings = {str(i): '1' for i in range(49)}
        saved = dict(first, read_only_saved_settings=settings)
        reopened = dict(back, read_only_saved_settings=settings)
        compare(saved, reopened, *self.references)
        for a, b in [(saved, back), (first, reopened),
                     (saved, dict(reopened, read_only_saved_settings={**settings, '1': '0'})),
                     (dict(first, read_only_saved_settings={}), dict(back, read_only_saved_settings={}))]:
            with self.assertRaises(ValueError):
                compare(a, b, *self.references)
        for a, b in [(first, self.second), (self.first, back),
                     (first, dict(back, read_only_midi_extensions=dict(midi, MidiMonoMode='0')))]:
            with self.assertRaises(ValueError):
                compare(a, b, *self.references)
        for bad in [{}, dict(midi, extra='0'), dict(midi, MIDICtrlA=True), dict(midi, MIDICtrlD='074'),
                    dict(midi, MIDICtrlB=str(2**64)), dict(midi, MidiMonoPitchbendRange='-1')]:
            with self.assertRaises(ValueError):
                compare(dict(first, read_only_midi_extensions=bad),
                        dict(back, read_only_midi_extensions=bad), *self.references)

    def test_midi_readback_matches_independent_native_copies(self):
        from tempfile import TemporaryDirectory
        midi = dict(MidiMonoMode='1', MidiMonoPitchbendRange='48', MIDICtrlA='1', MIDICtrlB='3',
                    MIDICtrlC='73', MIDICtrlD='74', MIDICtrlBipolar='1', HasMidiCC74AutoAssignment='1')
        body = ['<alchemypreset>', 'Version = 166', 'Product = Alchemy', 'Attribs = ', '<filters>',
                'F2Res = 1.0000', '<extensions>', *(f'{k} = {v}' for k, v in midi.items())]
        sound = hashlib.sha256('\n'.join(body).encode()).hexdigest()
        state = dict(sound_fingerprint=sound, read_only_midi_extensions=midi)
        check = pair['check_midi_copies']
        with TemporaryDirectory() as directory:
            paths = [Path(directory) / (label + '.acp') for label in ('before', 'after')]
            for path in paths:
                data = body[:1] + ['Name = ' + path.stem] + body[1:]
                path.write_bytes(('\r\n'.join(data) + '\r\n').encode())
            check([state, state], paths)
            for copies in [None, [paths[0], paths[0]]]:
                with self.assertRaises(ValueError):
                    check([state, state], copies)
            for altered in [dict(state, sound_fingerprint='b'*64),
                            dict(state, read_only_midi_extensions=dict(midi, MIDICtrlA='2'))]:
                with self.assertRaises(ValueError):
                    check([state, altered], paths)
            paths[1].write_bytes(paths[0].read_bytes())
            with self.assertRaises(ValueError):
                check([state, state], paths)

    def test_controls_recall_requires_both_views_and_the_enabled_flag(self):
        first, second = deepcopy(self.first), deepcopy(self.second)
        first.update(recall_method='factory_controls_view', required_reopen_view='controls')
        flag = 'source.a.zone.1.loop_crossfade'
        for state in (first, second):
            state.update(editor_layout={'view': 'controls'}, parameters={flag: True})
        compare = pair['compare_state']
        compare(first, second, *self.references, controls_recall=True)
        with self.assertRaises(ValueError):
            compare(first, second, *self.references)
        for target in (first, second):
            for edit in [dict(editor_layout={'view': 'editor'}), dict(parameters={flag: 1}),
                         dict(parameters={flag: False}), dict(parameters={})]:
                with self.assertRaises(ValueError):
                    compare(dict(first, **edit) if target is first else first,
                            dict(second, **edit) if target is second else second,
                            *self.references, controls_recall=True)
        for field in ('recall_method', 'required_reopen_view'):
            changed = dict(first)
            del changed[field]
            with self.assertRaises(ValueError):
                compare(changed, second, *self.references, controls_recall=True)

    def test_chord_recall_requires_zone_58_even_when_zone_one_is_enabled(self):
        revision = pair['CHORD_REVISION']
        self.first['loaded_preset']['sha256'] = revision
        self.first.update(recall_method='factory_controls_view', required_reopen_view='controls')
        refs = ({next(iter(self.references[0])): revision}, {revision: 'b'*64})
        flag = 'source.a.zone.58.loop_crossfade'
        for state in (self.first, self.second):
            state.update(editor_layout={'view': 'controls'},
                         parameters={'source.a.zone.1.loop_crossfade': True, flag: False})
        with self.assertRaises(ValueError):
            pair['compare_state'](self.first, self.second, *refs, controls_recall=True)
        for state in (self.first, self.second):
            state['parameters'][flag] = True
        pair['compare_state'](self.first, self.second, *refs, controls_recall=True)

    def test_chord_loss_only_accepts_the_recorded_zone(self):
        revision = pair['CHORD_REVISION']
        self.first['loaded_preset']['sha256'] = revision
        refs = ({next(iter(self.references[0])): revision}, {revision: 'b'*64})
        self.second['sound_fingerprint'] = 'c'*64
        self.first['parameters'] = {f'source.a.zone.{n}.loop_crossfade': True for n in (1, 17, 58)}
        for n in (1, 17, 58):
            self.second['parameters'] = {**self.first['parameters'], f'source.a.zone.{n}.loop_crossfade': False}
            if n == 58:
                pair['compare_state'](self.first, self.second, *refs, crossfade_loss=True)
            else:
                with self.assertRaises(ValueError):
                    pair['compare_state'](self.first, self.second, *refs, crossfade_loss=True)

    def test_delayed_indexing_preserves_other_tags_and_sound_records(self):
        from tempfile import TemporaryDirectory
        header = '<alchemypreset>\nVersion = 166\nProduct = Alchemy\nAttribs = '
        body = '\n<source>\nOpaque = 1\n<extensions>'
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'copy.acp'

            def fingerprint(tags, sound=body):
                path.write_text(header.replace('Version = ', 'Name = Example\nVersion = ') + tags + sound)
                return pair['native_copy'](path)[2]

            self.assertEqual(len(pair['PENDING_BROWSER_TAGS']), 2)
            for tags in pair['PENDING_BROWSER_TAGS']:
                indexed = '1,' + tags + ',30000,30026'
                expected = hashlib.sha256((header + indexed + body).encode()).hexdigest()
                for variant in [tags, tags + ',1', indexed]:
                    self.assertEqual(fingerprint(variant), expected)
                changed = tags[:-1] + '2'
                self.assertEqual(fingerprint(changed), hashlib.sha256((header + changed + body).encode()).hexdigest())
                self.assertNotEqual(fingerprint(tags, body.replace('Opaque = 1', 'Opaque = 2')), expected)

    def test_independent_controls_exports_check_the_affected_zone(self):
        from tempfile import TemporaryDirectory
        header = "<alchemypreset>\nVersion = 166\nProduct = Alchemy\nAttribs = 4015,5116\n<source>\n"
        with TemporaryDirectory() as directory:
            paths = [Path(directory) / name for name in ('before.acp', 'after.acp')]
            for revision, number, file in [(pair['CHORD_REVISION'], 58, 'tone.wav'),
                                           (pair['VILLAIN_REVISION'], 19, 'tone.wav'),
                                           (pair['NITROGEN_REVISION'], 17, 'tone.wav'),
                                           (pair['ARP_REVISION'], 17, 'tone.wav'),
                                           (pair['FLUTE_REVISION'], 1, '')]:
                prefix = header + '<zone>\nZnLoopXE = 0\n' * (number - 1)
                data = prefix + f'<zone>\nZnFile = {file}\nZnLoopXE = 1\n<extensions>'
                before = data.replace('Version = ', 'Name = First\nVersion = ')
                after = data.replace('Version = ', 'Name = Second\nVersion = ').replace('4015,5116', '1,4015,5116,30000,30026')
                paths[0].write_text(before)
                paths[1].write_text(after)
                state = dict(loaded_preset=dict(sha256=revision), sound_fingerprint=hashlib.sha256(data.encode()).hexdigest())
                check = pair['check_controls_copies']
                check(state, state, paths)
                with self.assertRaises(ValueError):
                    check(state, state, [paths[0], paths[0]])
                for changed in [before, after.replace('ZnLoopXE = 1', 'ZnLoopXE = 0'),
                                after + '\nOpaque = 1', 'unexpected\n' + after]:
                    paths[1].write_text(changed)
                    with self.assertRaises(ValueError):
                        check(state, state, paths)

    def test_crossfade_cannot_come_from_a_different_source(self):
        from tempfile import TemporaryDirectory
        header = ("<alchemypreset>\nName = First\nVersion = 166\nProduct = Alchemy\n"
                  "Attribs = 4015,5116\n")
        zone = "<zone>\nZnFile = tone.wav\nZnLoopXE = 1\n"
        source = "<source>\n"
        with TemporaryDirectory() as directory:
            path = Path(directory) / "probe.acp"
            for sections, target in [(source + source + zone, 1), (zone + source, 1),
                                     (source + zone * 18 + source + zone, 19),
                                     (source + zone.replace("ZnFile = tone.wav\n", ""), 1),
                                     (source + zone.replace("ZnFile", "ZnFile = a.wav\nZnFile"), 1)]:
                path.write_text(header + sections + "<extensions>")
                with self.subTest(sections=sections), self.assertRaises(ValueError):
                    pair["controls_copy"](path, target)

    def test_stale_or_unverified_reads(self):
        compare = pair['compare_state']
        compare(self.first, self.second, *self.references)
        for key in ('project_ref', 'target_ref', 'instrument_ref'):
            with self.subTest(key=key), self.assertRaises(ValueError):
                compare(self.first, dict(self.second, **{key: self.first[key]}), *self.references)
        for edit in [dict(verified=False), dict(state='B'), dict(write_attempted=True),
                     dict(verify_source='cached'), dict(parameters={'level': .9}), dict(routes=[1]),
                     dict(sample_digest='different'), dict(read_only_pairs={'pan': [.2, .1]})]:
            with self.subTest(edit=edit), self.assertRaises(ValueError):
                compare(self.first, dict(self.second, **edit), *self.references)

    def test_bundled_root_revision_has_no_category_component(self):
        coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
        revisions, _ = coverage['reference_tables']()
        for name, label in [('#init', 'User Initialize'), ('#default', 'User Default')]:
            location = hashlib.sha256(f'bundled/{name}.acp'.encode()).hexdigest()
            revision = revisions[location]
            preset = dict(name=name, category='', origin='bundled', sha256=revision)
            a = dict(self.first, preset=label, samples={}, source_digests={}, loaded_preset=preset)
            reopened = 'Default Preset' if name == '#default' else label
            b = dict(self.second, preset=reopened, samples={}, source_digests={})
            del a['sample_digest'], b['sample_digest']
            pins = {revision: a['sound_fingerprint']}
            pair['compare_state'](a, b, revisions, pins)
            with self.assertRaises(ValueError):
                pair['compare_state'](a, dict(b, preset='Manual'), revisions, pins)
            for wrong in (name, 'Manual', 'User Default' if name == '#init' else 'User Initialize'):
                with self.assertRaises(ValueError):
                    pair['compare_state'](dict(a, preset=wrong), dict(b, preset=wrong), revisions, pins)
            for change in [dict(category='.'), dict(category='z_Legacy'), dict(origin='user'),
                           dict(origin='factory'), dict(sha256='f'*64)]:
                with self.assertRaises(ValueError):
                    pair['compare_state'](dict(a, loaded_preset=dict(preset, **change)), b, revisions, pins)

    def test_sample_free_recall_requires_a_known_empty_media_revision(self):
        coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
        revisions, pins = coverage['reference_tables']()
        compare = pair['compare_state']

        def states(bank, name):
            category = 'z_Legacy/' + bank
            location = hashlib.sha256(f'factory/{category}/{name}.acp'.encode()).hexdigest()
            revision = revisions[location]
            first = dict(self.first, preset=name, samples={}, source_digests={}, sound_fingerprint=pins[revision],
                         loaded_preset=dict(origin='factory', name=name, category=category, sha256=revision))
            second = dict(self.second, preset=name, samples={}, source_digests={}, sound_fingerprint=pins[revision])
            del first['sample_digest'], second['sample_digest']
            return first, second

        a, b = states('Arpeggiated', 'Light Glider')
        compare(a, b, revisions, pins)
        for change in [dict(sample_digest=None), dict(sample_digest='unexpected'),
                       dict(samples={'a': 'replacement'}), dict(source_digests={'a': 'other'})]:
            with self.assertRaises(ValueError):
                compare(dict(a, **change), dict(b, **change), revisions, pins)
        with self.assertRaises(ValueError):
            compare(*states('Drums', 'Metallic Percussion'), revisions, pins)

    def test_compatibility_report_must_match_when_present(self):
        compare = pair['compare_state']
        flags = {'LegLfoRG': ['1', '0']}
        first = dict(self.first, read_only_compatibility=flags)
        second = dict(self.second, read_only_compatibility=flags)
        compare(first, second, *self.references)
        for a, b in [(first, self.second), (self.first, second),
                     (first, dict(second, read_only_compatibility={'LegLfoRG': ['0', '1']})),
                     (dict(first, read_only_compatibility={}), dict(second, read_only_compatibility={}))]:
            with self.assertRaises(ValueError):
                compare(a, b, *self.references)

    def test_spectral_noise_gain_flags_when_reported(self):
        compare = pair['compare_state']
        flags = dict(a='1', b='1', c='1', d='0')
        first = dict(self.first, read_only_spectral_noise_gain=flags)
        second = dict(self.second, read_only_spectral_noise_gain=flags)
        compare(first, second, *self.references)
        for a, b in [(self.first, second), (first, self.second),
                     (first, dict(second, read_only_spectral_noise_gain=dict(flags, a='0')))]:
            with self.assertRaises(ValueError):
                compare(a, b, *self.references)
        for bad in [{}, None, list(flags.values()), dict(flags, d=True), dict(flags, a=1),
                    dict(flags, a='2'), dict(flags, e='0'), dict(a='1', b='1', c='1')]:
            with self.assertRaises(ValueError):
                compare(dict(first, read_only_spectral_noise_gain=bad),
                        dict(second, read_only_spectral_noise_gain=bad), *self.references)

    def test_controller_polarity_requires_exact_boolean_and_native_row(self):
        key = 'midi.controller_bipolar'
        compare = pair['compare_state']
        for flag in [True, False]:
            midi = dict.fromkeys(pair['MIDI_KEYS'], '1')
            midi['MIDICtrlBipolar'] = str(int(flag))
            metadata = dict(units={key: 'bool'}, parameters={key: flag}, read_only_midi_extensions=midi)
            a, b = dict(self.first, **metadata), dict(self.second, **metadata)
            compare(a, b, *self.references)
            for bad in [dict(parameters={key: int(flag)}), dict(parameters={key: not flag}),
                        dict(units={}), dict(choices={key: [0, 1]}), dict(route_destinations=[key])]:
                with self.assertRaises(ValueError):
                    compare(dict(a, **bad), dict(b, **bad), *self.references)

    def test_performance_time_requires_exact_three_digit_native_value(self):
        key = 'performance.time'
        compare = pair['compare_state']
        for v, raw in [(0, '0.000'), (0.123, '0.123'), (0.5, '0.500'), (1, '1.000')]:
            header = dict(PerNum='7', PerCur='0', PerOctav='0', PerModWl='6', PerTime=raw)
            metadata = dict(units={key: 'normalized'}, parameters={key: v}, read_only_performance=header,
                            read_only_compatibility=dict(LegLogN=['0.000'], LegXfad=['0.000']))
            a, b = dict(self.first, **metadata), dict(self.second, **metadata)
            compare(a, b, *self.references)
            for bad in [dict(units={}), dict(units={key: 'seconds'}), dict(parameters={key: True}),
                        dict(parameters={key: v + 0.0001}), dict(choices={key: [v]}),
                        dict(read_only_performance=dict(header, PerTime=raw+'0')),
                        dict(parameters={key: 2}, read_only_performance=dict(header, PerTime='2.000'))]:
                with self.assertRaises(ValueError):
                    compare(dict(a, **bad), dict(b, **bad), *self.references)
            with self.assertRaises(ValueError):
                compare(a, dict(b, units={}), *self.references)

    def test_wheel_binding_requires_matching_native_index_and_choices(self):
        key = 'performance.mod_wheel_target'
        compare = pair['compare_state']
        metadata = dict(choices={key: list(range(8))}, units={key: 'native_index'},
                        parameters={key: 1}, read_only_compatibility=dict(LegLogN=['0.000'], LegXfad=['0.000']),
                        read_only_performance=dict(PerNum='7', PerCur='0', PerOctav='0', PerModWl='1', PerTime='0.000'))
        first = dict(self.first, **metadata)
        second = dict(self.second, **metadata)
        compare(first, second, *self.references)
        for bad in [dict(parameters={key: True}), dict(parameters={key: 0}), dict(parameters={key: 8}),
                    dict(read_only_performance={}), dict(choices={key: list(range(9))}), dict(units={})]:
            with self.assertRaises(ValueError):
                compare(dict(first, **bad), dict(second, **bad), *self.references)
        with self.assertRaises(ValueError):
            compare(first, dict(second, choices={}), *self.references)

        expanded = dict(choices={key: list(range(16))})
        with self.assertRaises(ValueError):
            compare(first, dict(second, **expanded), *self.references)
        for index in (8, 15, 16):
            change = dict(expanded, parameters={key: index},
                          read_only_performance=dict(metadata['read_only_performance'], PerModWl=str(index)))
            args = (dict(first, **change), dict(second, **change), *self.references)
            if index == 16:
                with self.assertRaises(ValueError):
                    compare(*args)
            else:
                compare(*args)

        menu = list(range(16)) + [17]
        for index in (0, 15, 17, 18, 19, 21, 23, 24, 25, 26, 27):
            change = dict(choices={key: menu}, parameters={key: index},
                          read_only_performance=dict(metadata['read_only_performance'], PerModWl=str(index)))
            compare(dict(first, **change), dict(second, **change), *self.references)
        for index in (16, 20, 22, 28):
            change = dict(choices={key: menu}, parameters={key: index},
                          read_only_performance=dict(metadata['read_only_performance'], PerModWl=str(index)))
            with self.assertRaises(ValueError):
                compare(dict(first, **change), dict(second, **change), *self.references)
        for bad_menu in (menu + [18], list(range(18)), list(range(16))):
            change = dict(choices={key: bad_menu}, parameters={key: 18},
                          read_only_performance=dict(metadata['read_only_performance'], PerModWl='18'))
            with self.assertRaises(ValueError):
                compare(dict(first, **change), dict(second, **change), *self.references)

    def test_performance_header_and_both_morph_rows_survive_reopen(self):
        header = dict(PerNum='8', PerCur='0', PerOctav='0', PerModWl='2', PerTime='0.000')
        flags = dict(LegLogN=['0.000'], LegXfad=['0.000'])
        first = dict(self.first, read_only_performance=header, read_only_compatibility=flags)
        second = dict(self.second, read_only_performance=header, read_only_compatibility=flags)
        compare = pair['compare_state']
        compare(first, second, *self.references)
        for key in header:
            altered = dict(header, **{key: header[key] + '0'})
            with self.assertRaises(ValueError):
                compare(first, dict(second, read_only_performance=altered), *self.references)
        for change in [dict(read_only_performance=value) for value in
                       [{}, dict(header, PerNum='9'), dict(header, PerCur=0), dict(header, PerTime='NaN')]] + [
                           dict(read_only_compatibility={key: ['0.000']}) for key in flags]:
            with self.assertRaises(ValueError):
                compare(dict(first, **change), dict(second, **change), *self.references)
        for target in (first, second):
            without = target.copy()
            del without['read_only_performance']
            with self.assertRaises(ValueError):
                compare(without if target is first else first, without if target is second else second, *self.references)

    def test_matching_but_inconsistent_media(self):
        for edit in [dict(source_digests={}), dict(source_digests={'a': 'd'*64}), dict(sample_digest='e'*64)]:
            with self.assertRaises(ValueError):
                pair['compare_state'](dict(self.first, **edit), dict(self.second, **edit), *self.references)

    def test_parameter_types_cannot_change_on_reopen(self):
        with self.assertRaises(ValueError):
            pair['compare_state'](self.first, dict(self.second, parameters={'level': True}), *self.references)

    def test_matching_wrong_sound_or_revision(self):
        compare = pair['compare_state']
        other = deepcopy(self.first)
        other['loaded_preset']['sha256'] = 'c'*64
        with self.assertRaises(ValueError):
            compare(other, self.second, *self.references)
        with self.assertRaises(ValueError):
            compare(dict(self.first, sound_fingerprint='d'*64), dict(self.second, sound_fingerprint='d'*64),
                    *self.references)

    def test_crossfade_audit_is_strict_and_separate_from_matches(self):
        flag = 'source.a.zone.1.loop_crossfade'
        first = dict(self.first, parameters={flag: True, 'level': 1})
        second = dict(self.second, parameters={flag: False, 'level': 1}, sound_fingerprint='c'*64)
        compare = pair['compare_state']
        with self.assertRaises(ValueError):
            compare(first, second, *self.references)
        compare(first, second, *self.references, crossfade_loss=True)
        for edit in [dict(parameters={flag: 0, 'level': 1}), dict(parameters={flag: False, 'level': .9}),
                     dict(parameters={flag: False, 'level': True}),
                     dict(parameters=first['parameters']), dict(sound_fingerprint='b'*64),
                     dict(samples=['substitution']), dict(routes=[1]), dict(target_ref='t')]:
            with self.subTest(edit=edit), self.assertRaises(ValueError):
                compare(first, dict(second, **edit), *self.references, crossfade_loss=True)

    def test_peak_context_keeps_both_levels_and_never_waives_a_failure(self):
        context = pair['peak_context']([0, 100, 5, 10], [0, 0, 2, 10])
        self.assertEqual(context['first'], dict(peak_hz=10, other_peak_hz=30, other_peak_relative_db=-10.0))
        self.assertEqual(context['reopened'], dict(peak_hz=30, other_peak_hz=10, other_peak_relative_db=None))
        self.assertEqual(pair['differences'](dict(peak=10, rms=-30, centroid=50),
                                             dict(peak=30, rms=-30, centroid=50)), ['peak'])
        for bad in [[], [0, 0], [1, 0, 0]]:
            with self.assertRaises(ValueError):
                pair['peak_context']([1, 0], bad)

    def test_peak_windows_locate_a_single_reversal_without_changing_the_gate(self):
        try:
            import numpy as np
        except ImportError:
            self.skipTest('PCM analysis requires NumPy')
        a = np.zeros((4, 2401))
        a[:3, 13] = 1
        b = a.copy()
        b[2, 6] = 4
        full = [s.mean(axis=0) for s in (a, b)]
        windows = pair['peak_windows']([a, b], full)
        self.assertEqual([w['alone']['reopened_hz'] for w in windows], [130, 130, 60, None])
        self.assertEqual([w['omitted']['reopened_hz'] for w in windows], [60, 60, 130, 60])
        self.assertEqual(windows[2]['alone']['first_hz'], 130)
        self.assertEqual(pair['peak_context'](*full)['reopened']['peak_hz'], 60)
        for wrong in (a, b[:3], -b, np.full_like(b, np.nan)):
            with self.assertRaises(ValueError):
                pair['peak_windows']([a, wrong], full)

    def test_level_bands_split_at_100_hz_and_preserve_each_stereo_second(self):
        try:
            import numpy as np
        except ImportError:
            self.skipTest('PCM analysis requires NumPy')
        x = np.zeros((8, 48000, 2))
        t = np.arange(48000) / 48000
        x[0, :, 0] = np.sin(2 * np.pi * 99 * t)
        x[0, :, 1] = np.cos(2 * np.pi * 100 * t) / 2
        x[1, :, :] = [0.5, -0.5]
        x[7, ::2, :] = 0.25
        x[7, 1::2, :] = -0.25
        result = pair['level_bands'](x.reshape(-1, 2))
        np.testing.assert_allclose(result['below_100_hz'], [.25, .25, 0, 0, 0, 0, 0, 0], atol=1e-14)
        np.testing.assert_allclose(result['from_100_hz'], [.0625, 0, 0, 0, 0, 0, 0, .0625], atol=1e-14)
        with self.assertRaises(ValueError):
            pair['level_bands'](x.reshape(-1, 2)[:-1])

    def test_level_changes_use_linear_energy_and_preserve_order(self):
        import math
        first = dict(below_100_hz=[.125]*8, from_100_hz=[.125]*8)
        second = dict(below_100_hz=[.125]*7+[.5], from_100_hz=[.125]*7+[0])
        report = pair['level_changes'](first, second)
        self.assertAlmostEqual(report['stereo']['full_db'], 10*math.log10(9/8))
        self.assertAlmostEqual(report['stereo']['omitting_second_db'][0], 10*math.log10(8/7))
        self.assertEqual(report['stereo']['omitting_second_db'][-1], 0)
        self.assertAlmostEqual(report['below_100_hz']['by_second_db'][-1], 10*math.log10(4))
        self.assertIsNone(report['from_100_hz']['by_second_db'][-1])
        self.assertAlmostEqual(pair['level_changes'](second, first)['stereo']['full_db'],
                               -report['stereo']['full_db'])

    def test_level_changes_do_not_lose_the_quiet_tail(self):
        a = dict(below_100_hz=[.5]+[0]*7, from_100_hz=[0]*7+[1e-24])
        b = dict(a, from_100_hz=[0]*7+[2e-24])
        levels = pair['level_changes'](a, b)
        self.assertAlmostEqual(levels['stereo']['omitting_second_db'][0], 3.0103, places=4)
        self.assertIsNone(levels['below_100_hz']['omitting_second_db'][0])
        self.assertIsNone(levels['stereo']['by_second_db'][1])
        for invalid in ([], [0]*7, [0]*9, [True]*8, [float('nan')]*8, [-.1]*8, [1.2]*8):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                pair['level_changes'](a, dict(b, from_100_hz=invalid))

    def test_phrase_halves_preserve_gate_and_separate_silent_tail(self):
        try:
            import numpy as np
        except ImportError:
            self.skipTest('PCM analysis requires NumPy')
        t = np.arange(192000) / 48000

        def tone(hz, scale):
            x = (np.sin(2 * np.pi * hz * t) * scale).round().astype('<i4')
            return np.column_stack((x, -x)).view('u1').reshape(-1, 4)[:, :3].tobytes()

        head = tone(270, 100000)
        tail = tone(130, 200000)
        halves = []
        original, power = pair['analyze_pcm'](head + tail)
        measured, spectrum = pair['analyze_pcm'](head + tail, halves=halves)
        self.assertEqual(original, measured)
        np.testing.assert_array_equal(power, spectrum)
        first, last = halves[0]
        self.assertEqual((first['peak'], last['peak']), (270, 130))
        self.assertEqual(first['centroid'], original['centroid'])
        self.assertAlmostEqual(last['centroid'], pair['analyze_pcm'](tail + head)[0]['centroid'])
        self.assertAlmostEqual(last['rms'] - first['rms'], 6.0206, places=4)
        pair['analyze_pcm'](head + bytes(len(tail)), halves=halves)
        self.assertEqual(halves[1][1], dict(rms=None, peak=None, centroid=None))

    def test_phrase_halves_require_repeated_notes(self):
        import contextlib
        import io
        args = ['x'] * 6 + ['--phrase-halves']
        self.assertTrue(pair['parse_args'](args).phrase_halves)
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
            pair['parse_args'](args + ['--sustained-diagnostic'])

    def test_silent_frame_requires_both_channels_below_threshold(self):
        import tempfile
        import wave
        try:
            import numpy
        except ImportError:
            self.skipTest('PCM analysis requires NumPy')
        low, high = (v.to_bytes(3, 'little', signed=True) for v in (8388, -8389))
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'stereo.wav'
            with wave.open(str(path), 'wb') as stream:
                stream.setparams((2, 3, 48000, 384000, 'NONE', ''))
                stream.writeframes((low + low + low + high + high + low + high + high) * 96000)
            metrics = pair['audio'](path)
            seconds = []
            detailed, power = pair['analyze_audio'](path, include_bands=True, second_spectra=seconds)
            windows = pair['peak_windows'](seconds * 2, [power, power])
            self.assertEqual([w['alone']['first_hz'] for w in windows], [metrics['peak']] * 4)
            bands = detailed.pop('mean_square_by_second')
            self.assertEqual(metrics, detailed)
            self.assertAlmostEqual(10 * numpy.log10(sum(map(sum, bands.values())) / 8), metrics['rms'])
            self.assertEqual(metrics['silent_frames'], 96000)
            self.assertEqual(pair['silence_ratio'](metrics), 0.25)

    def test_quiet_frame_and_peak_rounding_matches_exporter(self):
        check = pair['near_silent']
        self.assertFalse(check(dict(silent_frames=376127, peak_dbfs=-59.9994)))
        self.assertTrue(check(dict(silent_frames=376128, peak_dbfs=-54)))
        self.assertTrue(check(dict(silent_frames=0, peak_dbfs=-59.9995)))
        for frames in (-1, 384001, True, 123.0):
            with self.subTest(frames=frames), self.assertRaises(ValueError):
                check(dict(silent_frames=frames, peak_dbfs=-67))

    def test_pcm24_asymmetric_rails(self):
        check = pair['check_pcm24_limits']
        check(-8388607, 8388606)
        for low, high in [(-8388608, 10), (-10, 8388607), (-8388608, 8388607)]:
            with self.subTest(low=low, high=high), self.assertRaises(ValueError):
                check(low, high)

    def test_blocked_controls_require_a_measured_failure_even_with_repeats(self):
        metrics = dict(rms=-40, peak=130, centroid=800)
        check = pair['audio_failures']
        repeats = dict(including_anchors=dict(before=[dict(checks=[])], after=[], across=[]))
        with self.assertRaisesRegex(ValueError, 'Blocked Controls'):
            check(metrics, metrics, near_silent=False, blocked=True, repeats=repeats)
        for group in ('before', 'after', 'across'):
            with self.subTest(group=group):
                rows = repeats['including_anchors'][group]
                rows.append(dict(checks=['rms']))
                self.assertEqual(check(metrics, metrics, near_silent=False, blocked=True, repeats=repeats), [])
                rows.pop()

    def test_identical_near_silent_controls_renders_remain_a_failure(self):
        metrics = dict(rms=-74, peak=1310, centroid=2800)
        check = pair['audio_failures']
        self.assertEqual(check(metrics, metrics, near_silent=True, blocked=True), ['near_silent_output'])
        with self.assertRaisesRegex(ValueError, 'Blocked Controls'):
            check(metrics, metrics, near_silent=False, blocked=True)
        self.assertEqual(check(metrics, dict(metrics, rms=-72), near_silent=True, blocked=True),
                         ['rms', 'near_silent_output'])

    def test_sustained_diagnostic_is_bound_to_a_measured_quiet_pair(self):
        check = pair['check_sustained_source']
        for view in ('controls', 'editor'):
            flags = ['--controls-recall', '--controls-exports'] if view == 'controls' else ['--native-exports']
            args = pair['parse_args'](['a']*6 + ['--sustained-diagnostic', *flags, 'x', 'y',
                                               '--session-logs'] + ['log']*6)
            record = dict(revision='r', sound='s', native_match=True, session_logs_checked=True,
                          failed_audio_checks=['near_silent_output'])
            state = dict(preset='test', loaded_preset=dict(sha256='r'), sound_fingerprint='s',
                         editor_layout=dict(view=view))
            records = {'test': record}
            check(args, [state, state], records)
            for change in [dict(sound='other'), dict(revision='old'), dict(native_match=False),
                           dict(session_logs_checked=False), dict(failed_audio_checks=['peak'])]:
                with self.assertRaises(ValueError):
                    check(args, [state, state], {'test': dict(record, **change)})
            for change in [dict(editor_layout={}), dict(sound_fingerprint='other')]:
                with self.assertRaises(ValueError):
                    check(args, [state, dict(state, **change)], records)
            for change in [dict(session_logs=None), dict(native_exports=None, controls_exports=None),
                           dict(crossfade_loss=True)]:
                bad = deepcopy(args)
                vars(bad).update(change)
                with self.assertRaises(ValueError):
                    check(bad, [state, state], records)

    def test_sustained_diagnostic_cannot_substitute_for_factory_phrase(self):
        check = pair['check_phrase']
        midi = dict(verified=True, state='A', success=True, provider='native_whole_project_smf_export',
                    ppq=480, tempo_changes=[dict(microseconds_per_quarter=500000, tick=0)])
        short = [dict(channel=1, pitch=48, velocity=80, start_tick=t, end_tick=t+480, duration_ticks=480)
                 for t in range(0, 7680, 960)]
        held = dict(channel=1, pitch=48, velocity=80, start_tick=0, end_tick=6720, duration_ticks=6720)
        check(dict(midi, notes=short))
        check(dict(midi, notes=[held]), sustained=True)
        with self.assertRaises(ValueError):
            check(dict(midi, notes=[held]))
        for notes in [short, [held, held]] + [[dict(held, **{k: v+1})] for k, v in held.items()]:
            with self.assertRaises(ValueError):
                check(dict(midi, notes=notes), sustained=True)

    def test_near_silent_flags_select_exact_render_sides(self):
        for flags, expected in [([], (False, False)), (['--near-silent'], (True, True)),
                                (['--near-silent-first'], (True, False)),
                                (['--near-silent-reopened'], (False, True))]:
            with self.subTest(flags=flags):
                sides = pair['parse_args'](['file'] * 6 + flags).near_silent
                self.assertEqual(sides, expected)
                self.assertEqual(any(sides), bool(flags))

    def test_near_silent_is_a_separate_failure(self):
        check = pair['check_render_status']
        run = dict(status='uncertain', success=False, safe_to_retry=False, terminal=True,
                   artifacts_total=1, artifacts_uncertain=1, artifacts_failed=0, artifacts_verified=0)
        evidence = dict(verification_status='fail', verification_reasons=['near_silent_output'])
        artifact = dict(state='B', verified=False, bounce_fired=True, write_attempted=True,
                        reason='artifact_unverified: near_silent_output', evidence=evidence)
        check(run, artifact, True)
        with self.assertRaises(ValueError):
            check(run, artifact, False)
        for edit in [dict(safe_to_retry=True), dict(terminal=False), dict(artifacts_verified=1)]:
            with self.assertRaises(ValueError):
                check(dict(run, **edit), artifact, True)
        for edit in [dict(verified=True), dict(reason='other'), dict(bounce_fired=False),
                     dict(evidence=dict(evidence, verification_reasons=['near_silent_output', 'other']))]:
            with self.assertRaises(ValueError):
                check(run, dict(artifact, **edit), True)

    def test_bounce_receipt_is_tied_to_the_requested_project_settings_and_result(self):
        check = pair['check_bounce_receipt']
        project = '/QA/Conductor Echo.logicx'
        settings = dict(format='wav', sample_rate=48000, bit_depth=24, include_audio_tail=False,
                        range=dict(start='1.1.1.1', end='5.1.1.1'))
        request = dict(confirmed=True, projects=[project], output_root='/QA/session', artifacts=['bounce'],
                       collision_policy='fail_if_exists', bounce_settings=settings)
        run = dict(output_root='/QA/session', confirmed=True, mode='run', collision_policy='fail_if_exists',
                   project_count=1, artifacts_total=1, artifacts_skipped=0, artifacts_verified=1,
                   artifacts_uncertain=0, artifacts_failed=0)
        evidence = dict(exists=True, source='audio_analyzer', sample_rate=48000, channel_count=2,
                        frame_count=384000, duration_seconds=8, verification_status='pass', verification_reasons=[])
        artifact = dict(path='/QA/session/file.wav', write_attempted=True, bounce_fired=True, evidence=evidence)
        check(request, project, run, artifact, False)
        for target, changes in [
            (request, dict(confirmed=1, projects=['/other'], output_root='/moved', artifacts=['stem'],
                           collision_policy='skip')),
            (settings, dict(include_audio_tail=0, format='aiff', sample_rate=44100, bit_depth=16,
                            range=dict(start='2.1.1.1', end='6.1.1.1'))),
            (run, dict(confirmed=False, output_root='/moved', mode='resume', artifacts_verified=0,
                       artifacts_total=True, artifacts_failed=1, artifacts_skipped=1, artifacts_uncertain=1)),
            (artifact, dict(path='/other/session/file.wav', write_attempted=False, bounce_fired=False)),
            (evidence, dict(exists=False, source='metadata', frame_count=1, sample_rate=44100,
                            channel_count=1, duration_seconds=7, verification_status='fail',
                            verification_reasons=['near_silent_output']))
        ]:
            for key, value in changes.items():
                original = target[key]
                target[key] = value
                with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                    check(request, project, run, artifact, False)
                target[key] = original

    def test_audio_limits(self):
        compare = pair['differences']
        base = dict(rms=-35, peak=130, centroid=500)
        self.assertEqual(compare(dict(base, peak=140, rms=-34.001, centroid=574), base), [])
        self.assertEqual(compare(dict(base, peak=150, rms=-34, centroid=576), base),
                         ['rms', 'peak', 'centroid'])
        self.assertEqual(compare(dict(base, peak=2680), dict(base, peak=2760)), ['peak'])


class FactorySessions(unittest.TestCase):
    def setUp(self):
        self.project = '/QA/Conductor Echo.logicx'
        self.logs = []
        self.states = []

        def exchange(command, value, **params):
            return dict(request=dict(method='tools/call', params=dict(arguments=dict(command=command, params=params))),
                        response=dict(result=dict(structuredContent=value)))

        for i in range(8):
            ref, track = f'p{i}', f't{i}'
            timestamp = f'2026-12-21T20:00:0{i}Z'
            session = dict(project=dict(status='issued', project_ref=ref, project_epoch=i, file_path=self.project),
                           tracks=dict(coverage='complete', rows=[
                               dict(track_index=0, name='Conductor Control', track_ref=f'c{i}'),
                               dict(track_index=1, name='Conductor Lead', track_ref=track)]),
                           capture=dict(began_at=timestamp, ended_at=timestamp),
                           host_observation=dict(logic_build='7801'))
            rows = [dict(request=dict(method='initialize')), exchange('inspect_session', session)]
            self.logs.append(rows)
            save = exchange('save', dict(state='A', verified=True, success=True, document_path=self.project))
            if i in (0, 7):
                enabled = i == 0
                value = dict(requested=enabled, observed=enabled, observed_before=not enabled, target_ref=track,
                             track=1, state='A', verified=True, success=True, verification_source='ax_value')
                rows.extend([exchange('solo', value, project_ref=ref, target_ref=track, enabled=enabled), save])
            if i in (1, 5):
                def verified(command):
                    return dict(operation='plugin.' + command, state='A', success=True, verified=True)
                state = dict(verified('load_alchemy_preset' if i == 1 else 'get_alchemy_state'),
                             project_ref=ref, target_ref=track, snapshot_hash='a', sound_fingerprint='b')
                if i == 1:
                    target = dict(project_ref=ref, target_ref=track)
                    preset = dict(origin='factory', category='Pad', name='Example', preset_id='factory-id')
                    state.update(preset='Example', loaded_preset=dict(preset))
                    initial = dict(verified('get_alchemy_state'), **target, snapshot_hash='old', instrument_ref='a')
                    manual = dict(verified('initialize_alchemy'), **target, snapshot_hash='new', instrument_ref='b',
                                  initialized=True, preset='Manual')
                    rows.extend([
                        exchange('get_alchemy_state', initial, **target, open_editor=True),
                        exchange('list_alchemy_presets', dict(verified('list_alchemy_presets'), presets=[preset])),
                        exchange('initialize_alchemy', manual, **target, instrument_ref='a', expected_snapshot='old',
                                 confirmed=True),
                        exchange('load_alchemy_preset', state, **target, instrument_ref='b', expected_snapshot='new',
                                 preset_id='factory-id')])
                else:
                    rows.append(exchange('get_alchemy_state', state, project_ref=ref, target_ref=track, open_editor=True))
                self.states.append(deepcopy(state))
                rows.append(exchange('get_alchemy_state', dict(state, operation='plugin.get_alchemy_state', editor_closed=True,
                                     write_attempted=False, verify_source='native_alchemy_save_copy'),
                                     project_ref=ref, target_ref=track, close_editor=True))
                rows.append(save)
            if i in (2, 6):
                rows.extend([exchange('read_track_notes', {}), exchange('export_run', {})])
            if i == 3:
                rows.extend([save, exchange('close', dict(operation='project.close', success=True),
                                            confirmed=True, saving='no'),
                             exchange('open', dict(operation='project.open', success=True, path=self.project),
                                      confirmed=True, path=self.project)])

    def test_disconnect_after_verified_solo_release_needs_fresh_verified_save(self):
        from copy import deepcopy
        check = pair['check_session_logs']
        off = self.logs[-1]
        old = off[1]['response']['result']['structuredContent']
        old['tracks']['rows'][1]['is_selected'] = True
        cleanup = [*deepcopy(off[:2]), off.pop()]
        session = cleanup[1]['response']['result']['structuredContent']
        session['capture'] = dict.fromkeys(('began_at', 'ended_at'), '2026-12-21T20:00:08Z')
        session['project']['project_ref'] = 'fresh'
        lead = session['tracks']['rows'][1]
        lead['track_ref'] = 'fresh-track'
        with self.assertRaises(ValueError):
            check(self.logs, self.states, self.project)
        check(self.logs, self.states, self.project, cleanup_save=cleanup)
        for obj, key, value in [(lead, 'is_selected', False), (lead, 'track_ref', 't7'),
                                (session['project'], 'project_ref', 'p7'),
                                (cleanup[2]['response']['result']['structuredContent'], 'verified', False),
                                (off[2]['response']['result']['structuredContent'], 'observed', True)]:
            prior = obj[key]
            obj[key] = value
            with self.subTest(key=key), self.assertRaises(ValueError):
                check(self.logs, self.states, self.project, cleanup_save=cleanup)
            obj[key] = prior

    def test_bundled_session_requires_manual_and_requested_id(self):
        def response(row):
            return row['response']['result']['structuredContent']

        check = pair['check_session_logs']
        load = self.logs[1]
        response(load[4]).update(preset='Manual', initialized=True)
        args = load[5]['request']['params']['arguments']['params']
        args['preset_id'] = 'bundled-id'
        response(load[5]).update(preset='User Initialize', loaded_preset=dict(
            origin='bundled', name='#init', category='', preset_id='bundled-id'))
        response(load[3])['presets'] = [dict(response(load[5])['loaded_preset'])]
        response(load[6])['preset'] = 'User Initialize'
        self.states[0] = deepcopy(response(load[5]))
        check(self.logs, self.states, self.project)
        for entry, key, value in [(args, 'preset_id', 'other'), (response(load[4]), 'preset', 'User Initialize'),
                                  (response(load[4]), 'initialized', 1), (response(load[6]), 'preset', 'Manual')]:
            old = entry[key]
            entry[key] = value
            with self.assertRaises(ValueError):
                check(self.logs, self.states, self.project)
            entry[key] = old

    def test_factory_load_requires_listed_identity_and_fresh_authority(self):
        check = pair['check_session_logs']
        for row, key, value in [(4, 'confirmed', 1), (4, 'target_ref', 'control'), (4, 'expected_snapshot', 'new'),
                                (5, 'project_ref', 'old'), (5, 'instrument_ref', 'a'), (5, 'expected_snapshot', 'old'),
                                (5, 'preset_id', 'unlisted')]:
            logs = deepcopy(self.logs)
            logs[1][row]['request']['params']['arguments']['params'][key] = value
            with self.subTest(row=row, key=key), self.assertRaises(ValueError):
                check(logs, self.states, self.project)
        listing = self.logs[1][3]['response']['result']['structuredContent']
        item, = listing['presets']
        for items in [[], [item, item], [dict(item, category='Other')], [item, dict(item, name='Alias')]]:
            listing['presets'] = items
            with self.subTest(items=items), self.assertRaises(ValueError):
                check(self.logs, self.states, self.project)

    def test_both_reads_must_target_the_inspected_lead(self):
        for index in (1, 5):
            for row, flag in [(2, 'open_editor'), (-2, 'close_editor')]:
                for key, value in [('project_ref', 'other'), ('target_ref', 'control'), (flag, 1)]:
                    logs = deepcopy(self.logs)
                    logs[index][row]['request']['params']['arguments']['params'][key] = value
                    with self.subTest(session=index, row=row, key=key), self.assertRaises(ValueError):
                        pair['check_session_logs'](logs, self.states, self.project)

    def test_session_types(self):
        for session, row in [(3, 3), (3, 4)]:
            logs = deepcopy(self.logs)
            logs[session][row]['request']['params']['arguments']['params']['confirmed'] = 1
            with self.assertRaises(ValueError):
                pair['check_session_logs'](logs, self.states, self.project)
        states = deepcopy(self.states)
        states[0]['verified'] = 1
        with self.assertRaises(ValueError):
            pair['check_session_logs'](self.logs, states, self.project)

    def test_initial_view_requires_load_authority_solo_and_matching_view(self):
        check = pair['check_initial_load']
        logs = self.logs[:3]
        state = logs[1][5]['response']['result']['structuredContent']
        state.update(editor_layout={'view': 'editor'}, write_attempted=True,
                     verify_source='native_alchemy_save_copy')
        check(logs, state, self.project, 'editor')
        with self.assertRaises(ValueError):
            check(logs, state, self.project, 'controls')
        state.update(editor_layout={'view': 'controls'}, recall_method='factory_controls_view')
        with self.assertRaises(ValueError):
            check(logs, state, self.project, 'controls')
        logs[1][5]['request']['params']['arguments']['params']['keep_controls_view'] = True
        check(logs, state, self.project, 'controls')
        for index, row, changes in [(0, 2, dict(observed=False)), (1, 5, dict(write_attempted=False)),
                                    (1, 5, dict(verify_source='cached')), (1, 6, dict(editor_closed=False))]:
            bad = deepcopy(logs)
            bad[index][row]['response']['result']['structuredContent'].update(changes)
            with self.assertRaises(ValueError):
                check(bad, bad[1][5]['response']['result']['structuredContent'], self.project, 'controls')
        with self.assertRaises(ValueError):
            pair['check_session_logs'](logs, self.states, self.project)

    def test_initial_view_inputs_allow_added_fields_only(self):
        check = runpy.run_path(str(Path(__file__).with_name('check-alchemy-initial-views.py')))['check_matching_inputs']
        a = dict(parameters={'pan': 1}, routes=[], samples={'a': ['x']}, source_digests={'a': 'c'*64},
                 sample_digest=hashlib.sha256(b'a=' + b'c'*64).hexdigest())
        check(a, dict(a, parameters={'pan': 1, 'gain': 2}))
        for change in [dict(parameters={'pan': True}), dict(parameters={'gain': 1}), dict(samples={}),
                       dict(routes=[{}]), dict(source_digests={}), dict(sample_digest='z')]:
            with self.assertRaises(ValueError):
                check(a, dict(a, **change))

    def test_session_chain(self):
        check = pair['check_session_logs']
        check(self.logs, self.states, self.project)
        for index, row, changes in [
                (0, 2, dict(track=True)), (0, 2, dict(observed_before=True)), (7, 2, dict(observed=True)), (7, 2, dict(target_ref='t0')),
                (1, -4, dict(state='B')), (1, -3, dict(snapshot_hash='other')), (5, -2, dict(verified=False)),
                (3, 2, dict(document_path='other')), (3, 3, dict(success=False)), (3, 4, dict(path='other')),
                (4, 1, dict(project=dict(status='issued', file_path=self.project, project_ref='new', project_epoch=3))),
                (6, 1, dict(host_observation=dict(logic_build='other')))]:
            with self.subTest(index=index, row=row, changes=changes), self.assertRaises(ValueError):
                logs = deepcopy(self.logs)
                logs[index][row]['response']['result']['structuredContent'].update(changes)
                check(logs, self.states, self.project)
        with self.assertRaises(ValueError):
            check(self.logs[:-1], self.states, self.project)
        with self.assertRaises(ValueError):
            check(self.logs[::-1], self.states, self.project)


class PerformanceBankChecks(unittest.TestCase):
    def test_snapshot_and_live_banks_cannot_shift_together(self):
        rows = ['<perform>'] + ['Header = 0'] * 16
        axes = ['_XyPad1x', '_XyPad1y', '_XyPad2x', '_XyPad2y']
        rows.extend(k + ' = 0.123' for k in axes)
        names = [f'_Contrl{i}' for i in range(1, 9)] + axes + [
            '_EnvAtt', '_EnvDec', '_EnvSust', '_EnvRel', 'PerVol']
        fields = [f'macro.{i}' for i in range(1, 9)] + [
            'pad.1.x', 'pad.1.y', 'pad.2.x', 'pad.2.y', 'attack', 'decay', 'sustain', 'release', 'volume']
        params = {}
        for bank in range(1, 10):
            prefix = 'performance.' + (f'snapshot.{bank}.' if bank < 9 else '')
            for name, field in zip(names, fields):
                value = len(params) / 1000
                params[prefix + field] = value
                rows.append(f'{name} = {value:.3f}')
        rows.extend(['Footer = 0'] * 41 + ['<filters>'])
        raw = '\r\n'.join(rows).encode()
        state = dict(parameters=params, units=dict.fromkeys(params, 'normalized'))
        check = pair['check_performance_banks']
        check(raw, state)
        for key, value in params.items():
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, 'bank mismatch'):
                check(raw, {**state, 'parameters': {**params, key: value + 0.001}})
        for old, new in [(b'_XyPad1x', b'_XyPad1y'), (b'PerVol', b'_EnvRel'),
                         (b'0.000', b'0.0000'), (b'<perform>', b'<perform>\n<perform>')]:
            with self.assertRaises(ValueError):
                check(raw.replace(old, new, 1), state)
        for change in [dict(parameters={**params, 'performance.snapshot.1.macro.1': False}),
                       dict(units={**state['units'], 'performance.volume': 'bool'})]:
            with self.assertRaises(ValueError):
                check(raw, {**state, **change})
