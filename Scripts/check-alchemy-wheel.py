"""Verify paired Wheel Probe runs from the Mac mini, without publishing the recordings."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
require = pair['require']
same = pair['same_json']
TARGET = 'performance.mod_wheel_target'
# Logic's exact type-1 export. Channel 1, note 60, velocity 81, 480 PPQ.
# CC1 at 48/960/1920/2880/3840/4800/5760, CC11 at 6144/6720.
MIDI = '38e6363c951517f086e40a1e75623fe41dc609c8c73b2310dfe61962d8ee4dd7'
PAN = '1613a16d3f89f8709b20c10d83a0d7af4e0cbc0177f8ab94a2a356931c624abf'
CENTER = 'd3bf19e7967600fc1c3c69e326c52eb42250049066fca6682fd5b45220518500'


def target(state, index, size=8):
    params = state['parameters']
    allowed = list(range(16)) + [17] if size == 17 else list(range(size))
    require(size in (8, 16, 17) and type(index) is int and index in allowed
            and type(params.get(TARGET)) is int and params[TARGET] == index
            and state['read_only_performance']['PerModWl'] == str(index)
            and same(state['choices'][TARGET], allowed) and state['units'][TARGET] == 'native_index',
            'Wrong wheel assignment or menu')
    require(all(params['performance.macro.' + str(i)] == 0 for i in range(1, 9)),
            'A macro was already raised')


def session(root, stem, commands):
    path, = root.glob(stem + '-[0-9]*.jsonl')
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    require(rows[0]['request']['method'] == 'initialize'
            and all(row['request']['method'] == 'tools/call' for row in rows[1:])
            and [row['request']['params']['arguments']['command'] for row in rows[1:]]
            == ['inspect_session', *commands], 'Unexpected session sequence')
    values = [row['response']['result']['structuredContent'] for row in rows[1:]]
    for command, value in zip(['inspect_session', *commands], values):
        if command != 'inspect_session':
            continue
        tracks = value['tracks']
        require(value['project']['status'] == 'issued'
                and Path(value['project']['file_path']).name == 'Conductor Wheel.logicx'
                and tracks['coverage'] == 'complete'
                and [r['name'] for r in tracks['rows']] == ['Conductor Control', 'Conductor Lead', 'Wheel Probe']
                and tracks['rows'][2]['is_selected'] is True, 'Wrong fixture or target')
    return values


def render(root, stem, patch, expected):
    session_info, midi, renewed, run = session(root, stem + 'audio', ['export_track_midi', 'inspect_session', 'export_run'])
    require(midi['success'] is True and midi['verified'] is True and midi['state'] == 'A'
            and midi['provider'] == 'native_whole_project_smf_export'
            and midi['project_ref'] == patch['project_ref'] == session_info['project']['project_ref']
            and midi['target_ref'] == patch['target_ref'] == session_info['tracks']['rows'][2]['track_ref']
            and midi['ppq'] == 480 and midi['tempo_changes'] == [dict(tick=0, microseconds_per_quarter=500000)]
            and same(midi['notes'], [dict(channel=1, pitch=60, velocity=81, start_tick=0, end_tick=7488, duration_ticks=7488)])
            and Path(midi['path']).name == 'cc134' + stem + '.mid'
            and hashlib.sha256((root / (stem + '.mid')).read_bytes()).hexdigest() == MIDI,
            'Wrong MIDI target, note or controller sequence')
    job, = run['projects']
    artifact, = job['artifacts']
    pair['check_render_status'](run, artifact, False)
    wav, = root.glob(stem + '-[0-9]*.wav')
    require(job['identity_verified'] is True and job['observed_project_path'] == job['project_path']
            == session_info['project']['file_path'] == renewed['project']['file_path']
            and artifact['kind'] == 'bounce' and Path(artifact['path']).parent.name + '.wav' == wav.name
            and artifact['evidence']['file_size_bytes'] == wav.stat().st_size
            and artifact['observed_bounce_range'] == dict(start='1.1.1.1', end='5.1.1.1'),
            'Wrong bounce or range')
    audio = pair['audio'](wav)
    require(audio['pcm'] == expected and abs(audio['peak_dbfs'] - artifact['evidence']['peak_dbfs']) < .001,
            'Unexpected stereo PCM or peak')
    return run['run_id']


# Private probe labels identify historical logs only. They do not establish
# which visible panel widget controls the native modulation source.
PROBE_LABELS = ('pad.1.x', 'pad.1.y', 'pad.2.x', 'pad.2.y', 'attack', 'decay', 'sustain', 'release')


def verify(root, index, *, raw=False):
    require(type(index) is int and 0 <= index < 16 and (not raw or index >= 8), 'Unverified wheel index')
    if index < 8:
        stem, source, size = f'macro{index + 1}x135', f'macro.{index + 1}', 8
    elif raw:
        stem, source, size = f'raw{index}x137', f'native.6.{index}', 16
    else:
        stem, source, size = f'cc{index}x137', 'performance.' + PROBE_LABELS[index - 8], 16
    states, runs = [], []
    for suffix in ['', 'back']:
        label = stem + suffix
        commands = ['get_alchemy_state'] + ([] if suffix else ['edit_alchemy_patch']) + ['get_alchemy_state', 'save']
        info, *_, patch, closed, saved = session(root, label, commands)
        require(patch['operation'] == 'plugin.' + commands[-3] and patch['verified'] is True
                and patch['success'] is True and patch['state'] == 'A' and patch['write_attempted'] is (not suffix)
                and patch['verify_source'] == 'native_alchemy_save_copy'
                and patch['project_ref'] == info['project']['project_ref']
                and patch['target_ref'] == info['tracks']['rows'][2]['track_ref']
                and closed['verified'] is True and closed['editor_closed'] is True
                and closed['snapshot_hash'] == patch['snapshot_hash'] and saved['success'] is True,
                'Unverified native read, close or save')
        target(patch, index, size)
        require(source in patch['route_sources'], 'Unlisted wheel source')
        if raw:
            require(all(f'native.6.{i}' in patch['route_sources'] for i in range(8, 16))
                    and all('performance.' + key not in patch['route_sources'] for key in PROBE_LABELS),
                    'Missing native source or unproved panel mapping')
            probe = session(root, f'cc{index}x137{suffix}', commands)[-3]
            require(probe['sound_fingerprint'] == patch['sound_fingerprint']
                    and same(probe['parameters'], patch['parameters']), 'Native route changed the sound')
        routes = [v for v in patch['routes'] if v['destination'] == 'source.a.pan']
        require(routes == [dict(source=source, destination='source.a.pan',
                                depth=1, depth_unit='normalized', mod_map=0)], 'Unexpected pan routing')
        states.append(patch)
        runs.append(render(root, label, patch, PAN))
    initial, restored = states
    for key in ['instrument_ref', 'project_ref', 'target_ref']:
        require(initial[key] and restored[key] and initial[key] != restored[key], 'Stale reference')
    for key in ['sound_fingerprint', 'parameters', 'routes', 'samples', 'source_digests',
                'read_only_performance', 'read_only_spectral_noise_gain']:
        require(same(initial[key], restored[key]), 'Changed ' + key)
    before, saved, closed, opened = session(root, stem + '-save', ['save', 'close', 'open'])
    after, = session(root, stem + '-ready', [])
    require(all(x['success'] is True for x in [saved, closed, opened])
            and opened['path'] == before['project']['file_path'] == after['project']['file_path']
            and after['project']['project_epoch'] > before['project']['project_epoch'], 'Missing project cycle')
    return runs


def controls(root):
    ids = []
    for stem, index, expected in [('off135', 1, CENTER), ('on135', 0, PAN)]:
        _, prior, patch, closed, saved = session(root, stem, ['get_alchemy_state', 'edit_alchemy_patch',
                                                             'get_alchemy_state', 'save'])
        target(prior, 1 - index)
        target(patch, index)
        require(all(x['verified'] is True and x['state'] == 'A' for x in (prior, patch, closed))
                and patch['write_attempted'] is True and patch['operation'] == 'plugin.edit_alchemy_patch'
                and closed['editor_closed'] is True and closed['snapshot_hash'] == patch['snapshot_hash']
                and saved['success'] is True, 'Unverified control edit')
        require(same(patch['parameters'], {**prior['parameters'], TARGET: index})
                and same(patch['routes'], prior['routes'])
                and same(patch['read_only_performance'], {**prior['read_only_performance'], 'PerModWl': str(index)})
                and [r['source'] for r in patch['routes'] if r['destination'] == 'source.a.pan'] == ['macro.1'],
                'Unexpected control edit')
        ids.append(render(root, stem, patch, expected))
    return ids


def panel_controls(root):
    # Keep the failed static interpretation reproducible. The provisional
    # label in these old logs is deliberately absent from the public API.
    ids = []
    for stem, snapshot in [('fixed8x137', 0), ('snap8x137', 1)]:
        info, _, patch, closed, saved = session(root, stem, ['get_alchemy_state', 'edit_alchemy_patch',
                                                            'get_alchemy_state', 'save'])
        target(patch, 0, 16)
        params = patch['parameters']
        require(patch['verified'] is True and patch['state'] == 'A' and patch['success'] is True
                and patch['operation'] == 'plugin.edit_alchemy_patch' and patch['write_attempted'] is True
                and patch['verify_source'] == 'native_alchemy_save_copy'
                and patch['target_ref'] == info['tracks']['rows'][2]['track_ref']
                and closed['editor_closed'] is True and closed['verified'] is True
                and closed['snapshot_hash'] == patch['snapshot_hash'] and saved['success'] is True,
                'Unverified static control')
        pan = [r for r in patch['routes'] if r['destination'] == 'source.a.pan']
        require(same(params['performance.pad.1.x'], 1)
                and same(params['performance.snapshot.1.pad.1.x'], snapshot)
                and same(pan, [dict(source='performance.pad.1.x', destination='source.a.pan',
                                    depth=1, depth_unit='normalized', mod_map=0)]), 'Wrong static setup')
        ids.append(render(root, stem, patch, CENTER))
    return ids


def verify_refusals(root, reference):
    read, edit = 'get_alchemy_state', 'edit_alchemy_patch'
    info, initial, first, middle, second, final, closed, saved = session(
        root, 'refuse290', [read, edit, read, edit, read, read, 'save'])
    path, = root.glob('refuse290-[0-9]*.jsonl')
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    for patch in (initial, middle, final, closed):
        target(patch, 17, 17)
        require(patch['verified'] is True and patch['write_attempted'] is False
                and patch['verify_source'] == 'native_alchemy_save_copy'
                and patch['snapshot_hash'] == initial['snapshot_hash']
                and patch['sound_fingerprint'] == reference['sound_fingerprint']
                and patch['project_ref'] == info['project']['project_ref']
                and patch['target_ref'] == info['tracks']['rows'][2]['track_ref'], 'Changed refusal control')
    for index, row, result, prior in [(16, rows[3], first, initial), (18, rows[5], second, middle)]:
        params = row['request']['params']['arguments']['params']
        require(same(params['changes'], {TARGET: index}) and params['expected_snapshot'] == prior['snapshot_hash']
                and all(params[k] == prior[k] for k in ('instrument_ref', 'project_ref', 'target_ref'))
                and result['state'] == 'C' and result['write_attempted'] is False and result['verified'] is False
                and result['reason'] == f'invalidValue("{TARGET}")', 'Wrong wheel refusal')
    require(closed['editor_closed'] is True and saved['verified'] is True, 'Missing refusal cleanup')


POLARITY = 'midi.controller_bipolar'


def check_polarity(state, enabled):
    target(state, 0, 17)
    require(state['parameters'].get(POLARITY) is enabled
            and state['units'].get(POLARITY) == 'bool'
            and POLARITY not in state['choices'] and POLARITY not in state['route_destinations']
            and state['read_only_midi_extensions']['MIDICtrlBipolar'] == str(int(enabled)),
            'Wrong controller polarity')


def polarity_copy(path, patch, enabled):
    """Normalize only the expected bipolar row before comparing saved sound data."""
    rows, markers, sound, name = pair['native_copy'](path, allow_empty_tags=True)
    require(name == path.stem and sound == patch['sound_fingerprint'], 'Unexpected polarity copy')
    body = rows[markers[1]:]
    indices = [i for i, row in enumerate(body) if row.startswith('MIDICtrlBipolar = ')]
    require(len(indices) == 1 and body[indices[0]] == 'MIDICtrlBipolar = ' + str(int(enabled))
            and next(r for r in reversed(body[:indices[0]]) if r.startswith('<')) == '<extensions>',
            'Wrong native bipolar row')
    body[indices[0]] = 'MIDICtrlBipolar = 1'
    return '\n'.join(body).rstrip()


def verify_assignment_changes(root, *, polarity=False):
    """Change one setting on a fixed macro-1 route, then restore it."""
    runs = []
    baseline = None
    previous = None
    copies = []
    cases = [('low299', 0, PAN), ('high299', 0, PAN)] if polarity else [('neutral290', 17, CENTER), ('normal290', 0, PAN)]
    for stage, (stem, index, expected) in enumerate(cases):
        enabled = bool(stage)
        for suffix in ('', 'back'):
            label = stem + suffix
            commands = ['get_alchemy_state'] + ([] if suffix else ['edit_alchemy_patch']) + ['get_alchemy_state', 'save']
            info, *actions, patch, closed, saved = session(root, label, commands)
            if polarity:
                check_polarity(patch, enabled)
                copies.append(polarity_copy(root.parent / (label + '118.acp'), patch, enabled))
                require(patch['read_only_midi_extensions']['MIDICtrlA'] == '1', 'Wrong CC assignment')
                if suffix:
                    require(same(previous['read_only_midi_extensions'], patch['read_only_midi_extensions']),
                            'MIDI assignments changed after reopening')
            else:
                target(patch, index, 17)
            if not suffix:
                prior, = actions
                if polarity:
                    check_polarity(prior, not enabled)
                    log, = root.glob(label + '-[0-9]*.jsonl')
                    request = json.loads(log.read_text().splitlines()[3])['request']['params']['arguments']['params']
                    require(same(request['changes'], {POLARITY: enabled})
                            and request['expected_snapshot'] == prior['snapshot_hash']
                            and all(request[k] == prior[k] for k in ('target_ref', 'instrument_ref', 'project_ref')),
                            'Unexpected polarity request or stale authority')
                    require(same(patch['parameters'], {**prior['parameters'], POLARITY: enabled})
                            and same(patch['read_only_midi_extensions'],
                                     {**prior['read_only_midi_extensions'], 'MIDICtrlBipolar': str(int(enabled))})
                            and same(patch['read_only_performance'], prior['read_only_performance'])
                            and prior['sound_fingerprint'] != patch['sound_fingerprint'], 'Unexpected polarity edit')
                else:
                    target(prior, 17 - index, 17)
                    require(same(patch['parameters'], {**prior['parameters'], TARGET: index})
                            and same(patch['read_only_performance'], {**prior['read_only_performance'], 'PerModWl': str(index)}),
                            'Unexpected change beyond wheel assignment')
                require(prior['verified'] is True and prior['write_attempted'] is False
                        and same(prior['routes'], patch['routes']), 'Unverified prior or changed routes')
                if baseline is None:
                    baseline = prior
                else:
                    require(prior['sound_fingerprint'] == previous['sound_fingerprint']
                            and patch['sound_fingerprint'] == baseline['sound_fingerprint'], 'Failed reset')
            else:
                for key in ['project_ref', 'target_ref', 'instrument_ref']:
                    require(previous[key] and patch[key] and previous[key] != patch[key], 'Stale wheel reference')
                for key in ['sound_fingerprint', 'parameters', 'routes', 'read_only_performance', 'source_digests']:
                    require(same(previous[key], patch[key]), 'Changed wheel ' + key)
            require(patch['operation'] == 'plugin.' + commands[-3] and patch['verified'] is True
                    and patch['state'] == 'A' and patch['success'] is True and patch['write_attempted'] is (not suffix)
                    and patch['verify_source'] == 'native_alchemy_save_copy'
                    and patch['project_ref'] == info['project']['project_ref']
                    and patch['target_ref'] == info['tracks']['rows'][2]['track_ref']
                    and closed['verified'] is True and closed['editor_closed'] is True
                    and closed['snapshot_hash'] == patch['snapshot_hash'] and saved['success'] is True,
                    'Unverified assignment, close or save')
            routes = [r for r in patch['routes'] if r['destination'] == 'source.a.pan']
            require(same(routes, [dict(source='macro.1', destination='source.a.pan', depth=1,
                                       depth_unit='normalized', mod_map=0)]), 'Wrong assignment control route')
            runs.append(render(root, label, patch, expected))
            previous = patch
        if index == 17:
            verify_refusals(root, previous)
        before, saved, closed, opened = session(root, stem + '-save', ['save', 'close', 'open'])
        after, = session(root, stem + '-ready', [])
        require(all(x['success'] is True for x in (saved, closed, opened))
                and opened['path'] == before['project']['file_path'] == after['project']['file_path']
                and after['project']['project_epoch'] > before['project']['project_epoch'], 'Missing project cycle')
    require(len(set(runs)) == 4, 'Reused wheel bounce')
    if polarity:
        require(len(set(copies)) == 1, 'Other native settings changed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--controller-polarity', action='store_true', help='Check both polarity settings on macro 1')
    mode.add_argument('--assignment-17', action='store_true', help='Check the native 17 and reset pairs')
    args = parser.parse_args()
    directory = args.directory
    if args.controller_polarity:
        verify_assignment_changes(directory, polarity=True)
        print('Both polarity settings retained the CC1 pan response across four bounces.')
        raise SystemExit(0)
    if args.assignment_17:
        verify_assignment_changes(directory)
        print('Verified native 17 and reset to 0 across four bounces.')
        raise SystemExit(0)
    ids = [run for i in range(16) for run in verify(directory, i)]
    ids.extend(controls(directory))
    ids.extend(panel_controls(directory))
    ids.extend(run for i in (8, 15) for run in verify(directory, i, raw=True))
    require(len(set(ids)) == 40, 'Reused render')
    print('Verified 16 wheel assignments, four controls and two native ID retests across 40 bounces.')
