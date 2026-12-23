"""Audit isolated Crypt Crawlers source C level and pan changes on the Echo project."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
import wave

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))
require, same = pair['require'], pair['same_json']
LEVEL, PAN = 'source.c.level', 'source.c.pan'
STAGES = ['base', 'level', 'level_reopened', 'pan', 'pan_reopened', 'restored']
VALUES = [(0.405, 0.5), (0.55, 0.5), (0.55, 0.5), (0.55, 0.25), (0.55, 0.25), (0.405, 0.5)]


def source_rows(data, ordinal, controls):
    sources = data.split(b'\r\n<source>\r\n')
    require(len(sources) == 5, 'Expected four sources')
    head, marker, rest = sources[ordinal].partition(b'\r\n<')
    require(marker, 'Missing source boundary')
    lines = head.split(b'\r\n')
    for key, value, suffix in controls:
        indices = [i for i, line in enumerate(lines) if line.startswith((key + ' = ').encode())]
        require(len(indices) == 1 and lines[indices[0]] == f'{key} = {value:.4f} {suffix:.4f}'.encode(),
                'Wrong or repeated paired source row')
        lines[indices[0]] = f'{key} = 0.0000 {suffix:.4f}'.encode()
    sources[ordinal] = b'\r\n'.join(lines) + marker + rest
    return b'\r\n<source>\r\n'.join(sources)


def mix_rows(data, level, pan):
    return source_rows(data, 3, [('SAmp', level, .01), ('SPan', pan, .01)])


def stereo(wav, digest):
    import numpy as np
    with wave.open(str(wav), 'rb') as stream:
        pcm = stream.readframes(stream.getnframes())
    require(hashlib.sha256(pcm).hexdigest() == digest, 'PCM changed during measurement')
    b = np.frombuffer(pcm, dtype=np.uint8).reshape(-1, 2, 3).astype(np.int32)
    samples = ((b[:, :, 0] | b[:, :, 1] << 8 | b[:, :, 2] << 16) << 8) / 2147483648.
    return (10 * np.log10((samples ** 2).mean(axis=0))).tolist()


def check_state(state, base, level, pan):
    require(state['verified'] is True and state['state'] == 'A' and
            state['verify_source'] == 'native_alchemy_save_copy', 'Unverified native read')
    expected = {**base['parameters'], LEVEL+'.primary': level, PAN+'.primary': pan}
    require(same(state['parameters'], expected), 'Parameter mismatch')
    for name, value in [(LEVEL, level), (PAN, pan)]:
        require(name not in expected and name not in state['route_destinations']
                and name+'.primary' not in state['route_destinations']
                and state['units'][name+'.primary'] == 'normalized'
                and same(state['read_only_pairs'][name], [value, 0.01]), 'Invalid pair or route')
    require(all(expected['source.'+s+'.enabled'] is (s == 'c') for s in 'abcd')
            and expected['source.c.granular.enabled'] is True and expected['morph.c.enabled'] is False
            and expected['source.c.granular.random_time'] == expected['source.c.granular.random_pan'] == 0
            and all(expected[f'effects.1.{i}.enabled'] is False for i in range(1, 5)), 'Source C is not isolated')
    for key in ['routes', 'samples', 'sample_digest', 'source_digests']:
        require(same(state[key], base[key]), 'Changed ' + key)


def check_response(channels):
    for i in (0, 1, 2, 5):
        left, right = channels[i]
        require(abs(left - right) < 0.01, 'Expected centered output')
    for i in (1, 2):
        require(all(7 < x - y < 9 for x, y in zip(channels[i], channels[0])), 'Level change missing')
    for i in (3, 4):
        left, right = channels[i]
        require(6 < left - right < 8, 'Pan change missing or reversed')


def captures(groups, values, check, normalize):
    require(len(groups) == len(values), 'Missing captures')
    for column in zip(*groups):
        require(len({(path.stat().st_dev, path.stat().st_ino) for path in column}) == len(groups), 'Reused input')
    states, metrics, channels = [], [], []
    runs, projects = set(), set()
    for i, (state_file, copy, log, wav) in enumerate(groups):
        state = json.loads(state_file.read_text())
        states.append(state)
        check(state, states[0], *values[i])
        raw = copy.read_bytes()
        _, _, sound, title = pair['native_copy'](copy, allow_empty_tags=True)
        require(title == copy.stem and sound == state['sound_fingerprint'], 'Wrong independent export')
        review['compare_readback'](raw, state)
        body = normalize(raw, *values[i])
        if i == 0:
            original = body
        else:
            pair['check_native_bytes'](original, body)
        rows = [json.loads(row) for row in log.read_text().splitlines()]
        project, run, peak = pair['check_render'](state, rows, wav)
        require(run and run not in runs, 'Reused render')
        projects.add(project)
        runs.add(run)
        m = pair['audio'](wav)
        ratio = rows[-1]['response']['result']['structuredContent']['projects'][0]['artifacts'][0]['evidence']['silence_ratio']
        require(abs(peak-m['peak_dbfs']) <= .001 and not pair['near_silent'](m)
                and type(ratio) in (int, float) and ratio == pair['silence_ratio'](m), 'Invalid audio evidence')
        metrics.append(m)
        channels.append(stereo(wav, m['pcm']))
    require(len(projects) == 1, 'Different projects')
    return states, metrics, channels


def compare(states, metrics, indices):
    for i in indices:
        require(all(states[i][k] != states[i+1][k] for k in ['project_ref', 'target_ref', 'instrument_ref']),
                'Stale references')
        require(states[i]['sound_fingerprint'] == states[i+1]['sound_fingerprint']
                and not pair['differences'](metrics[i], metrics[i+1]), 'Reopen mismatch')
    require(states[0]['sound_fingerprint'] == states[-1]['sound_fingerprint']
            and not pair['differences'](metrics[0], metrics[-1]), 'Restore mismatch')


def audit(groups):
    states, metrics, channels = captures(groups, VALUES, check_state, mix_rows)
    compare(states, metrics, [1, 3])
    for a, b in [(0, 5), (1, 2), (3, 4)]:
        require(metrics[a]['pcm'] == metrics[b]['pcm'], 'Expected sample-identical PCM')
    check_response(channels)
    return {stage: dict(m, stereo_dbfs=c) for stage, m, c in zip(STAGES, metrics, channels)}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for stage in STAGES:
        parser.add_argument(stage, nargs=4, type=Path, help='State JSON, independent ACP, render JSONL and stereo WAV')
    args = parser.parse_args()
    print(json.dumps(audit([getattr(args, key) for key in STAGES]), indent=2))
