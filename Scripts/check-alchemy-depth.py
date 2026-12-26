"""Audit a single depth or additive pitch variation edit, project reopen and reset in the Echo fixture.

Each phase takes a state session JSONL, independent ACP, then one or more
render JSONL / WAV pairs. Supply the save-close-open and ready sessions
between the edit and reopened phase, plus the two Lead solo sessions.
This diagnostic never qualifies a factory revision or attributes a
waveform difference to the edit. A completed report exits with status 1.
"""
import argparse
import copy
from datetime import datetime
from itertools import combinations, product
import json
from pathlib import Path
import re
import runpy

inventory = runpy.run_path(str(Path(__file__).with_name('check-alchemy-route-inventory.py')))
pair, review, coverage = [inventory[k] for k in ('pair', 'review', 'coverage')]
require, same = pair['require'], pair['same_json']
PHASES = ['original', 'edited', 'reopened', 'restored']


def change_depth(routes, change):
    keys = set(change)
    required = {'action', 'destination', 'source', 'depth'}
    require(required <= keys <= required | {'via', 'occurrences'} and change['action'] == 'set',
            'Expected one depth change')
    value = change['depth']
    require(type(value) in (int, float) and 0 <= value <= 1 and round(value, 4) == value,
            'Invalid normalized depth')
    via = change.get('via', [])
    require(type(via) is list and (1 if 'via' in keys else 0) <= len(via) <= 7, 'Invalid parent path')
    path = via + [change['source']]
    numbers = change.get('occurrences', [1] * len(path))
    require(type(numbers) is list and len(numbers) == len(path)
            and all(type(n) is int and 1 <= n <= 64 for n in numbers), 'Invalid occurrence')
    result = copy.deepcopy(routes)
    group = [r for r in result if r['destination'] == change['destination']]
    repeated = False
    for name, n in zip(path, numbers):
        matches = [r for r in group if r['source'] == name]
        repeated |= len(matches) > 1
        require(n <= len(matches), 'Missing route')
        selected = matches[n-1]
        group = selected.get('depth_routes', [])
    require(repeated == ('occurrences' in keys), 'Ambiguous or stale path')
    old = selected['depth']
    require(old != value, 'No depth change')
    selected['depth'] = int(value) if value in (0, 1) else value
    return result, dict(change, depth=old)


def verify_bytes(original, edited, change, reset):
    # Compare every opaque row as well as the independently decoded route tree.
    before, after = original.split(b'\r\n'), edited.split(b'\r\n')
    require(len(before) == len(after), 'Changed line count')
    changed = [i for i, (a, b) in enumerate(zip(before, after)) if a != b and b.lstrip().startswith(b'Depth = ')]
    require(len(changed) == 1, 'Expected exactly one changed native depth')
    index = changed[0]
    match = re.fullmatch(rb'((?:  )+Depth = )([01]\.\d{4})(.*)', after[index])
    require(match and float(match[2]) == change['depth'], 'Unexpected native depth')
    after[index] = match[1] + format(reset['depth'], '.4f').encode() + match[3]
    pair['check_native_bytes'](original, b'\r\n'.join(after))


def pitch_change(changes, source, value, prior):
    base = 'source.' + source + '.'
    key = base + 'additive.pitch_variation'
    require(source in ('a', 'b', 'c', 'd') and set(changes) == {key}
            and type(changes[key]) in (int, float) and changes[key] == value
            and prior[base + 'enabled'] is True and prior[base + 'additive.enabled'] is True
            and prior[base + 'additive.mode'] == '0' and same(prior[key], 1 - value),
            'Expected only the active additive synthesis pitch variation switch')
    return {key: value}


def verify_pitch_bytes(original, edited, source):
    # Restore only the selected source's plain, unmodulated row for comparison.
    marker = b'\r\n<source>\r\n'
    parts = edited.split(marker)
    require(len(parts) == 5 and source in ('a', 'b', 'c', 'd'), 'Expected four sources')
    index = 'abcd'.index(source) + 1
    rows, end, rest = parts[index].partition(b'\r\n<')
    fields = rows.split(b'\r\n')
    hits = [i for i, row in enumerate(fields) if row.startswith(b'SAdPVar = ')]
    require(len(hits) == 1 and fields[hits[0]] == b'SAdPVar = 0.0000', 'Expected zero pitch variation')
    fields[hits[0]] = b'SAdPVar = 1.0000'
    parts[index] = b'\r\n'.join(fields) + end + rest
    pair['check_native_bytes'](original, marker.join(parts))


def check_authority(params, prior):
    for key in ('project_ref', 'target_ref', 'instrument_ref'):
        require(prior[key] and params[key] == prior[key], 'Stale ' + key)
    require(prior['snapshot_hash'] and params['expected_snapshot'] == prior['snapshot_hash'], 'Stale snapshot')


def check_read(state, reference):
    for key in ('parameters', 'routes', 'samples', 'source_digests', 'sound_fingerprint'):
        require(same(state[key], reference[key]), 'Changed ' + key)
    require(state.get('sample_digest') == reference.get('sample_digest'), 'Changed sample digest')


def load_log(path):
    return [json.loads(line, object_pairs_hook=coverage['unique_fields']) for line in path.read_text().splitlines()]


def session(rows):
    require(rows[0]['request']['method'] == 'initialize' and
            all(r['request']['method'] == 'tools/call' for r in rows[1:]), 'Wrong session')
    requests = [r['request']['params']['arguments'] for r in rows[1:]]
    results = [r['response']['result']['structuredContent'] for r in rows[1:]]
    require(requests[0]['command'] == 'inspect_session', 'Missing inspection')
    current = results[0]
    p, t = current['project'], current['tracks']
    require(p['status'] == 'issued' and p['project_ref'] and t['coverage'] == 'complete'
            and pair['expected_tracks'](t) and t['rows'][1]['track_ref'], 'Missing fixture')
    return current, requests[1:], results[1:]


def commands(requests):
    return [x['command'] for x in requests]


def state_session(rows, phase, previous, pitch=None):
    current, requests, responses = session(rows)
    read, edit = 'get_alchemy_state', 'edit_alchemy_patch'
    expected = [read, read, 'save']
    sequence = commands(requests)
    if phase == 'original' and 'load_alchemy_preset' in sequence:
        expected[1:1] = ['list_alchemy_presets', 'initialize_alchemy', 'load_alchemy_preset']
    elif phase in ('edited', 'restored'):
        expected.insert(1, edit)
        if pitch is None and phase == 'edited' and sequence.count(edit) == 2:
            expected[1:1] = [edit, read]
    require(sequence == expected, 'Unexpected ' + phase + ' sequence')
    project, lead = current['project'], current['tracks']['rows'][1]['track_ref']
    state, closed, saved = responses[-3:]
    require(saved['document_path'] == project['file_path'] and saved['success'] is True
            and saved['verified'] is True and saved['state'] == 'A', 'Unverified save')
    change = None
    for i, (request, response) in enumerate(zip(requests[:-1], responses[:-1])):
        command = request['command']
        params = request['params']
        require(response['operation'] == 'plugin.' + command, 'Wrong response')
        if command != 'list_alchemy_presets':
            require(params['project_ref'] == project['project_ref'] and params['target_ref'] == lead,
                    'Wrong instrument target')
        if command == edit:
            check_authority(params, responses[i-1])
            check_read(responses[i-1], previous)
            if pitch is not None:
                change = pitch_change(params['changes'], pitch, int(phase == 'restored'), previous['parameters'])
            else:
                require(set(params['changes']) == {'routes'} and len(params['changes']['routes']) == 1,
                        'Unexpected edits')
                change = params['changes']['routes'][0]
                if i == 1 and sequence.count(edit) == 2:
                    require(response['state'] == 'C' and response['success'] is False
                            and response['reason'] == 'routeConflict("' + change['destination'] + '")'
                            and response['write_attempted'] is False and rows[i+2]['response']['result']['isError'] is True,
                            'Expected refusal before writing')
                    continue
        require(rows[i+2]['response']['result']['isError'] is False
                and response['verified'] is True and response['success'] is True and response['state'] == 'A'
                and response['write_attempted'] is (command not in (read, 'list_alchemy_presets')),
                'Unverified operation')
        if command != 'list_alchemy_presets':
            require(response['project_ref'] == project['project_ref'] and response['target_ref'] == lead
                    and response['verify_source'] == 'native_alchemy_save_copy', 'Mismatched native read')
    if 'load_alchemy_preset' in sequence:
        pair['check_load_chain']([None, *requests], responses, project['project_ref'], lead)
        pair['check_factory_identity'](state, *coverage['reference_tables']())
    elif phase == 'original':
        # A manual diagnostic load supplies no MCP factory revision. Only
        # accept an independently archived sound, never infer load authority.
        records = coverage['load_records'](coverage['RECORDS'].read_text())
        require(any(row['sound'] == state['sound_fingerprint'] for row in records.values()),
                'Unknown archived sound')
    if phase in ('edited', 'restored'):
        require(state['changed'] is True, 'Edit did not report a change')
    require(requests[0]['params']['open_editor'] is True and requests[-2]['params']['close_editor'] is True
            and closed['editor_closed'] is True and state['snapshot_hash'] == closed['snapshot_hash'],
            'Unconfirmed close')
    if phase == 'reopened' or (phase == 'original' and 'load_alchemy_preset' not in sequence):
        check_read(responses[0], state)
    check_read(closed, state)
    return state, change


def check_cycle(cycle, ready, edited):
    start, requests, actions = session(cycle)
    end, later, _ = session(ready)
    project = start['project']
    require(not later and commands(requests) == ['save', 'close', 'open']
            and project['project_ref'] == edited['project_ref']
            and start['tracks']['rows'][1]['track_ref'] == edited['target_ref'], 'Wrong cycle')
    path = project['file_path']
    save, close, opened = actions
    require(save['document_path'] == path and save['verified'] is True and save['state'] == 'A'
            and save['success'] is True and same(requests[1]['params'], dict(confirmed=True, saving='no'))
            and same(requests[2]['params'], dict(confirmed=True, path=path))
            and close['operation'] == 'project.close' and close['success'] is True
            and opened['operation'] == 'project.open' and opened['success'] is True and opened['path'] == path
            and end['project']['project_epoch'] > project['project_epoch']
            and end['project']['project_ref'] != project['project_ref'], 'Unconfirmed reopen')


def compare_renders(groups):
    require(len(groups) == 4 and groups[0] and len({len(g) for g in groups}) == 1, 'Unequal render counts')

    def compare(pairs):
        return [dict(differences=pair['differences'](a, b), identical=a['pcm'] == b['pcm']) for a, b in pairs]

    return dict(within={k: compare(combinations(g, 2)) for k, g in zip(PHASES, groups)},
                recall=compare(product(groups[1], groups[2])), reset=compare(product(groups[0], groups[3])),
                edit=compare(product(groups[0], groups[1])))


def audit(groups, cycle, solo, *, pitch=None):
    require(len(groups) == 4 and all(len(g) >= 4 and len(g) % 2 == 0 for g in groups), 'Missing capture')
    if pitch is not None:
        require(all(len(g) == 8 for g in groups), 'Expected three renders per pitch variation state')
    files = [f for g in groups for f in g] + list(cycle) + list(solo)
    require(len({(f.stat().st_dev, f.stat().st_ino) for f in files}) == len(files), 'Reused input')
    states, changes, exports, renders, observations = [], [], [], [], []
    jobs = set()
    for phase, (log, copy_path, *audio) in zip(PHASES, groups):
        if phase == 'reopened':
            records = [load_log(p) for p in cycle]
            check_cycle(*records, states[-1])
            observations.extend(session(x)[0] for x in records)
        rows = load_log(log)
        observations.append(session(rows)[0])
        state, change = state_session(rows, phase, states[-1] if states else None, pitch)
        raw = copy_path.read_bytes()
        _, _, sound, name = pair['native_copy_bytes'](raw, allow_empty_tags=True)
        require(sound == state['sound_fingerprint'] and name == copy_path.stem, 'Wrong native copy')
        review['compare_readback'](raw, state)
        require(not inventory['inspect'](raw, state)[-1], 'Native route mismatch')
        states.append(state)
        changes.append(change)
        exports.append(raw)
        phase_renders = []
        for rec, wav in zip(audio[::2], audio[1::2]):
            rows = load_log(rec)
            observations.append(session(rows)[0])
            _, job, peak = pair['check_render'](state, rows, wav)
            require(job and job not in jobs, 'Reused bounce job')
            jobs.add(job)
            metrics = pair['audio'](wav)
            project = rows[-1]['response']['result']['structuredContent']['projects'][0]
            require(project['opened'] is False, 'Bounce requested a project open')
            evidence = project['artifacts'][0]['evidence']
            require(not pair['near_silent'](metrics) and abs(metrics['peak_dbfs'] - peak) <= .001
                    and pair['silence_ratio'](metrics) == evidence['silence_ratio'], 'WAV disagrees with receipt')
            phase_renders.append(metrics)
        renders.append(phase_renders)
    series = runpy.run_path(str(Path(__file__).with_name('check-alchemy-render-series.py')))
    series['check_solo'](load_log(solo[0]), True, observations[0])
    series['check_solo'](load_log(solo[1]), False, observations[-1])
    prior = None
    for item in observations:
        require(item['project']['file_path'] == observations[0]['project']['file_path'] and
                item['host_observation'] == observations[0]['host_observation'], 'Changed host or project')
        start, end = [datetime.fromisoformat(item['capture'][k].replace('Z', '+00:00')) for k in ('began_at', 'ended_at')]
        require(start.tzinfo and start <= end and (prior is None or prior < start), 'Unexpected session order')
        prior = end
    first, edited, reopened, restored = states
    for key in ('project_ref', 'target_ref', 'instrument_ref'):
        require(edited[key] and reopened[key] and edited[key] != reopened[key], 'Stale ' + key)
    if pitch is not None:
        require(first['operation'] == 'plugin.load_alchemy_preset', 'Expected exact factory load')
        reset = changes[3]
        expected = dict(first, parameters={**first['parameters'], **changes[1]})
        verify_pitch_bytes(exports[0], exports[1], pitch)
    else:
        routes, reset = change_depth(first['routes'], changes[1])
        # Swift reports integral normalized depths as 0 or 1. Validate both
        # requests as numbers before comparing with a JSON 0.0 or 1.0.
        change_depth(edited['routes'], changes[3])
        require(reset == changes[3], 'Reset request differs from original')
        expected = dict(first, routes=routes)
        verify_bytes(exports[0], exports[1], changes[1], reset)
    require(first['sound_fingerprint'] != edited['sound_fingerprint'], 'Missing sound change')
    check_read(edited, dict(expected, sound_fingerprint=edited['sound_fingerprint']))
    check_read(reopened, edited)
    check_read(restored, first)
    pair['check_native_bytes'](exports[1], exports[2])
    pair['check_native_bytes'](exports[0], exports[3])
    return dict(factory_qualified=False, sound=first['sound_fingerprint'], change=changes[1], reset=reset,
                renders=dict(zip(PHASES, renders)), comparisons=compare_renders(renders))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for phase in PHASES:
        parser.add_argument('--' + phase, type=Path, nargs='+', required=True)
    parser.add_argument('--solo', type=Path, nargs=2, required=True)
    parser.add_argument('--cycle', type=Path, nargs=2, required=True)
    parser.add_argument('--pitch-variation', choices=list('abcd'))
    args = parser.parse_args()
    print(json.dumps(audit([getattr(args, p) for p in PHASES], args.cycle, args.solo, pitch=args.pitch_variation), indent=2))
    raise SystemExit(1)  # Diagnostic only, never promote a blocked revision.
