"""Anchor natural variation to uninterrupted native sessions, never selected takes."""
from itertools import combinations, product
from math import isfinite, log
from statistics import mean

FLOORS = (1., log(1.15), .15)
CEILINGS = (3., log(1.5), .40)
OUTLIERS = (6., log(2.), .65)


def band_power(path, expected, pair):
    import numpy as np
    import wave
    with wave.open(str(path)) as f:
        if f.getparams()[:4] != (2, 3, 48000, 384000):
            raise ValueError('Unexpected PCM format')
        pcm = f.readframes(384000)
    if not pair['same_json'](pair['analyze_pcm'](pcm)[0], expected):
        raise ValueError('Changed variation render')
    raw = np.frombuffer(pcm, dtype=np.uint8).reshape(80, 4800, 2, 3).astype(np.int32)
    signed = (raw[..., 0] | raw[..., 1] << 8 | raw[..., 2] << 16) << 8
    windowed = signed * np.hanning(4800)[None, :, None]
    power = (abs(np.fft.rfft(windowed, axis=1)) ** 2).sum(axis=(0, 2))
    bands = np.add.reduceat(power, [0, 5, 10, 20, 40, 80, 160, 320, 640, 1280])
    return (bands / bands.sum()).tolist()


def distance(a, b):
    return (abs(a[0] - b[0]), abs(a[1] - b[1]),
            sum(abs(x-y) for x, y in zip(a[2], b[2])) / 2)


def average(pairs):
    return tuple(map(mean, zip(*(distance(a, b) for a, b in pairs))))


def evaluate(before, after, independent, bands, pair):
    if [len(g) for g in (before, after, independent)] != [5, 5, 2] or len(bands) != 12:
        raise ValueError('Expected five renders per side and a separate pair')
    points, seen = [], {}
    for m, vector in zip(before + after + independent, bands):
        if (type(vector) is not list or len(vector) != 10
                or not all(type(v) in (int, float) and isfinite(v) and 0 <= v <= 1 for v in vector)
                or abs(sum(vector)-1) > 1e-9
                or not pair['same_json'](seen.setdefault(m['pcm'], [m, vector]), [m, vector])):
            raise ValueError('Invalid or inconsistent octave powers')
        if (not all(type(m[k]) in (int, float) and isfinite(m[k]) for k in ('rms','centroid','peak_dbfs'))
                or not m['rms'] <= m['peak_dbfs'] < 0 or not 0 < m['centroid'] <= 24000
                or pair['near_silent'](m)):
            raise ValueError('Invalid or quiet variation render')
        points.append((m['rms'], log(m['centroid']), vector))
    first, second = points[:5], points[5:10]
    within = average([*combinations(first, 2), *combinations(second, 2)])
    limits = [min(hi, max(lo, 2*d)) for lo, hi, d in zip(FLOORS, CEILINGS, within)]
    across = average(product(first, second))
    individuals = [average((p, q) for j, q in enumerate(points[:10]) if j != i)
                   for i, p in enumerate(points)]
    errors = []
    for label, values in zip(('reopen', 'candidate', 'candidate_reopened'), [across, *individuals[10:]]):
        if any(v > limit for v, limit in zip(values, limits)):
            errors.append(label)
    for i, values in enumerate(individuals):
        if any(v > limit for v, limit in zip(values, OUTLIERS)):
            errors.append(f'outlier_{i+1}')
    return dict(within=within, limits=limits, across=across, individuals=individuals, failures=errors)


def review(candidate, calibration, original, pair, used_runs):
    """Recompute the verdict from all twelve measurements. No pair alone can pass."""
    import re
    ordered = []
    for record, count in ((calibration, 10), (candidate, 2)):
        if (not original or any(record.get(k) != original[k] for k in ('revision', 'sound', 'preset'))
                or not all(record.get(k) is True for k in ('session_logs_checked', 'native_match'))):
            raise ValueError('Unverified native variation identity')
        info = record.get('variation')
        if (type(info) is not dict or set(info) != {'runs','bands','original_checks','sustained'}
                or info['sustained'] is not (original.get('failed_audio_checks') == ['near_silent_output'])
                or type(info['runs']) is not list or len(info['runs']) != count
                or type(info['bands']) is not list or len(info['bands']) != count
                or info['original_checks'] != pair['differences'](record['first'], record['reopened'])):
            raise ValueError('Incomplete variation record')
        for run in info['runs']:
            if type(run) is not str or not re.fullmatch('export-[a-f0-9]{16}', run) or run in used_runs:
                raise ValueError('Missing or reused export run')
            used_runs.add(run)
        if info['sustained']:
            receipts = record.get('held_midi')
            if type(receipts) is not list or len(receipts) != 2:
                raise ValueError('Missing sustained MIDI readbacks')
            for receipt in receipts:
                if type(receipt) is not dict or set(receipt) != set(pair['MIDI_RECEIPT_FIELDS']):
                    raise ValueError('Incomplete sustained MIDI')
                pair['check_phrase'](receipt, sustained=True)
        elif 'held_midi' in record:
            raise ValueError('Unexpected sustained MIDI')
        bands = info['bands']
        if count == 10:
            ordered.extend([bands[0], *bands[2:6], bands[1], *bands[6:]])
        else:
            ordered.extend(bands)
    session = calibration['repeat_sessions']
    result = evaluate([calibration['first'], *session['before']],
                      [calibration['reopened'], *session['after']],
                      [candidate['first'], candidate['reopened']], ordered, pair)
    if result['failures']:
        raise ValueError('Variation outside declared limits: ' + ', '.join(result['failures']))
    return result


def assemble(calibration, independent, coverage):
    """Admit only a complete new series plus an independent candidate pair."""
    import runpy
    from pathlib import Path
    scripts = Path(__file__).parent
    pair = runpy.run_path(str(scripts / 'check-alchemy-factory-pair.py'))
    name = independent['preset']
    if ('repeat_sessions' in independent or 'repeat_sessions' not in calibration
            or name != calibration['preset']):
        raise ValueError('Expected calibration first and independent candidate second')
    rows = []
    for raw in (calibration, independent):
        row = dict(raw)
        if (row.pop('diagnostic', None) != 'variation_input' or row.pop('factory_qualified', None) is not False
                or row.get('failed_audio_checks') != pair['differences'](row['first'], row['reopened'])
                or 'variation' not in row):
            raise ValueError('Missing original pair verdict or unrecognized input')
        row.pop('peak_context', None)
        row.pop('controls_blocked', None)  # Admission still requires both Controls copies and views.
        row['failed_audio_checks'] = []
        rows.append(row)
    report, candidate = rows
    report.update(diagnostic='repeat_sessions', factory_qualified=False)
    coverage['current_records']({name: candidate})
    coverage['check_repeat_evidence']({name: candidate}, {name: report})
    return dict(candidate=candidate, repeats=report)


if __name__ == '__main__':
    import argparse
    import json
    import runpy
    from pathlib import Path
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('calibration', type=Path)
    cli.add_argument('independent', type=Path)
    args = cli.parse_args()
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    inputs = [json.loads(f.read_text(), object_pairs_hook=coverage['unique_fields'])
              for f in (args.calibration, args.independent)]
    print(json.dumps(assemble(*inputs, coverage), allow_nan=False, sort_keys=True))
