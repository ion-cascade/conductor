"""Check Conductor Echo's native pan route changes against the saved sessions and audio."""
import argparse
import json
from pathlib import Path
import runpy

series = runpy.run_path(str(Path(__file__).with_name('check-alchemy-render-series.py')))
pair, require, same = series['pair'], series['require'], series['same']
LABELS = ['base141', 'nativezero141', 'nativezero141back', 'nativeeleven141', 'nativeeleven141back', 'restored141']
PAN = 'source.a.pan'
REFS = ['project_ref', 'target_ref', 'instrument_ref']


def read(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def session(rows, commands):
    require(rows[0]['request']['method'] == 'initialize'
            and all(r['request']['method'] == 'tools/call' for r in rows[1:])
            and [r['request']['params']['arguments']['command'] for r in rows[1:]]
            == ['inspect_session', *commands], 'Unexpected session sequence')
    return [r['response']['result']['structuredContent'] for r in rows[1:]]


def check_route(base, patch, index):
    routes = [row for row in patch['routes'] if row['destination'] == PAN]
    expected = [] if index is None else [dict(destination=PAN, source=f'native.5.{index}',
                                              depth=1, depth_unit='normalized', mod_map=0)]
    require(same(routes, expected)
            and same([r for r in patch['routes'] if r['destination'] != PAN], base['routes']),
            'Unexpected modulation')
    for field in ['parameters', 'samples', 'source_digests', 'route_sources',
                  *(key for key in base if key.startswith('read_only_'))]:
        require(same(base[field], patch[field]), 'Changed ' + field)
    require(all(f'native.5.{i}' in patch['route_sources'] for i in (0, 11)), 'Source missing')


def cycle(root, label, path):
    def load(suffix, commands):
        log, = root.glob(label + '-' + suffix + '-[0-9]*.jsonl')
        return session(read(log), commands)
    before, saved, closed, opened = load('save', ['save', 'close', 'open'])
    after, = load('ready', [])
    require(all(x['success'] is True for x in [saved, closed, opened])
            and opened['path'] == before['project']['file_path'] == after['project']['file_path'] == path
            and after['project']['project_epoch'] > before['project']['project_epoch'], 'Missing project cycle')


def verify(root):
    runs, patches, audio, references = set(), [], [], []
    moving = []
    timeline = []
    for label, index in zip(LABELS, [None, 0, 0, 11, 11, None]):
        edit, render = sorted(root.glob(label + '-[0-9]*.jsonl'))
        timeline.extend([edit, render])
        wav, = root.glob(label + '-[0-9]*.wav')
        back = label.endswith('back')
        commands = ['get_alchemy_state']
        if not patches:
            commands.extend(['initialize_alchemy', 'get_alchemy_state'])
        if not back:
            commands.append('edit_alchemy_patch')
        info, *reads, patch, closed, saved = session(read(edit), commands + ['get_alchemy_state', 'save'])
        render_rows = read(render)
        path, run, peak = pair['check_render'](patch, render_rows, wav)
        require(run not in runs and info['project']['file_path'] == path
                and patch['project_ref'] == info['project']['project_ref']
                and patch['target_ref'] == info['tracks']['rows'][1]['track_ref']
                and patch['operation'] == 'plugin.' + commands[-1] and patch['verified'] is True
                and patch['success'] is True and patch['state'] == 'A' and patch['write_attempted'] is (not back)
                and patch['verify_source'] == 'native_alchemy_save_copy'
                and closed['verified'] is True and closed['editor_closed'] is True
                and closed['snapshot_hash'] == patch['snapshot_hash'] and saved['success'] is True
                and saved['document_path'] == path, 'Unverified session or save')
        if back:
            cycle(root, label[:-4], path)
            require(all(patch[k] and patch[k] != patches[-1][k] for k in REFS)
                    and patch['sound_fingerprint'] == patches[-1]['sound_fingerprint'], 'Stale or changed patch')
        elif patches:
            require(reads[0]['sound_fingerprint'] == patches[-1]['sound_fingerprint'], 'Wrong starting patch')
        else:
            require(reads[1]['initialized'] is True and reads[1]['sound_fingerprint'] == reads[2]['sound_fingerprint'],
                    'Missing initialized reference')
        patches.append(patch)
        check_route(patches[0], patch, index)
        runs.add(run)
        references.append(render_rows[1]['response']['result']['structuredContent'])
        audio.append(measure(wav, peak))
        if index == 11:
            moving.append(pair['audio'](wav))
    require(not pair['differences'](*moving), 'Reopened stereo comparison failed')
    solos = sorted(root.glob('solo-1-[0-9]*.jsonl'))
    first = min(root.glob(LABELS[0] + '-[0-9]*.jsonl'))
    last = max(root.glob(LABELS[-1] + '-[0-9]*.jsonl'))

    def stamp(path):
        return int(path.stem.split('-')[-1])

    require(all(stamp(a) < stamp(b) for a, b in zip(timeline, timeline[1:])), 'Out-of-order sessions')
    before = max(f for f in solos if stamp(f) < stamp(first))
    after = min(f for f in solos if stamp(f) > stamp(last))
    require(not any(stamp(before) < stamp(f) < stamp(after) for f in solos), 'Unexpected solo change')
    series['check_solo'](read(before), True, references[0])
    series['check_solo'](read(after), False, references[-1])
    require(patches[0]['sound_fingerprint'] == patches[-1]['sound_fingerprint']
            and len({p['sound_fingerprint'] for p in patches}) == 3, 'Wrong restored sound')
    return compare(audio)


def measure(path, peak):
    import numpy as np
    import wave
    with wave.open(str(path), 'rb') as wav:
        require(wav.getparams()[:4] == (2, 3, 48000, 384000), 'Wrong stereo format or duration')
        pcm = wav.readframes(384000)
    raw = np.frombuffer(pcm, dtype=np.uint8).reshape(384000, 2, 3).astype(np.int32)
    signed = (raw[:, :, 0] | raw[:, :, 1] << 8 | raw[:, :, 2] << 16) << 8
    pair['check_pcm24_limits'](int(signed.min()) >> 8, int(signed.max()) >> 8)
    data = signed / 2147483648.
    require(np.abs(data).max() > 0 and abs(20*np.log10(np.abs(data).max()) - peak) < .001,
            'Silent or mismatched peak')
    return data


def gains(base, data):
    """Fit each channel to the reference over 100–400 ms of each note."""
    import numpy as np
    ref = base.reshape(8, 48000, 2)[:, 4800:19200, :1]
    signal = data.reshape(8, 48000, 2)[:, 4800:19200]
    energy = (ref**2).mean(axis=1)
    require(np.all(energy > 1e-6), 'Missing reference note')
    gain = (ref*signal).mean(axis=1) / energy
    require(np.all(gain >= 0) and np.max(np.abs(ref*gain[:, None, :] - signal)) < .001,
            'Changed waveform')
    return gain


def check_balance(left, right, index):
    require(len(left) == len(right) == 8, 'Missing note')
    for a, b in zip(left, right):
        require(1.9 < a*a + b*b < 2.1 and 0 <= a < b, 'Unexpected pan or gain')
    if index == 0:
        require(all(a == 0 for a in left), 'Expected hard right')
    else:
        require(index == 11 and max(left) - min(left) > .1, 'No measurable note variation')


def compare(audio):
    import numpy as np
    base, zero, zero_back, eleven, eleven_back, restored = audio
    require(np.array_equal(base, restored) and np.array_equal(base[:, 0], base[:, 1]),
            'Expected centered audio and exact restoration')
    require(np.array_equal(zero, zero_back) and not np.any(zero[:, 0]), 'Hard pan changed')
    results = {}
    for label, data, index in zip(LABELS[1:-1], audio[1:-1], [0, 0, 11, 11]):
        left, right = gains(base, data).T
        check_balance(left, right, index)
        results[label] = dict(left=left.round(4).tolist(), right=right.round(4).tolist())
    require(not np.array_equal(eleven, eleven_back), 'Expected a changed pattern in these recordings')
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    print(json.dumps(verify(parser.parse_args().directory)))
