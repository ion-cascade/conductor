"""Check the two-track Alchemy restart fixture's native results and solo bounces."""
import argparse
import json
import math
import runpy
import wave
from pathlib import Path

voices = runpy.run_path(str(Path(__file__).with_name('check-alchemy-voices.py')))
FINGERPRINTS = {
    'control': '0280863b43baaa41e5fe353d96f81af4394b4bd9e143f0f8d8c7ba6ab9f76202',
    'oldest': '537a0850a6f96611375e680295b1f4e7c078324cfc6ae7dc2657c714347383ed',
}


def expected_notes(mode):
    if mode == 'oldest':
        notes = [(48 + i, i * 96, 7200, 60) for i in range(32)] + [(80, 5280, 7200, 60)]
    elif mode == 'control':
        notes = [(48, 0, 3840, 80), (52, 4320, 5280, 80), (55, 5760, 6720, 80)]
    else:
        raise ValueError('Unknown fixture')
    return [dict(pitch=p, start_tick=s, end_tick=e, duration_ticks=e-s, channel=1, velocity=v)
            for p, s, e, v in notes]


def references(session):
    project, tracks = session['project'], session['tracks']
    rows = tracks['rows']
    if (project['status'] != 'issued' or not project['file_path'] or tracks['coverage'] != 'complete'
            or [(r['track_index'], r['name']) for r in rows] != [(0, 'Conductor Control'), (1, 'Conductor Lead')]):
        raise ValueError('Wrong or incomplete project')
    refs = {project['project_ref'], *(r['track_ref'] for r in rows)}
    if len(refs) != 3 or not all(isinstance(x, str) and x for x in refs):
        raise ValueError('Missing or ambiguous reference')
    return refs


def compare_sessions(before, after):
    if (references(before) & references(after) or before['project']['file_path'] != after['project']['file_path']
            or before['project']['project_epoch'] >= after['project']['project_epoch']
            or before['host_observation'] != after['host_observation']):
        raise ValueError('Expected fresh references for the same saved project and Logic version')


def verify(mode, patch, midi):
    for result in (patch, midi):
        if result['verified'] is not True or result['state'] != 'A' or result['success'] is not True:
            raise ValueError('Unverified result')
    if (patch['instrument'] != 'Alchemy' or patch['snapshot_hash'] != FINGERPRINTS[mode]
            or patch['operation'] != 'plugin.get_alchemy_state' or patch['verify_source'] != 'native_alchemy_save_copy'
            or patch['sound_fingerprint'] != FINGERPRINTS[mode] or patch['write_attempted'] is not False
            or len(patch['parameters']) != 864 or len(patch['routes']) != 4
            or patch['samples'] or patch['source_digests']):
        raise ValueError('Unexpected native patch')
    if (midi['operation'] != 'midi.read_track_notes' or midi['provider'] != 'native_whole_project_smf_export'
            or midi['ppq'] != 480 or midi['tempo_changes'] != [{'microseconds_per_quarter': 500000, 'tick': 0}]
            or midi['notes'] != expected_notes(mode)):
        raise ValueError('Unexpected MIDI readback')
    if not all(patch[key] and patch[key] == midi[key] for key in ('project_ref', 'target_ref')):
        raise ValueError('MIDI and patch targets differ')


def levels(path):
    with wave.open(str(path), 'rb') as stream:
        data = stream.readframes(384000)
    if len(data) != 384000 * 6:
        raise ValueError('Incomplete bounce')
    for channel in (0, 3):
        values = [int.from_bytes(data[i:i+3], 'little', signed=True) for i in range(channel, len(data), 6)]
        if min(values) <= -8388608 or max(values) >= 8388607 or not any(values):
            raise ValueError('Silent or clipped channel')
        yield 10 * math.log10(sum(x*x for x in values) / len(values) / 8388608**2)


def check(before, after):
    def read(folder, name):
        return json.loads((folder / (name + '.json')).read_text(encoding='utf-8'))
    compare_sessions(read(before, 'session'), read(after, 'session'))
    files, result = set(), {}
    for mode in FINGERPRINTS:
        patches, rms, scores = [], [], []
        for directory in (before, after):
            patch = read(directory, mode)
            verify(mode, patch, read(directory, mode + '-midi'))
            patches.append(patch)
            path = directory / (mode + '.wav')
            stat = path.stat()
            key = stat.st_dev, stat.st_ino
            if key in files:
                raise ValueError('Supply four independent bounces')
            files.add(key)
            scores.append(voices['check'](path, mode))
            rms.append(list(levels(path)))
        a, b = patches
        if any(a[k] != b[k] for k in ('parameters', 'routes', 'snapshot_hash', 'read_only_pairs', 'read_only_zone_values')):
            raise ValueError(f'{mode} patch changed')
        if any(not a[k] or not b[k] or a[k] == b[k] for k in ('project_ref', 'target_ref', 'instrument_ref')):
            raise ValueError(f'{mode} reference reused')
        if any(abs(x-y) >= 1 for x, y in zip(*rms)):
            raise ValueError(f'{mode} level changed by at least 1 dB')
        result[mode] = dict(parameters=len(a['parameters']), routes=len(a['routes']), audio=scores, rms_dbfs=rms)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('before', type=Path)
    parser.add_argument('after', type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(check(args.before, args.after), indent=2))
    except (OSError, ValueError, TypeError, KeyError, EOFError, wave.Error) as error:
        parser.error(str(error))
