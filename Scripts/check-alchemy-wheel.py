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
    require(size in (8, 16) and type(index) is int and index in range(size)
            and type(params.get(TARGET)) is int and params[TARGET] == index
            and state['read_only_performance']['PerModWl'] == str(index)
            and same(state['choices'][TARGET], list(range(size))) and state['units'][TARGET] == 'native_index',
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


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    directory = parser.parse_args().directory
    ids = [run for i in range(16) for run in verify(directory, i)]
    ids.extend(controls(directory))
    ids.extend(panel_controls(directory))
    ids.extend(run for i in (8, 15) for run in verify(directory, i, raw=True))
    require(len(set(ids)) == 40, 'Reused render')
    print('Verified 16 wheel assignments, four controls and two native ID retests across 40 bounces.')
