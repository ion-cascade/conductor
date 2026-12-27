"""Replay the original 61 restricted pairs from a private JSON path index.

The index maps factory revision SHA-256 to [original WAV, reopened WAV].
Only numerical diagnostics leave the private workspace. This is never a
qualification receipt, including when an individual comparison passes.
"""
import argparse
import hashlib
import json
from pathlib import Path
import runpy
import wave

scripts = Path(__file__).parent
pair = runpy.run_path(str(scripts / 'check-alchemy-factory-pair.py'))
coverage = runpy.run_path(str(scripts / 'check-alchemy-coverage.py'))
require = pair['require']


def restricted():
    records = coverage['current_records']({})
    historical = coverage['historical_failures'](records)
    rows = [r for r in records.values() if r['failed_audio_checks']]
    rows.extend(r for r in coverage['load_records'](coverage['HISTORICAL_AUDIO'].read_text()).values()
                if r['revision'] in historical)
    by_revision = {r['revision']: r for r in rows}
    require(len(rows) == len(by_revision) == 61, 'Original restriction set changed')
    return by_revision


def spectrum(power):
    import numpy as np
    order = np.argsort(-power, kind='stable')
    if not power[order[0]]:
        return []
    return [int(i)*10 for i in order[:2] if power[i] > 0]


def signal_difference(first, reopened):
    """Describe differences only. Neither align nor rescale PCM for the release gate."""
    import numpy as np
    changed = np.flatnonzero((first != reopened).any(axis=1))
    power = (first**2).sum()
    require(power > 0, 'No reference signal for gain comparison')
    gain = float((first * reopened).sum() / power)
    residual = reopened - gain * first
    # For an exact zero-padded shift, the first nonzero frame must move by the shift.
    # Verify both channels and both boundaries, including any truncated release.
    starts = [np.flatnonzero(v.any(axis=1)) for v in (first, reopened)]
    delay = None
    if len(starts[1]) and len(changed):
        offset = int(starts[1][0] - starts[0][0])
        if 0 < abs(offset) <= 512:
            x, y = (first, reopened) if offset > 0 else (reopened, first)
            n = abs(offset)
            if not x[-n:].any() and not y[:n].any() and np.array_equal(x[:-n], y[n:]):
                delay = offset
    return dict(first_change=int(changed[0]) if len(changed) else None,
                changed_frames=len(changed), exact_delay=delay, global_gain=gain,
                residual_max_lsb=float(abs(residual).max() * 8388608))


def diagnose(path, expected, wav_digest=None, *, capture=None):
    import numpy as np
    if wav_digest:
        require(hashlib.sha256(path.read_bytes()).hexdigest() == wav_digest, 'Wrong historical WAV')
    with wave.open(str(path), 'rb') as stream:
        require(stream.getparams()[:4] == (2, 3, 48000, 384000), 'Expected original stereo PCM24')
        pcm = stream.readframes(384000)
    metrics, power = pair['analyze_pcm'](pcm)
    require(metrics['pcm'] == expected['pcm'], 'Wrong original PCM')
    require(all(metrics[k] == v for k, v in expected.items()), 'Archive measurement mismatch')
    # Signed little-endian PCM24 in units of full scale, without a gain adjustment.
    raw = np.frombuffer(pcm, dtype=np.uint8).reshape(384000, 2, 3).astype(np.int32)
    values = ((raw[:, :, 0] | raw[:, :, 1] << 8 | raw[:, :, 2] << 16) << 8) / 2147483648.
    if capture is not None:
        capture.append(values)
    active = np.flatnonzero((np.abs(values) >= .001).any(axis=1))
    require(len(active) + metrics['silent_frames'] == 384000, 'Frame count mismatch')
    seconds = values.reshape(8, 48000, 2)
    energy = abs(np.fft.rfft(seconds, axis=1)/48000)**2
    energy[:, 1:-1] *= 2
    low, high = energy[:, :100].sum(axis=1), energy[:, 100:].sum(axis=1)
    require(np.allclose(low + high, (seconds**2).mean(axis=1), atol=0, rtol=1e-10), 'Lost energy')
    blocks = seconds.reshape(8, 10, 4800, 2) * np.hanning(4800)[None, None, :, None]
    per_second = (abs(np.fft.rfft(blocks, axis=2))**2).mean(axis=(1, 3))
    # Each band's contribution uses the same full-window denominator.
    weight = np.sqrt(power)
    contributions = {}
    for start, stop in [(0, 100), (100, 250), (250, 1000), (1000, 4000), (4000, 24010)]:
        hz = np.arange(start, stop, 10)
        contributions[str(start)] = float((hz * weight[hz//10]).sum()/weight.sum())
    require(abs(sum(contributions.values()) - metrics['centroid']) < 1e-6, 'Lost centroid contribution')
    return dict(metrics=metrics, active_frames=len(active), first_active=int(active[0]) if len(active) else None,
                silent_fraction=pair['silence_ratio'](metrics), near_silent=pair['near_silent'](metrics),
                top_two_hz=spectrum(power), top_two_hz_by_second=[spectrum(row) for row in per_second],
                mean_square_below_100_lr=low.tolist(), mean_square_from_100_lr=high.tolist(),
                centroid_contribution_hz_by_lower_bound=contributions)


def replay(index):
    rows = restricted()
    require(type(index) is dict and set(index) == set(rows), 'Expected only the 61 original revisions')
    results = {}
    for revision, record in sorted(rows.items()):
        paths = index[revision]
        require(type(paths) is list and len(paths) == 2 and all(type(p) is str for p in paths),
                'Expected two ordered paths')
        stereo = []
        a, b = [diagnose(Path(paths[i]), record[key], record.get('wav_files', [None, None])[i], capture=stereo)
                for i, key in enumerate(('first', 'reopened'))]
        checks = pair['differences'](a['metrics'], b['metrics'])
        if a['near_silent'] or b['near_silent']:
            checks.append('near_silent_output')
        require(checks and set(checks) == set(record.get('failed_audio_checks', checks)), 'Changed failures')
        results[revision] = dict(preset=record['preset'], first=a, reopened=b, failures=checks,
                                 signal_difference=signal_difference(*stereo),
                                 centroid_ratio=a['metrics']['centroid']/b['metrics']['centroid'])
    return dict(factory_qualified=False, diagnostic='original_restricted_pairs', results=results)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('index', type=Path)
    args = parser.parse_args()
    print(json.dumps(replay(json.loads(args.index.read_text(), object_pairs_hook=coverage['unique_fields'])),
                     allow_nan=False, sort_keys=True))
