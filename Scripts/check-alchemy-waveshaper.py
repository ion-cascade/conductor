"""Audit the fixed-phase Alchemy compressor and waveshaper experiment.

Each manifest key has two arrays, before and after reopening. Each array
lists a state JSON, independent native ACP, render JSONL and WAV. If a
new relay read the edit before rendering, append the original verified
write response to that first array and supply its subsequent read as
the state JSON. Use the
base and reset keys plus one or more single-control comparisons. Report
any unchanged audio separately, even when the native write persisted.
"""
import argparse
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))
require, same = pair['require'], pair['same_json']
COMPRESSOR = 'effects.1.1.type_22.'
WAVE = 'effects.1.2.type_23.'
BASE = {
    'CoPBasMd': False, 'WSPrRoll': .5, 'WSPoRoll': .5, 'WsBipolr': True,
    'positions': [0, .49686310, 1], 'levels': [0, .49605194, 1], 'curves': [.28070265, .67131078, .5],
}
EDITS = {
    'CoPBasMd': True, 'WSPrRoll': .75, 'WSPoRoll': .25, 'WsBipolr': False,
    'positions': [0, .25, 1], 'levels': [0, .75, 1], 'curves': [.875, .67131078, .5],
}
SOUND = '21676b7f38195a96e891fc3fb296e701468087746ffd0a31083c359af28c1c3a'


def parameter(key):
    return (COMPRESSOR if key == 'CoPBasMd' else WAVE) + key


def check_values(params, units, values):
    for key, value in values.items():
        name = parameter(key)
        unit = 'normalized_points' if isinstance(value, list) else 'bool' if type(value) is bool else 'normalized'
        require(same(params.get(name), value) and units.get(name) == unit, 'Wrong control or unit for ' + key)
    require(params['effects.1.1.enabled'] is True and params['effects.1.2.enabled'] is True
            and same(params[WAVE + 'WSMix'], 1) and same(params['source.a.oscillator.phase'], 0)
            and params['source.a.oscillator.enabled'] is True
            and all(params['source.' + s + '.enabled'] is (s == 'a') for s in 'abcd'),
            'Expected both effects on a single fixed-phase oscillator')


def native_rows(lines, values):
    """Replace only the seven expected rows with their reference values."""
    result = list(lines)
    markers = [i for i, row in enumerate(lines) if row.startswith('<')]
    require(lines.count('<waveshaperenv>') == 1, 'Missing or repeated waveshaper section')
    start = lines.index('<waveshaperenv>') + 1
    end = next((i for i in markers if i >= start), len(lines))
    require(start + 3 < end and lines[start] == 'WaveshaperEnvR0S1 = 3 2'
            and all(not row.strip() for row in lines[start+4:end]), 'Wrong curve owner or layout')
    for offset, key in enumerate(('positions', 'levels', 'curves'), 1):
        def vector(v):
            return ''.join(f'{n:.8f}\t' for n in v)
        require(lines[start+offset] == vector(values[key]), 'Wrong native ' + key)
        result[start+offset] = vector(BASE[key])
    for key in ('CoPBasMd', 'WSPrRoll', 'WSPoRoll', 'WsBipolr'):
        locations = [i for i, s in enumerate(lines) if s.startswith(key + ' = ')]
        require(len(locations) == 1 and lines[locations[0]] == f'{key} = {values[key]:.3f}',
                'Wrong native ' + key)
        result[locations[0]] = f'{key} = {BASE[key]:.3f}'
    header_end = markers[1]
    return [row for i, row in enumerate(result) if row.strip() and not (
        i < header_end and (row.startswith('Name = ') or row in ('Attribs = ', 'Attribs = 1')))]


def check(manifest):
    cases = set(manifest) - {'base', 'reset'}
    require({'base', 'reset'} <= set(manifest) and cases and cases <= set(EDITS), 'Incomplete comparison')
    reports, identities, runs = {}, set(), set()
    for name in ['base', *sorted(cases), 'reset']:
        expected = dict(BASE)
        if name in EDITS:
            expected[name] = EDITS[name]
        states, copies, audio = [], [], []
        require(len(manifest[name]) == 2, 'Expected a pair')
        for reopened, files in enumerate(manifest[name]):
            require(len(files) == 4 or (len(files) == 5 and not reopened and name != 'base'),
                    'Invalid native evidence list')
            result, native, log, wav, *original = map(Path, files)
            for path in (result, native, log, wav, *original):
                st = path.stat()
                key = st.st_dev, st.st_ino
                require(key not in identities, 'Reused artifact')
                identities.add(key)
            state = json.loads(result.read_text())
            if original:
                edit = json.loads(original[0].read_text())
                require(edit['operation'] == 'plugin.edit_alchemy_patch' and edit['state'] == 'A'
                        and edit['verified'] is True and edit['write_attempted'] is True and edit['success'] is True,
                        'Unverified original edit')
                for field in ('parameters', 'routes', 'sound_fingerprint', 'snapshot_hash', 'source_digests',
                              'samples', 'read_only_saved_settings', 'read_only_midi_extensions'):
                    require(same(state[field], edit[field]), 'Changed during reconnect ' + field)
            op = 'get_alchemy_state' if reopened or original else 'load_alchemy_preset' if name == 'base' else 'edit_alchemy_patch'
            require(state['operation'] == 'plugin.' + op and state['state'] == 'A' and state['verified'] is True
                    and state['success'] is True and state['write_attempted'] is (not reopened and not original), 'Invalid readback')
            rows, _, sound, _ = pair['native_copy'](native, allow_empty_tags=True)
            require(state['sound_fingerprint'] == sound, 'Unrelated native export')
            if name in ('base', 'reset'):
                require(sound == SOUND, 'Did not recover the reference sound')
            settings = {}
            review['rack_filter_rows'](native.read_bytes(), saved_effects=settings)
            require(settings == {COMPRESSOR[:-1]: {'CoPBasMd': f"{expected['CoPBasMd']:.3f}"},
                                 WAVE[:-1]: {k: f'{expected[k]:.3f}' for k in ('WSPrRoll', 'WSPoRoll', 'WsBipolr')}},
                    'Wrong native effect slots')
            stable = native_rows(rows, expected)
            params = state['parameters']
            check_values(params, state['units'], expected)
            if name == 'base' and not reopened:
                reference, baseline = stable, state
            require(stable == reference, 'Unrelated native rows changed')
            require(same(params, {**baseline['parameters'], **{parameter(k): v for k, v in expected.items()}}),
                    'Unrelated controls changed')
            for key in ('routes', 'samples', 'source_digests', 'read_only_saved_settings',
                        'read_only_midi_extensions', 'rack_filter_settings'):
                require(same(baseline[key], state[key]), 'Changed ' + key)
            require(not state['samples'] and not state['source_digests'] and 'sample_digest' not in state,
                    'Unexpected sample media')
            if reopened:
                require(states[0]['sound_fingerprint'] == sound, 'Reopened sound changed')
                for key in ('project_ref', 'target_ref', 'instrument_ref'):
                    require(states[0][key] != state[key], 'Stale ' + key)
            states.append(state)
            copies.append(native)
            receipts = [json.loads(row) for row in log.read_text().splitlines()]
            project, run, peak = pair['check_render'](state, receipts, wav)
            if not runs:
                original_project = project
            require(project == original_project and run not in runs, 'Wrong project or reused bounce')
            runs.add(run)
            metrics = pair['audio'](wav)
            require(abs(metrics['peak_dbfs'] - peak) <= .001, 'Inconsistent peak')
            audio.append(metrics)
        pair['check_midi_copies'](states, copies)
        require(audio[0]['pcm'] == audio[1]['pcm'], 'Different samples after reopening ' + name)
        reports[name] = audio[0]
    require(reports['base']['pcm'] == reports['reset']['pcm'], 'Reset audio mismatch')
    unchanged = sorted(k for k in cases if reports[k]['pcm'] == reports['base']['pcm'])
    return {'audio': reports, 'unchanged': unchanged}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('manifest', type=Path)
    result = check(json.loads(parser.parse_args().manifest.read_text()))
    print(json.dumps(result, indent=2))
    raise SystemExit(int(bool(result['unchanged'])))
