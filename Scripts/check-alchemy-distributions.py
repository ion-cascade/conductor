"""Four independent cycles for the four pinned failures, without take selection."""
from functools import lru_cache
from itertools import combinations
import json
from math import dist, isfinite, log, sqrt
from pathlib import Path
from random import Random
import re
import runpy
from statistics import mean, stdev

HERE = Path(__file__).resolve().parent
FLOORS = (1., log(1.15), .15)
CAPS = (3., log(1.5), .40)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def features(row, pair):
    """Return all observations ordered by session. Each retains its own spectrum."""
    session, info = row['repeat_sessions'], row['variation']
    bands = info['bands']
    require(len(bands) == 10 and len(session['before']) == len(session['after']) == 4,
            'Incomplete performance set')
    points = []
    for m, vector in zip([row['first'], row['reopened'], *session['before'], *session['after']], bands):
        require(set(m) == {'pcm', 'peak_dbfs', 'rms', 'peak', 'centroid', 'silent_frames'}
                and re.fullmatch('[a-f0-9]{64}', m['pcm'])
                and all(type(m[k]) in (int, float) and isfinite(m[k])
                        for k in ('peak_dbfs', 'rms', 'peak', 'centroid'))
                and m['rms'] <= m['peak_dbfs'] < 0 and 0 < m['centroid'] <= 24000
                and 0 <= m['peak'] <= 24000 and m['peak'] % 10 == 0
                and not pair['near_silent'](m), 'Quiet or invalid performance')
        require(type(vector) is list and len(vector) == 10
                and all(type(v) in (int, float) and 0 <= v <= 1 for v in vector)
                and abs(sum(vector)-1) <= 1e-9, 'Invalid spectrum')
        points.append((m['rms'], log(m['centroid']), *vector))
    return [points[0], *points[2:6]], [points[1], *points[6:]]


def limits(calibration):
    errors = [3 * sqrt(.2) * stdev(col) for col in zip(*calibration)]
    return tuple(max(lo, min(hi, v)) for lo, hi, v in
                 zip(FLOORS, CAPS, [*errors[:2], sum(errors[2:])/2]))


@lru_cache(maxsize=1)
def permutations():
    rng = Random(120)
    return [rng.sample(range(20), 10) for _ in range(999)]


def energy_rejected(a, b):
    scaled = [[v / CAPS[min(i, 2)] for i, v in enumerate(row)] for row in a + b]
    matrix = [[dist(x, y) for y in scaled] for x in scaled]
    totals = list(map(sum, matrix))

    def score(group):
        # With equal sizes, energy is an increasing affine function of cross-distance.
        return sum(totals[i] - sum(matrix[i][j] for j in group) for i in group)
    observed = score(range(10))
    return all(observed > score(group) + 1e-10 for group in permutations())


def failure(a, b, bounds):
    require(len(a) == len(b) == 10, 'Expected ten performances per group')
    delta = [abs(mean(x)-mean(y)) for x, y in zip(zip(*a), zip(*b))]
    for field, v, cap in zip(('level', 'centroid', 'bands'), [*delta[:2], sum(delta[2:])/2], bounds):
        if v > cap:
            return field
    if energy_rejected(a, b):
        return 'distribution'
    return None


def test_groups(groups, bounds):
    return {(i, j): problem for i, j in combinations(range(4), 2)
            if (problem := failure(groups[i], groups[j], bounds))}


def decision(groups, wrong):
    require(len(groups) == 4 and len(wrong) == 3, 'Missing positive or negative group')
    bounds = limits(groups[0] + groups[1])
    errors = test_groups(groups, bounds)
    require(not errors, 'Distribution mismatch ' + str(errors))
    substitutions = dict(wrong)
    substitutions['attenuated'] = [(r[0]-6, *r[1:]) for r in groups[3]]
    refused = {}
    for name, rows in substitutions.items():
        reasons = test_groups([*groups[:3], rows], bounds)
        require(reasons, 'Failed to reject ' + name)
        refused[name] = sorted(set(reasons.values()))
    return dict(limits=bounds, refused=refused)


def review(candidate, report, original, pair, used_runs, used_exports, coverage, series):
    coverage['reject_reused_variation_inputs']([])  # Authenticate the diagnostic archive.
    archive = coverage['DOCS'] / 'alchemy-variation-failures.jsonl'
    previous = {r['revision']: r for r, _ in map(json.loads, archive.read_text().splitlines())}
    revision = candidate['revision']
    require(revision in previous and original, 'Not a distribution revision')
    first = dict(report)
    rest = first.pop('distribution')
    require(type(rest) is list and len(rest) == 3, 'Expected four fresh loads')
    cycles = [first, *rest]
    expected = dict(cycles[-1])
    for field in ('diagnostic', 'factory_qualified', 'repeat_sessions'):
        expected.pop(field)
    require(pair['same_json'](candidate, expected), 'Candidate differs from final cycle')
    coverage['reject_reused_variation_inputs'](cycles)
    measurements, seen = [], {}
    for i, row in enumerate(cycles):
        require(set(row) == set(first)
                and all(row[k] == original[k] for k in ('revision','sound','preset'))
                and row['native_match'] is True and row['session_logs_checked'] is True
                and row['failed_audio_checks'] == [] and row['factory_qualified'] is False
                and row['diagnostic'] == 'repeat_sessions', 'Unverified distribution cycle')
        coverage['check_controls_views'](row, pair)
        if revision in coverage['three_note_revisions']():
            coverage['validate_original_midi'](row, pair)
        copies = row['native_exports']
        require(type(copies) is list and len(copies) == 2 and copies[0] != copies[1]
                and all(re.fullmatch('[a-f0-9]{64}', d) for d in copies), 'Invalid native copies')
        if i in (1, 2):
            require(not used_exports.intersection(copies), 'Reused distribution copy')
            used_exports.update(copies)
        info = row['variation']
        sustained = original.get('failed_audio_checks') == ['near_silent_output']
        require(set(info) == {'bands','runs','sustained','original_checks'}
                and info['sustained'] is sustained and ('held_midi' in row) == sustained
                and info['original_checks'] == pair['differences'](row['first'], row['reopened'])
                and type(info['runs']) is list and len(info['runs']) == 10, 'Invalid cycle evidence')
        if sustained:
            require(len(row['held_midi']) == 2, 'Missing held note')
            for receipt in row['held_midi']:
                require(set(receipt) == set(pair['MIDI_RECEIPT_FIELDS']), 'Invalid held note')
                pair['check_phrase'](receipt, sustained=True)
        for run in info['runs']:
            require(re.fullmatch('export-[a-f0-9]{16}', run) and run not in used_runs, 'Reused run')
            used_runs.add(run)
        measurements.append(features(row, pair))
        s = row['repeat_sessions']
        for m, v in zip([row['first'], row['reopened'], *s['before'], *s['after']], info['bands']):
            require(pair['same_json'](seen.setdefault(m['pcm'], [m, v]), [m, v]), 'Inconsistent PCM')
        for key, anchors in [('comparisons', None), ('including_anchors', (row['first'], row['reopened']))]:
            actual = series['all_comparisons'](s['before'], s['after'], anchors=anchors)
            require(pair['same_json'](actual, s[key]), 'Changed cycle comparisons')
    groups = [measurements[i][side] + measurements[i+1][side] for i in (0,2) for side in (0,1)]
    wrong = {row['preset']: sum(features(row, pair), []) for key, row in previous.items() if key != revision}
    return decision(groups, wrong)


def assemble(rows):
    coverage = runpy.run_path(str(HERE/'check-alchemy-coverage.py'))
    pair = runpy.run_path(str(HERE/'check-alchemy-factory-pair.py'))
    require(len(rows) == 4, 'Expected four cycles')
    cycles = []
    for raw in rows:
        row = dict(raw)
        require(row.get('diagnostic') == 'variation_input' and row.get('factory_qualified') is False
                and row.get('failed_audio_checks') == pair['differences'](row['first'],row['reopened'])
                == row['variation']['original_checks'], 'Invalid cycle input')
        row.pop('peak_context', None)
        row.pop('controls_blocked', None)
        row.update(diagnostic='repeat_sessions', failed_audio_checks=[])
        cycles.append(row)
    candidate = dict(cycles[-1])
    for key in ('diagnostic','factory_qualified','repeat_sessions'):
        candidate.pop(key)
    report = dict(cycles[0], distribution=cycles[1:])
    name = candidate['preset']
    coverage['current_records']({name: candidate})
    coverage['check_repeat_evidence']({name: candidate}, {name: report})
    return dict(candidate=candidate, repeats=report)


if __name__ == '__main__':
    import sys
    print(json.dumps(assemble([json.loads(Path(p).read_text()) for p in sys.argv[1:]]),
                     sort_keys=True, allow_nan=False))
