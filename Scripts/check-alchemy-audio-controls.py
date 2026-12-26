"""Compare archived first renders to every reopened render. Diagnostic only."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import runpy
import wave

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
require = pair['require']


def verified_metrics(pcm, archived):
    """Allow FFT rounding differences only. Use measured values for every decision."""
    actual, _ = pair['analyze_pcm'](pcm)
    require(actual.keys() == archived.keys(), 'Unexpected archived measurements')
    for key, value in actual.items():
        saved = archived[key]
        if isinstance(value, float):
            matches = type(saved) in (int, float) and math.isclose(value, saved, rel_tol=1e-12, abs_tol=1e-12)
        else:
            matches = type(saved) is type(value) and saved == value
        require(matches, 'Archived measurement differs from PCM: ' + key)
    return actual


def spectrum(path, digest, *, archived=None):
    """Fixed stereo time-frequency cells, retaining the full four-second tail."""
    import numpy as np
    with wave.open(str(path), 'rb') as stream:
        require(stream.getparams()[:4] == (2, 3, 48000, 384000), 'Unexpected PCM format')
        pcm = stream.readframes(384000)
    require(len(pcm) == 384000 * 6 and hashlib.sha256(pcm).hexdigest() == digest,
            'PCM disagrees with the archived pair')
    if archived is not None:
        measured = verified_metrics(pcm, archived)
    raw = np.frombuffer(pcm, dtype=np.uint8).reshape(-1, 2, 3).astype(np.int32)
    values = (raw[:, :, 0] | raw[:, :, 1] << 8 | raw[:, :, 2] << 16) << 8
    frames = values.reshape(16, 5, 4800, 2) / 2147483648.
    power = abs(np.fft.rfft(frames * np.hanning(4800)[:, None], axis=2)) ** 2
    # Group 10 Hz bins by twelfth octave, with DC separate.
    groups = np.floor(12 * np.log2(np.arange(1, 2401))).astype(int) + 1
    boundaries = np.r_[0, 1, np.flatnonzero(np.diff(groups)) + 2]
    energy = np.add.reduceat(power.sum(axis=1), boundaries, axis=1).ravel()
    require(energy.sum() > 0, 'Silent analysis windows')
    feature = np.sqrt(energy / energy.sum())
    return feature if archived is None else (feature, measured)


def compare(rows, first, reopened):
    import numpy as np
    similarity = first @ reopened.T
    n = len(rows)
    require(similarity.shape == (n, n) and n > 1 and np.isfinite(similarity).all(), 'Invalid matrix')
    output = []
    for i, row in enumerate(rows):
        original = row['first']
        def failures(other):
            quiet = pair['near_silent'](original) or pair['near_silent'](other)
            return pair['audio_failures'](original, other, near_silent=quiet, blocked=False)
        require(failures(row['reopened']) == row['failed_audio_checks'], 'Pair verdict changed')
        # Preserve the chronological verdict. The denominator is the second recording.
        reverse = pair['audio_failures'](row['reopened'], original,
                                         near_silent=pair['near_silent'](original) or pair['near_silent'](row['reopened']),
                                         blocked=False)
        others = [j for j in range(n) if j != i]
        admitted = [rows[j]['revision'] for j in others if not failures(rows[j]['reopened'])]
        best = max(others, key=lambda j: similarity[i, j])
        margin = float(similarity[i, i] - similarity[i, best])
        output.append(dict(revision=row['revision'], preset=row['preset'], original_failures=row['failed_audio_checks'],
                           reverse_failures=reverse,
                           other_revisions_within_limits=admitted, strongest_alternative=rows[best]['preset'],
                           own=float(similarity[i, i]), other=float(similarity[i, best]),
                           rank='first' if margin > 1e-10 else 'behind' if margin < -1e-10 else 'tie'))
    return output


def audit(rows, index):
    expected = [key for row in rows for key in row['native_exports']]
    require(len(rows) == len({r['revision'] for r in rows}) == 394
            and all(r['native_match'] is True and r['session_logs_checked'] is True
                    and len(r['native_exports']) == 2 for r in rows)
            and len(set(expected)) == len(index) == 788 and set(index) == set(expected),
            'Expected 394 independent pairs')
    files = [Path(path).stat() for path in index.values()]
    require(len({(f.st_dev, f.st_ino) for f in files}) == len(files), 'Repeated WAV file')
    import numpy as np
    measured = [dict(row) for row in rows]
    matrices = []
    for i, side in enumerate(('first', 'reopened')):
        features = []
        for row in measured:
            path = index[row['native_exports'][i]]
            feature, row[side] = spectrum(path, row[side]['pcm'], archived=row[side])
            features.append(feature)
        matrices.append(np.stack(features))
    return dict(diagnostic_only=True, comparisons=compare(measured, *matrices))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('index', type=Path, help='Private JSON mapping native export digests to WAV paths')
    args = parser.parse_args()
    ledger = Path(__file__).resolve().parents[1] / 'docs/conductor/alchemy-factory-evidence.jsonl'
    print(json.dumps(audit(list(map(json.loads, ledger.read_text().splitlines())),
                           json.loads(args.index.read_text())), allow_nan=False))
