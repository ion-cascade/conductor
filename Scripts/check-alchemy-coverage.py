"""Render factory qualification from installed names, pinned revisions and native evidence."""
import argparse
import hashlib
import json
import math
import runpy
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'Sources/LogicProMCP/Instruments'
DOCS = ROOT / 'docs/conductor'
PAGE = DOCS / 'alchemy-factory.md'
QUAL = 'alchemy-qualification.md'
RESULTS = 'alchemy-reopened.md'
ISSUE = 'https://github.com/ion-cascade/conductor/issues/'
MORPH = QUAL + '#morph-preset-markers'
CROSSFADE = QUAL + '#factory-loop-crossfades'
REFUSED = {
    'Arp Psychedelic Chord': ('alchemy-controls-recall.md#arp-psychedelic-chord', 'Not rendered'),
    'Contemporary Villain': (CROSSFADE, 'Solo'),
    'Endless Strummer': ('alchemy-controls-recall.md#endless-strummer', 'Not rendered'),
    'Girls Choir-Staccato-Da': (CROSSFADE, 'Solo'),
    'Girls Choir-Staccato-Ee': (CROSSFADE, 'Solo'),
    'Girls Choir-Staccato-Pa': (CROSSFADE, 'Solo'),
    'Nitrogen Port': (CROSSFADE, 'Failed'),
    'Old Vinyl Piano Mallet': (MORPH, 'Exact'),
    'Organic Android': (CROSSFADE, 'Failed'),
    'Pebble Snare': (CROSSFADE, 'Solo'),
    'Rock Kicks': (CROSSFADE, 'Solo'),
    'Scanners': (CROSSFADE, 'Solo'),
    'Sequential Acoustic Morphs': (MORPH, 'Exact'),
    'Sequential Acoustics': (CROSSFADE, 'Exact'),
    'Space Pan Flute': (CROSSFADE, 'Solo'),
    'Streaming Strummer': (CROSSFADE, 'Exact'),
    'Ta Ta Arps': (CROSSFADE, 'Exact'),
    'The Sad Choir': ('alchemy-controls-recall.md#the-sad-choir', 'Not rendered'),
    'Those Insects': (CROSSFADE, 'Solo'),
    'Traveller In Time': (CROSSFADE, 'Solo'),
    'Vocal Percussion': (CROSSFADE, 'Failed'),
}


def conversion_rows():
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    aliases = dict(re.findall(r'static let (\w+) = "([0-9a-f]{64})"', source))
    block = source.split('static let legacyCrossfadeRows: [String: String] = [', 1)[1].split('    ]', 1)[0]
    entries = {}
    for row in block.strip().splitlines():
        match = re.fullmatch(r'\s*(\w+): "([0-9a-f]{64})",', row)
        if not match or match[1] not in aliases or aliases[match[1]] in entries:
            raise ValueError('Invalid crossfade conversion table')
        entries[aliases[match[1]]] = match[2]
    return entries


def check_crossfades(data, expected):
    rows = [line for line in data.splitlines() if line.startswith(b'ZnLoopXE = ')]
    if not rows or hashlib.sha256(b'\n'.join(rows)).hexdigest() != expected:
        raise ValueError('Changed crossfade rows')
    if not all(re.fullmatch(rb'ZnLoopXE = [0-9]{1,3}', line) for line in rows):
        raise ValueError('Invalid legacy crossfade values')
    values = [int(line.split(b' = ')[1]) for line in rows]
    if not all(0 <= v <= 255 for v in values) or max(values) <= 1:
        raise ValueError('Invalid legacy crossfade values')


def installed():
    conversions = conversion_rows()
    for category, bundle in [('Factory', Path.home() / 'Music/Logic Pro Library.bundle'),
                             ('Bundled', Path('/Applications/Logic Pro.app/Contents/Resources/Library.bundle'))]:
        folder = bundle / 'Plug-In Settings/Alchemy'
        for path in sorted(folder.rglob('*.acp')):
            if path.resolve() != path or not path.is_file() or path.stat().st_size > 8 * 1024 * 1024:
                raise ValueError('Unexpected library path')
            data = path.read_bytes()
            version = re.findall(rb'^Version = (\d+)\s*$', data, re.M)
            mode = re.findall(rb'^MorAll = (\d+)\s*$', data, re.M)
            if len(mode) != 1 or len(version) != 1:
                raise ValueError('Ambiguous preset header')
            group = path.parent.name if category == 'Factory' else category
            if path.relative_to(folder).as_posix() != relative(group, path.stem):
                raise ValueError('Unexpected factory folder')
            digest = hashlib.sha256(data).hexdigest()
            if digest in conversions:
                check_crossfades(data, conversions.pop(digest))
            yield group, path.stem, version[0].decode(), mode[0].decode(), digest
    if conversions:
        raise ValueError('Missing installed crossfade revision')


def relative(group, name):
    return ('' if group == 'Bundled' else 'z_Legacy/' + group + '/') + name + '.acp'


def from_page(page):
    group = None
    for line in page.splitlines():
        if line.startswith('## '):
            group = line[3:]
        if line.startswith('| `'):
            label, _ = line[2:-2].split(' | ')
            name, version, mode = re.fullmatch(r'`(.+)` · v(\d+) · M([0-5])', label).groups()
            yield group, name, version, mode, None


def evidence(text):
    if text.count('<!-- results -->') != 1:
        raise ValueError('Expected one recall table collection')
    section = text.split('<!-- results -->', 1)[1]
    current = None
    headings = set()
    matches = {}
    for line in section.splitlines():
        if line.startswith('## '):
            current = line[3:]
            if current in headings:
                raise ValueError('Duplicate bank: ' + current)
            headings.add(current)
        if not line.startswith('| **'):
            continue
        row = re.fullmatch(
            r'\| \*\*(.+?)\*\* · (.+?), v(\d+) — (.+) <!-- audio ([^|]+) --> \|', line)
        if not row:
            raise ValueError('Malformed result: ' + line)
        label, bank, version, detail, audio = row.groups()
        if bank != current:
            raise ValueError('Wrong result section: ' + bank)
        name = re.sub(r'^\[(.+)\]\(alchemy-qualification\.md#[^)]+\)$', r'\1', label)
        legacy = re.fullmatch(r'\[(.+)\]\(alchemy-legacy-recall\.md#version-(162|163)\)', label)
        if legacy:
            name, linked_version = legacy.groups()
            if linked_version != version:
                raise ValueError('Wrong legacy version link: ' + name)
        if name in matches or name in REFUSED:
            raise ValueError('Duplicate or refused match: ' + name)
        if audio not in {'Solo passed', 'Mix passed', 'Retest passed', 'Failed'}:
            raise ValueError('Record the audio outcome for ' + name)
        if audio == 'Failed' and 'failed' not in detail.lower():
            raise ValueError('Describe the failed comparison for ' + name)
        matches[name] = (bank, version, audio)
    if headings != {bank for bank, _, _ in matches.values()}:
        raise ValueError('Empty results category')
    return matches


def reference_tables():
    revisions = dict(re.findall(r'"([0-9a-f]{64})": "([0-9a-f]{64})"',
                                 (SOURCE / 'AlchemyInstalledRevisions.swift').read_text()))
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    pin_source = source.split('static let measuredSounds:', 1)[1].split('    ]', 1)[0]
    for alias, value in re.findall(r'static let (\w+) = "([0-9a-f]{64})"', source):
        pin_source = pin_source.replace('        ' + alias + ':', f'        "{value}":')
    sounds = dict(re.findall(r'"([0-9a-f]{64})":\s*"([0-9a-f]{64})"', pin_source))
    return revisions, sounds


def crossfade_losses():
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    block = source.split('static let crossfadeLoss = [', 1)[1].split('    ]', 1)[0]
    pairs = re.findall(r'"([0-9a-f]{64})":\s*"([0-9a-f]{64})"', block)
    if len(pairs) != len(dict(pairs)) or len(pairs) != len(set(dict(pairs).values())):
        raise ValueError('Ambiguous crossfade evidence')
    return dict(pairs)


def controls_recall_sounds():
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    block = source.split('static func controlsRecallSound(revision:', 1)[1].split('return crossfadeLoss[revision]', 1)[0]
    revisions = re.findall(r'"([0-9a-f]{64})"', block)
    losses = crossfade_losses()
    if not revisions or len(revisions) != len(set(revisions)) or not set(revisions) <= losses.keys():
        raise ValueError('Unknown Controls recall revision')
    return {key: losses[key] for key in revisions}


# These 65 measurements predate the complete session report format. Keep
# their original revision, sound, result and Git provenance fixed. New
# results must come from the pair checker, never from a Markdown label.
RECORDS = DOCS / 'alchemy-factory-evidence.jsonl'
CARRIED = DOCS / 'alchemy-factory-carried.jsonl'
CARRIED_SHA256 = '81c2f29e796012b499f42b1dfc9cbb238738ab07f5bf9d6fa2088825ceb25539'


def encode_records(records):
    return ''.join(json.dumps(row, sort_keys=True, separators=(',', ':'), allow_nan=False) + '\n'
                   for row in sorted(records, key=lambda r: r['preset']))


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError('Duplicate field in factory evidence')
    return fields


def load_records(text, additions=()):
    records = {}
    for line in [*text.splitlines(), *additions]:
        row = json.loads(line, object_pairs_hook=unique_fields)
        if not isinstance(row, dict) or not isinstance(row.get('preset'), str) or not row['preset']:
            raise ValueError('Missing preset in factory evidence')
        name = row['preset']
        if 'diagnostic' in row or 'factory_qualified' in row:
            raise ValueError('Diagnostic cannot replace factory evidence for ' + name)
        if name in records:
            raise ValueError('Duplicate factory evidence for ' + name)
        row.pop('peak_context', None)  # Optional diagnostic, never a pass criterion.
        records[name] = row
    return records


# Keep the 1.18 Mac sessions immutable. Historical diagnostics continue to
# address that exact archive, even after a reviewed replacement is accepted.
BASELINE_SHA256 = '0d37c4296e5ea163c860186e23ddd9550634e44436c159ed4f536b293761d281'
RECHECKS = DOCS / 'alchemy-factory-rechecks.jsonl'


def excluded_exports():
    """Keep experiments out of rechecks even if only the opening pair is supplied."""
    raw = (DOCS / 'alchemy-excluded-exports.jsonl').read_bytes().replace(b'\r\n', b'\n')
    if hashlib.sha256(raw).hexdigest() != '14bbdaa292a5c8ee6448147cca22b1cc3c11cbb2e0a6e52ca68fde8c625676b5':
        raise ValueError('Changed diagnostic export inventory')
    rows = [json.loads(line, object_pairs_hook=unique_fields) for line in raw.splitlines()]
    return {digest for row in rows for digest in row['native_exports']}


def three_note_revisions():
    """Derive the fixture from the original revision, never from the new render."""
    data = HISTORICAL_AUDIO.read_bytes().replace(b'\r\n', b'\n')
    if hashlib.sha256(data).hexdigest() != HISTORICAL_AUDIO_SHA256:
        raise ValueError('Changed historical audio measurements')
    return {row['revision'] for row in load_records(data.decode()).values()
            if row['midi_pitches'] == [48, 52, 55]}


def validate_original_midi(record, pair):
    receipts = record.get('original_midi')
    if not isinstance(receipts, list) or len(receipts) != 2:
        raise ValueError('Expected both original MIDI readbacks for ' + record['preset'])
    for receipt in receipts:
        if not isinstance(receipt, dict) or set(receipt) != set(pair['MIDI_RECEIPT_FIELDS']):
            raise ValueError('Incomplete original MIDI evidence')
        pair['check_phrase'](receipt, three_notes=True)


def check_controls_views(record, pair):
    if record['revision'] in pair['CONTROLS_RECHECKS']:
        if record.get('controls_views') != ['controls'] * 12:
            raise ValueError('Expected Controls before and after all six Alchemy operations')
    elif 'controls_views' in record:
        raise ValueError('Unexpected Controls recheck evidence')


def current_records(rechecks):
    baseline = load_records(RECORDS.read_text())
    if hashlib.sha256(encode_records(baseline.values()).encode()).hexdigest() != BASELINE_SHA256:
        raise ValueError('Changed 1.18 factory sessions')
    carried = load_records(CARRIED.read_text())
    used = {digest for row in baseline.values() for digest in row['native_exports']}
    # A diagnostic can be reduced to the measured schema by a downstream
    # exporter. Its native copies still belong to the original experiment.
    if rechecks:
        three = three_note_revisions()
        pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
        used.update(excluded_exports())
        used.update(d for row in historical_diagnostics().values() for d in row['native_exports'])
    for name, new in rechecks.items():
        old = baseline.get(name, carried.get(name))
        if not old or not (old.get('failed_audio_checks') or old.get('outcome') == 'Failed'):
            raise ValueError('Expected a previously failed factory pair for ' + name)
        if any(new.get(key) != old[key] for key in ('preset', 'revision', 'sound')):
            raise ValueError('Changed recheck identity for ' + name)
        if new.get('failed_audio_checks') != []:
            raise ValueError('Unresolved factory recheck for ' + name)
        copies = new.get('native_exports')
        if (not isinstance(copies, list) or len(copies) != 2
                or not all(isinstance(d, str) and re.fullmatch('[a-f0-9]{64}', d) for d in copies)
                or copies[0] == copies[1] or used.intersection(copies)):
            raise ValueError('Expected fresh native exports for ' + name)
        check_controls_views(new, pair)
        if new['revision'] in three:
            validate_original_midi(new, pair)
        elif 'original_midi' in new:
            raise ValueError('Unexpected three-note evidence for ' + name)
        used.update(copies)
        # render/check_records checks both measurements, session evidence,
        # unique copies, and agreement with the separately reviewed verdict.
    return {**baseline, **rechecks}


def reviewed_rechecks(additions=()):
    return load_records(RECHECKS.read_text() if RECHECKS.exists() else '', additions)


def load_repeat_reports(text):
    reports = {}
    for line in text.splitlines():
        row = json.loads(line, object_pairs_hook=unique_fields)
        name = row.get('preset') if isinstance(row, dict) else None
        if not isinstance(name, str) or not name or name in reports:
            raise ValueError('Missing or duplicate repeat evidence')
        reports[name] = row
    return reports


def reject_reused_variation_inputs(rows):
    """Keep rejected audio runs and native copies out of future promotions."""
    raw = (DOCS / 'alchemy-variation-failures.jsonl').read_bytes().replace(b'\r\n', b'\n')
    if hashlib.sha256(raw).hexdigest() != '9b611f2938bb2cd92543a410fac759d88c3b6a187033d95369c2db6ad2d1acbd':
        raise ValueError('Changed failed variation evidence')
    excluded = set()
    for line in raw.splitlines():
        for record in json.loads(line, object_pairs_hook=unique_fields):
            excluded.update(record['native_exports'])
            excluded.update(record['variation']['runs'])
    for row in rows:
        if (excluded.intersection(row['native_exports'])
                or excluded.intersection(row.get('variation', {}).get('runs', []))):
            raise ValueError('Reused failed variation input for ' + row['preset'])


def check_repeat_evidence(rechecks, reports):
    """A passing fresh pair cannot override an unstable ten-render sequence."""
    if set(reports) != set(rechecks):
        raise ValueError('Expected one repeat report for every candidate pair')
    if not rechecks:
        return
    series = runpy.run_path(str(Path(__file__).with_name('check-alchemy-render-series.py')))
    pair = series['pair']
    used = excluded_exports()
    for row in [*current_records({}).values(), *historical_diagnostics().values(), *rechecks.values()]:
        used.update(row['native_exports'])
    used_runs = set()
    variation = runpy.run_path(str(Path(__file__).with_name('check-alchemy-variation.py')))
    originals = runpy.run_path(str(Path(__file__).with_name('check-alchemy-restricted-audio.py')))['restricted']()
    for name, candidate in rechecks.items():
        report = reports[name]
        if (any(report.get(key) != candidate[key] for key in ('preset', 'revision', 'sound'))
                or report.get('native_match') is not True or report.get('session_logs_checked') is not True
                or report.get('factory_qualified') is not False or report.get('diagnostic') != 'repeat_sessions'
                or report.get('failed_audio_checks') != [] or report.get('controls_blocked', False) is not False):
            raise ValueError('Unverified repeat evidence for ' + name)
        check_controls_views(report, pair)
        if candidate['revision'] in three_note_revisions():
            validate_original_midi(report, pair)
        elif 'original_midi' in report:
            raise ValueError('Unexpected original MIDI override for ' + name)
        exports = report.get('native_exports')
        if (type(exports) is not list or len(exports) != 2
                or not all(type(x) is str and re.fullmatch('[a-f0-9]{64}', x) for x in exports)
                or exports[0] == exports[1] or used.intersection(exports)):
            raise ValueError('Repeat exports must be independent for ' + name)
        used.update(exports)
        session = report.get('repeat_sessions')
        if not isinstance(session, dict) or any(type(session.get(k)) is not list or len(session[k]) != 4
                                                for k in ('before', 'after')):
            raise ValueError('Expected four additional renders per side for ' + name)
        before = [report.get('first'), *session['before']]
        after = [report.get('reopened'), *session['after']]
        seen = {}
        for m in before + after:
            if (type(m) is not dict or set(m) != {'pcm', 'peak_dbfs', 'rms', 'peak', 'centroid', 'silent_frames'}
                    or type(m['pcm']) is not str or not re.fullmatch('[a-f0-9]{64}', m['pcm'])
                    or not all(type(m[k]) in (int, float) and math.isfinite(m[k])
                               for k in ('peak_dbfs', 'rms', 'peak', 'centroid'))
                    or not m['rms'] <= m['peak_dbfs'] < 0 or not 0 < m['centroid'] <= 24000
                    or not 0 <= m['peak'] <= 24000 or m['peak'] % 10 or pair['near_silent'](m)
                    or seen.setdefault(m['pcm'], m) != m):
                raise ValueError('Invalid or near-silent repeat render for ' + name)
        checks = series['all_comparisons'](before, after)
        revised = 'variation' in candidate or 'variation' in report
        if 'distribution' in report:
            if not revised:
                raise ValueError('Missing distribution inputs')
            audit = runpy.run_path(str(Path(__file__).with_name('check-alchemy-distributions.py')))
            audit['review'](candidate, report, originals.get(candidate['revision']), pair,
                            used_runs, used, globals(), series)
        elif revised:
            variation['review'](candidate, report, originals.get(candidate['revision']), pair, used_runs)
        elif 'held_midi' in report:
            raise ValueError('Unexpected sustained evidence')
        if ((not revised and any(item['checks'] for group in checks.values() for item in group))
                or not series['same'](session.get('including_anchors'), checks)
                or not series['same'](session.get('comparisons'), series['all_comparisons'](before[1:], after[1:]))):
            raise ValueError('Failed or incomplete repeat comparisons for ' + name)
    reject_reused_variation_inputs([*rechecks.values(), *reports.values()])


def check_records(records, expected):
    carried = load_records(CARRIED.read_text())
    if hashlib.sha256(encode_records(carried.values()).encode()).hexdigest() != CARRIED_SHA256:
        raise ValueError('Changed historical factory evidence')
    # A new measured pair can supersede a carried result without erasing it.
    if any('carried_from' in row for row in records.values()):
        raise ValueError('New factory evidence requires a measured pair')
    revised = {name: r for name, r in records.items() if 'variation' in r}
    if revised:
        # A direct render() call must also bind these overrides to their calibration sessions.
        repeat_file = DOCS / 'alchemy-factory-repeats.jsonl'
        reports = load_repeat_reports(repeat_file.read_text() if repeat_file.exists() else '')
        check_repeat_evidence(revised, {n: reports[n] for n in revised if n in reports})
    combined = {**carried, **records}
    if combined.keys() != expected.keys():
        missing = ', '.join(sorted(combined.keys() ^ expected.keys()))
        raise ValueError('Missing or unexpected factory evidence: ' + missing)
    pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
    used_exports = set()
    for name, (revision, sound, outcome, controls) in expected.items():
        record = combined[name]
        if record.get('preset') != name or record.get('revision') != revision or record.get('sound') != sound:
            raise ValueError('Factory evidence identity mismatch for ' + name)
        if 'carried_from' in record:
            if controls or record['outcome'] != outcome:
                raise ValueError('Changed historical result for ' + name)
            continue
        fields = set(record)
        if name in revised:
            fields.discard('held_midi')
            fields.remove('variation')
        if 'controls_views' in fields:
            check_controls_views(record, pair)
            fields.remove('controls_views')
        if 'original_midi' in fields:
            if revision not in three_note_revisions():
                raise ValueError('Unexpected three-note evidence for ' + name)
            validate_original_midi(record, pair)
            fields.remove('original_midi')
        if (fields != {'preset', 'revision', 'sound', 'native_match', 'session_logs_checked',
                            'first', 'reopened', 'failed_audio_checks', 'native_exports'}
                or record['native_match'] is not True or record['session_logs_checked'] is not True):
            raise ValueError('Incomplete factory session for ' + name)
        copies = record['native_exports']
        if (not isinstance(copies, list) or len(copies) != 2
                or not all(isinstance(d, str) and re.fullmatch('[a-f0-9]{64}', d) for d in copies)
                or copies[0] == copies[1] or used_exports.intersection(copies)):
            raise ValueError('Missing or reused native exports for ' + name)
        used_exports.update(copies)
        first, second = record['first'], record['reopened']
        for m in (first, second):
            if (not isinstance(m, dict) or set(m) != {'pcm', 'peak_dbfs', 'rms', 'peak', 'centroid', 'silent_frames'}
                    or not isinstance(m['pcm'], str) or not re.fullmatch('[a-f0-9]{64}', m['pcm'])
                    or not all(type(m[k]) in (int, float) and math.isfinite(m[k])
                               for k in ('peak_dbfs', 'rms', 'peak', 'centroid'))
                    or not m['rms'] <= m['peak_dbfs'] < 0
                    or not 0 <= m['peak'] <= 24000 or m['peak'] % 10 or not 0 < m['centroid'] <= 24000):
                raise ValueError('Invalid factory metrics for ' + name)
        if first['pcm'] == second['pcm'] and first != second:
            raise ValueError('Conflicting metrics for identical PCM: ' + name)
        failures = [] if name in revised else pair['differences'](first, second)
        # Validate both sides even if the first bounce was already refused.
        try:
            silent = [pair['near_silent'](m) for m in (first, second)]
        except ValueError as error:
            raise ValueError('Invalid silence measurement for ' + name) from error
        if any(silent):
            failures.append('near_silent_output')
        if failures != record['failed_audio_checks']:
            raise ValueError('Factory comparison disagrees with measurements for ' + name)
        result = 'Failed' if failures else 'Solo passed'
        if controls and not failures:
            result = 'Exact' if first['pcm'] == second['pcm'] else 'Within limits'
        if result != outcome:
            raise ValueError('Factory outcome disagrees with evidence for ' + name)


def check_native_archive(records, folder):
    """Replay only measured pairs. Historical summaries have no export digests."""
    pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
    wanted = {digest for record in records.values() for digest in record['native_exports']}
    paths = {}
    for path in folder.glob('*.acp'):
        if path.is_symlink() or not path.is_file():
            continue
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if digest in wanted:
            paths[digest] = path
    for name, record in records.items():
        copies = []
        for digest in record['native_exports']:
            if digest not in paths:
                raise ValueError('Missing native export for ' + name)
            raw = paths[digest].read_bytes()
            if hashlib.sha256(raw).hexdigest() != digest:
                raise ValueError('Native export changed during audit for ' + name)
            copies.append(raw)
        try:
            pair['check_native_bytes'](*copies)
            # An intact pair from a different revision also agrees with itself.
            # Bind both copies to the sound checked against the revision table.
            for raw in copies:
                sound = pair['native_copy_bytes'](raw, allow_empty_tags=True)[2]
                if sound != record.get('sound'):
                    raise ValueError('Native sound does not match the recorded preset')
        except ValueError as error:
            raise ValueError(f'{name} — {error}') from error


def require_factory_complete(total, pending, failed_audio, changed_without_recall):
    if total != 458 or pending or failed_audio or changed_without_recall:
        raise ValueError(f'Factory qualification incomplete. {total} of 458 revisions indexed, '
                         f'{pending} pending, {failed_audio} failed audio comparisons, '
                         f'{changed_without_recall} changed without verified recall.')


def require_118_scope(statuses):
    """Pin each revision and both verdicts, including every deferred result in #73."""
    rows = ''.join(f'{key} {view} {audio}\n' for key, (view, audio) in sorted(statuses.items()))
    expected = '90aa0e2a220343edb9c6e9640b8fcf9d805e14a016c920bf39dcb5f95a025847'
    if len(statuses) != 458 or hashlib.sha256(rows.encode()).hexdigest() != expected:
        raise ValueError('Changed 1.18 factory scope. Review the individual revisions and their evidence under #82.')


HISTORICAL_AUDIO = DOCS / 'alchemy-factory-historical-audio.jsonl'
HISTORICAL_AUDIO_SHA256 = "e16354bde41efc54c94f7f4c90243a4d6791a226408e2b621f8bcc31dd917094"


def historical_diagnostics():
    """Read only the seven pinned diagnostic pairs, separate from the release ledger."""
    raw = (DOCS / 'alchemy-historical-diagnostics.jsonl').read_bytes().replace(b'\r\n', b'\n')
    if hashlib.sha256(raw).hexdigest() != '14e2f9c51c4239ed02aad3f668b960b3a8bcd6233ddb99badb7fd461f1568560':
        raise ValueError('Changed historical diagnostics')
    originals = load_records(HISTORICAL_AUDIO.read_text())
    records = {}
    for line in raw.splitlines():
        row = json.loads(line, object_pairs_hook=unique_fields)
        name = row['preset']
        old = originals.get(name)
        if (name in records or not old or row['factory_qualified'] is not False
                or any(row[k] != old[k] for k in ('revision', 'sound'))):
            raise ValueError('Unmatched historical diagnostic')
        records[name] = row
    if records.keys() != originals.keys():
        raise ValueError('Missing historical diagnostic')
    return records


def historical_failures(records):
    """Explain old failures only. Never use render diagnostics to qualify a preset."""
    data = HISTORICAL_AUDIO.read_bytes().replace(b"\r\n", b"\n")
    if hashlib.sha256(data).hexdigest() != HISTORICAL_AUDIO_SHA256:
        raise ValueError('Changed historical audio measurements')
    carried = load_records(CARRIED.read_text())
    differences = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))['differences']
    failures = {}
    for name, row in load_records(data.decode()).items():
        prior = carried.get(name, {})
        reasons = differences(row['first'], row['reopened'])
        if (prior.get('outcome') != 'Failed' or not reasons
                or any(prior.get(key) != row[key] for key in ('revision', 'sound'))):
            raise ValueError('Unmatched historical audio failure for ' + name)
        # A complete new pair takes precedence, including a later pass.
        if name not in records:
            failures[row['revision']] = ','.join(reasons)
    return failures


def swift_results(statuses, records):
    """Only emit outcomes after the full revision and evidence checks in render."""
    rows = [
        '// Generated by Scripts/check-alchemy-coverage.py --update. Do not edit by hand.',
        '// Historical Mac mini checks on Logic Pro 13.0.1, keyed by exact installed bytes.',
        'enum AlchemyFactoryChecks {',
        '    static let byRevision: [String: (editor: String, audio: String)] = [',
    ]
    for revision, (editor, audio) in sorted(statuses.items()):
        rows.append(f'        "{revision}": ("{editor}", "{audio}"),')
    # Only measured reports include the individual failed checks. Historical
    # results without those measurements must not acquire inferred reasons.
    failures = {row['revision']: ','.join(row['failed_audio_checks'])
                for row in records.values() if row['failed_audio_checks']}
    failures.update(historical_failures(records))
    rows.extend(['    ]', '', '    static let failedAudioChecks: [String: String] = ['])
    for revision, reasons in sorted(failures.items()):
        rows.append(f'        "{revision}": "{reasons}",')
    if failures:
        rows.append('    ]')
    else:
        rows[-1] += ':]'
    return '\n'.join([*rows, '}', ''])


def controls_guide():
    return (DOCS / 'alchemy-controls-recall.md').read_text()


def render(rows, results, *, require_complete=False, records=None, statuses=None):
    if records is None:
        records = current_records(reviewed_rechecks())
    expected_records = {}
    revisions, sounds = reference_tables()
    pins = set(sounds)
    loss_sounds = crossfade_losses()
    losses = set(loss_sounds)
    controls = controls_recall_sounds()
    guide = controls_guide()
    recorded = re.findall(r'^\| `([^`]+)` \| (\d+) \| `([a-f0-9]{16})` \| (Exact|Within limits) \|$', guide, re.M)
    evidence_by_name = {name: (sound, result) for name, count, sound, result in recorded if int(count) > 0}
    if len(evidence_by_name) != len(recorded) or len(recorded) != len(controls):
        raise ValueError('Missing or duplicate Controls evidence')
    if not conversion_rows().keys() <= (pins - losses) | controls.keys():
        raise ValueError('Crossfade conversion without a verified sound')
    matches = evidence(results)
    groups, seen, names, measured = {}, set(), set(), set()
    failures = 0
    for group, name, version, mode, digest in rows:
        origin = 'bundled' if group == 'Bundled' else 'factory'
        location = origin + '/' + relative(group, name)
        key = hashlib.sha256(location.encode()).hexdigest()
        if key in seen or key not in revisions or name in names or (digest and revisions[key] != digest):
            raise ValueError('Unknown, duplicate or changed preset: ' + location)
        if not re.fullmatch(r'\d+', version) or not re.fullmatch('[0-5]', mode):
            raise ValueError('Invalid version or morph mode')
        seen.add(key)
        names.add(name)
        state, audio = 'Pending', 'Pending'
        if name in matches:
            bank, expected, audio = matches[name]
            expected_records[name] = (revisions[key], sounds.get(revisions[key]), audio, False)
            if bank != group or expected != version:
                raise ValueError('Wrong bank or version: ' + name)
            if revisions[key] in pins:
                measured.add(revisions[key])
                state = 'Match'
            else:
                raise ValueError('No native fingerprint: ' + name)
            if audio == 'Failed':
                failures += 1
                audio = f'[Failed]({RESULTS}#{group.lower()})'
        elif name in REFUSED:
            if revisions[key] not in losses:
                raise ValueError('No crossfade evidence for ' + name)
            losses.remove(revisions[key])
            link, audio = REFUSED[name]
            state = f'[Changed]({link})'
            if audio == 'Failed':
                audio = f'[Failed]({link})'
            expected_records[name] = (revisions[key], loss_sounds[revisions[key]], 'Failed', True)
            if revisions[key] in controls:
                evidence_sound, verdict = evidence_by_name.pop(name, (None, None))
                expected_records[name] = (revisions[key], controls[revisions[key]], verdict, True)
                if evidence_sound != controls[revisions[key]][:16]:
                    raise ValueError('Wrong Controls evidence for ' + name)
                audio += ' · [Controls passed](alchemy-controls-recall.md)'
            elif name in records:
                reason = {'rms': 'level', 'peak': 'dominant frequency', 'centroid': 'spectral centroid',
                          'near_silent_output': 'near silence'}
                checks = records[name].get('failed_audio_checks')
                if not isinstance(checks, list) or not all(isinstance(k, str) and k in reason for k in checks):
                    raise ValueError('Missing Controls measurements for ' + name)
                label = ', '.join(reason[k] for k in checks)
                if f'### {name}\n' not in guide:
                    raise ValueError('Missing Controls failure details for ' + name)
                anchor = name.lower().replace(' ', '-')
                audio += f' · [Controls failed](alchemy-controls-recall.md#{anchor}) ({label})'
        audio = audio.removesuffix(' passed')
        result = 'Pending' if state == 'Pending' else f'{state} · {audio}'
        groups.setdefault(group, []).append((name, f'| `{name}` · v{version} · M{mode} | {result} |'))
    if evidence_by_name or losses or not seen or seen != set(revisions) or pins != measured or (set(matches) | set(REFUSED)) - names:
        raise ValueError('Missing revision, fingerprint or native result')
    three = three_note_revisions()
    for name, record in records.items():
        if record.get('revision') in three and 'original_midi' not in record:
            raise ValueError('Incomplete factory session. Missing original MIDI evidence for ' + name)
    check_records(records, expected_records)
    if statuses is not None:
        outcomes = {
            'Solo passed': 'solo_passed', 'Mix passed': 'mix_passed', 'Retest passed': 'retest_passed',
            'Failed': 'failed', 'Exact': 'controls_exact', 'Within limits': 'controls_passed',
        }
        for name, (revision, _, verdict, changed) in expected_records.items():
            if revision in statuses:
                raise ValueError('Ambiguous factory evidence: ' + name)
            if changed and revision not in controls:
                audio = {'Failed': 'failed', 'Not rendered': 'not_rendered', 'Solo': 'solo_passed'}[REFUSED[name][1]]
            else:
                audio = outcomes[verdict]
            statuses[revision] = ('changed' if changed else 'matched', audio)
    order = sorted(groups, key=lambda g: (g == 'Bundled', g))
    links = ' · '.join(f'[{g}](#{g.lower()})' for g in order)
    editor_passed = len(matches) - failures
    pending = len(seen) - len(matches) - len(REFUSED)
    if require_complete:
        require_factory_complete(len(seen), pending, failures, len(REFUSED) - len(controls))
    lines = [
        '# Alchemy factory presets', '',
        f'**{editor_passed + len(controls)} of {len(seen)} presets passed both native and audio checks.** '
        f'Each preset counts once, even when we tested both views.', '',
        f'- **{editor_passed}** passed both checks in Editor.',
        f'- **{len(controls)}** passed both checks only in [Controls view](alchemy-controls-recall.md).',
        f'- **{failures}** kept the saved patch in Editor but failed the audio comparison.',
        f'- **{len(REFUSED) - len(controls)}** changed in Editor with no passing Controls result.',
        f'- **{pending}** still need individual tests.', '',
        'Use Find to look up a preset, or choose a category. The Mac mini ran Logic Pro 13.0.1. '
        'The labels v and M give the installed file version and morph mode.', '', links, '',
        f'**Reopen** shows [native state]({RESULTS}). Changed and its audio result refer to the original Editor test. '
        f'The Controls result comes from a separate audio comparison with the instance kept in Controls. '
        f'Match means the sound fingerprint was preserved. '
        f'Pending means only the [library checks]({QUAL}#factory-readback) are recorded here. '
        f'[Factory coverage]({ISSUE}73) includes [variation checks](alchemy-variation.md).', '',
        f'**Audio** covers the factory sound. Solo, Mix and Retest indicate passing comparisons. '
        f'A mix can include other tracks. Exact means identical samples. '
        f'See the [comparison rules]({QUAL}#what-the-audio-checks-measure), '
        f'[edit failures]({QUAL}#master-pan-and-modulation) and [release checks]({ISSUE}78). '
        f'When Logic changed a [loop crossfade]({CROSSFADE}) on reopening, Conductor blocks Editor recall. Use Controls only where the row says Controls passed.', ''
    ]
    for group in order:
        lines.extend(['## ' + group, '', '| Preset | Reopen · Audio |',
                      '| --- | --- |'])
        lines.extend(row for _, row in sorted(groups[group], key=lambda x: x[0].casefold()))
        lines.append('')
    lines.append('On the qualification Mac, run `python3 Scripts/check-alchemy-coverage.py --installed` '
                 'to compare the index with the installed library. Add `--render` to print the updated page.')
    return '\n'.join(lines) + '\n'


def summaries(results, qualification, compatibility):
    """Refresh only the two published recaps after checking the source records."""
    records = evidence(results)
    total = len(records)
    failed = sorted(name for name, (_, _, outcome) in records.items() if outcome == 'Failed')
    failures = ', '.join(failed[:-1]) + ' and ' + failed[-1] if len(failed) > 1 else ''.join(failed)
    sentence = failures + ' failed the audio comparison.' if failed else 'All matched presets passed the audio comparison.'

    def replace(text, pattern, value):
        updated, count = re.subn(pattern, lambda _: value, text)
        if count != 1:
            raise ValueError('Missing or ambiguous factory summary')
        return updated

    qualification = replace(qualification,
        r'covers \d+ presets opened, saved, reopened and rendered in Logic\. For \d+ of them',
        f'covers {total} presets opened, saved, reopened and rendered in Logic. For {total} of them')
    compatibility = replace(compatibility,
        r'We reopened and rendered \d+ presets with matching native state\. Conductor checks \d+ of those',
        f'We reopened and rendered {total} presets with matching native state. Conductor checks {total} of those')
    compatibility = replace(compatibility,
        r'(?<=the four original profile snapshots separately\. )'
        r'(?:[^.\n]+ failed the audio comparison|All matched presets passed the audio comparison)\.',
        sentence)
    compatibility = replace(compatibility, r'Of those \d+ presets,', f'Of those {len(REFUSED)} presets,')
    return qualification, compatibility


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--installed', action='store_true', help='Read the qualification library on the Mac')
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument('--render', action='store_true', help='Print the index to standard output')
    actions.add_argument('--update', action='store_true', help='Refresh the index and derived guide summaries')
    actions.add_argument('--require-1-18', action='store_true',
                         help='Check the reviewed 1.18 results including 61 blocked revisions')
    actions.add_argument('--require-complete', action='store_true',
                         help='Fail if any of the 458 revisions lack passing native and audio evidence')
    parser.add_argument('--record', type=Path, nargs='+', default=[], metavar='PAIR.json',
                        help='With --update, add new checked factory pair reports')
    parser.add_argument('--native-directory', type=Path,
                        help='Verify the full bytes of all measured ACP pairs by digest in this directory')
    args = parser.parse_args()
    if args.record and not args.update:
        parser.error('--record requires --update')
    results = (DOCS / RESULTS).read_text()
    try:
        rechecks = reviewed_rechecks(p.read_text() for p in args.record)
        records = current_records(rechecks)
        repeat_file = DOCS / 'alchemy-factory-repeats.jsonl'
        check_repeat_evidence(rechecks, load_repeat_reports(repeat_file.read_text() if repeat_file.exists() else ''))
        statuses = {}
        index = render(installed() if args.installed else from_page(PAGE.read_text()), results,
                       require_complete=args.require_complete, records=records, statuses=statuses)
        if args.require_1_18:
            require_118_scope(statuses)
        if args.native_directory is not None:
            check_native_archive(records, args.native_directory)
            print(f'Checked {len(records)} measured native export pairs', file=sys.stderr)
    except ValueError as error:
        sys.exit(str(error))
    if args.render:
        print(index, end='')
    else:
        guides = [DOCS / QUAL, DOCS / 'compatibility.md']
        pages = [PAGE, SOURCE / 'AlchemyFactoryChecks.swift', *guides]
        contents = [index, swift_results(statuses, records), *summaries(results, *(p.read_text() for p in guides))]
        if args.record:
            RECHECKS.write_text(encode_records(rechecks.values()))
        for page, text in zip(pages, contents):
            if not page.exists() or page.read_text() != text:
                if not args.update:
                    sys.exit(f'{page.name} has changed. Review the evidence and run with --update.')
                page.write_text(text)
        if args.require_1_18:
            print('1.18 factory evidence verified. 381 Editor, 16 Controls only, 61 browse only.')
