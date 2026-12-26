"""Compare two independent factory loads before either project is reopened.

For each view pass the solo-on, load and bounce JSONL, native ACP and WAV.
A diagnostic always exits nonzero. It cannot authorize a preset.
"""
import argparse
import hashlib
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
require = pair['require']


def measure(files, view):
    solo, load, render, native, wav = files
    logs = [list(map(json.loads, path.read_text().splitlines())) for path in (solo, load, render)]
    require(len(logs[1]) == 8, 'Need a verified initial load without recovery reads')
    state = logs[1][5]['response']['result']['structuredContent']
    metrics = pair['audio'](wav)
    project, run, peak = pair['check_render'](state, logs[2], wav, near_silent=pair['near_silent'](metrics))
    sessions = pair['check_initial_load'](logs, state, project, view)
    evidence = logs[2][3]['response']['result']['structuredContent']['projects'][0]['artifacts'][0]['evidence']
    require(abs(metrics['peak_dbfs'] - peak) <= .001 and
            pair['silence_ratio'](metrics) == evidence['silence_ratio'], 'Bounce evidence mismatch')
    return state, sessions[1]['host_observation'], project, run, metrics


def check_matching_inputs(left, right):
    # Older Editor reports predate several fields. Require every reported
    # parameter in the later Controls response and compare complete ACPs too.
    for key in ('routes', 'samples', 'source_digests', 'sample_digest'):
        require(pair['same_json'](left[key], right[key]), 'Changed ' + key)
    sources = left['source_digests']
    require(sources and all(key in 'abcd' and len(key) == 1 for key in sources), 'Missing sample sources')
    payload = '\n'.join(f'{key}={sources[key]}' for key in sorted(sources))
    require(hashlib.sha256(payload.encode()).hexdigest() == left['sample_digest'], 'Invalid media digest')
    before, after = left['parameters'], right['parameters']
    require(before and before.keys() <= after.keys() and
            pair['same_json'](before, {key: after[key] for key in before}), 'Changed common parameters')


def compare(editor, controls):
    left, host, project, first, a = measure(editor, 'editor')
    right, other, path, second, b = measure(controls, 'controls')
    require(project == path and host == other and first and second and first != second
            and not editor[4].samefile(controls[4]), 'Need distinct bounces on the same project and Logic build')
    revision = left['loaded_preset']['sha256']
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    pins = coverage['crossfade_losses']()
    revisions, _ = coverage['reference_tables']()
    for state in (left, right):
        pair['check_factory_identity'](state, revisions, pins)
    require(not editor[0].samefile(controls[0]), 'Reused solo receipt')
    require(revision in pins and right['loaded_preset']['sha256'] == revision
            and left['preset'] == right['preset']
            and left['sound_fingerprint'] == right['sound_fingerprint'] == pins[revision],
            'Expected the same pinned crossfade-sensitive revision and sound')
    check_matching_inputs(left, right)
    exports = [editor[3], controls[3]]
    pair['check_controls_copies'](left, right, exports)
    pair['check_native_bytes'](*(f.read_bytes() for f in exports))
    records = coverage['load_records'](coverage['RECORDS'].read_text())
    record = records[left['preset']]
    require(record['revision'] == revision and record['sound'] == pins[revision]
            and record['native_exports'][0] == hashlib.sha256(exports[1].read_bytes()).hexdigest()
            and record['first']['pcm'] == b['pcm'], 'Wrong Controls baseline')
    return dict(preset=left['preset'], revision=revision, sound=pins[revision],
                native_exports=[hashlib.sha256(f.read_bytes()).hexdigest() for f in exports],
                diagnostic='initial_views', factory_qualified=False, editor=a, controls=b,
                differences=pair['differences'](a, b),
                near_silent=[pair['near_silent'](m) for m in (a, b)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('editor', 'controls'):
        parser.add_argument('--' + name, nargs=5, type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(compare(args.editor, args.controls), sort_keys=True))
    raise SystemExit(1)
