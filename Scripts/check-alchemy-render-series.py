"""Audit consecutive exports on one Conductor Echo connection, without a load or an edit.

This is a repeatability diagnostic. It cannot qualify a factory recall.
"""
import argparse
from datetime import datetime
from itertools import combinations
import hashlib
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
require, same = pair['require'], pair['same_json']


def check_solo(rows, enabled, reference):
    require(len(rows) == 4 and rows[0]['request']['method'] == 'initialize'
            and all(r['request']['method'] == 'tools/call' for r in rows[1:]), 'Unexpected solo session')
    args = [r['request']['params']['arguments'] for r in rows[1:]]
    require([a['command'] for a in args] == ['inspect_session', 'solo', 'save'], 'Missing solo transition')
    session, action, save = [r['response']['result']['structuredContent'] for r in rows[1:]]
    project, tracks = session['project'], session['tracks']
    require(project['file_path'] == reference['project']['file_path'] and project['status'] == 'issued'
            and same(session['host_observation'], reference['host_observation'])
            and tracks['coverage'] == 'complete' and pair['expected_tracks'](tracks), 'Wrong solo target')
    times = [datetime.fromisoformat(r['capture'][k].replace('Z', '+00:00'))
             for r, k in zip((session, reference) if enabled else (reference, session), ('ended_at', 'began_at'))]
    require(times[0].tzinfo and times[1].tzinfo and times[0] < times[1], 'Out-of-order solo')
    pair['check_lead_solo'](args[1], action, enabled, project, tracks['rows'][1]['track_ref'])
    require(save['document_path'] == project['file_path'] and save['state'] == 'A'
            and save['success'] is True and save['verified'] is True, 'Unverified solo save')


def compare_failure(report, original, view):
    """Count single pairs reaching every original discrepancy at once."""
    require(report['export_requested_open'] is False, 'Expected one continuously open document')
    require(original and original['preset'] == report['preset'] and original['sound'] == report['sound'],
            'Series does not match the measured factory sound')
    require(report.get('diagnostic') == original.get('diagnostic')
            and report.get('diagnostic') in (None, 'sustained_7s'), 'Cannot compare different MIDI phrases')
    require(report['views'] == [view] * 4, 'Factory and series views differ')
    checks = original['failed_audio_checks']
    require(checks and set(checks) <= {'peak', 'rms', 'centroid'}, 'Expected a measured audio difference')

    def gap(a, b):
        # Same chronological order and denominator as the factory checker.
        values = dict(peak=abs(a['peak'] - b['peak']), rms=abs(a['rms'] - b['rms']),
                      centroid=abs(a['centroid'] / b['centroid'] - 1))
        return {key: values[key] for key in checks}

    target = gap(original['first'], original['reopened'])
    renders = report['renders']
    pairs = [(i+1, j+1, gap(renders[i], renders[j])) for i, j in combinations(range(len(renders)), 2)]
    reached = [[i, j] for i, j, values in pairs if all(values[k] >= target[k] for k in checks)]
    return dict(revision=original['revision'], view=view, original_differences=target,
                maximum_differences={k: max(v[k] for _, _, v in pairs) for k in checks},
                pairs_checked=len(pairs), pairs_reaching_all=reached)


def historical_comparison(report, logs):
    """Require the original MIDI receipts before comparing an older failure."""
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    reasons = coverage['historical_failures']({})
    archive = coverage['HISTORICAL_AUDIO'].read_bytes().replace(b'\r\n', b'\n')
    require(hashlib.sha256(archive).hexdigest() == coverage['HISTORICAL_AUDIO_SHA256'], 'Changed archive')
    records = coverage['load_records'](archive.decode())
    original = records.get(report['preset'])
    require(original and original['midi_pitches'] == [48] * 8,
            'Historical pair did not use the standard eight notes')
    require(len(logs) == len(original['render_logs']) == 2, 'Expected both historical render logs')
    for log, digest in zip(logs, original['render_logs']):
        data = log.read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, 'Wrong historical render log')
        rows = [json.loads(line) for line in data.splitlines()]
        pair['check_phrase'](rows[2]['response']['result']['structuredContent'])
    original['failed_audio_checks'] = reasons[original['revision']].split(',')
    return compare_failure(report, original, 'editor')


def compare_factory(report):
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    records = coverage['current_records'](coverage['reviewed_rechecks']())
    statuses = {}
    coverage['render'](coverage['from_page'](coverage['PAGE'].read_text()),
                       (coverage['DOCS'] / coverage['RESULTS']).read_text(), records=records, statuses=statuses)
    record = records.get(report['preset'])
    require(record is not None, 'No measured factory pair')
    editor, _ = statuses[record['revision']]
    return compare_failure(report, record, 'controls' if editor == 'changed' else 'editor')


def series(rows, files, *, existing=False, sustained=False, three_notes=False, resume=None):
    require(not sustained or existing, 'Sustained diagnostic requires one open document')
    n = len(files)
    require(2 <= n <= 8, 'Expected two to eight renders')
    sequence = ['inspect_session', 'get_alchemy_state', 'get_alchemy_state']
    middle = ['inspect_session', 'read_track_notes', 'export_run']
    groups = []
    split = None
    missing_save = False
    if resume is not None:
        require(existing and n == 4 and not sustained and not three_notes,
                'Reconnect requires four standard existing-document renders')
        missing_save = len(rows) == 7 + 3*n
        split = (len(rows)-5)//3
        require(1 <= split <= n, 'Missing original exports')
    for part, segment in enumerate([rows] if resume is None else [rows, resume]):
        interrupted = split is not None and part == 0
        count = split if interrupted else n - (split or 0)
        expected = sequence + middle*count
        if interrupted:
            expected += sequence if missing_save else ['inspect_session']
        else:
            expected += (sequence if count else []) + ['save']
        calls = segment[1:]
        require(segment and segment[0]['request']['method'] == 'initialize'
                and all(r['request']['method'] == 'tools/call' and not r['response']['result'].get('isError')
                        for r in calls), 'Unexpected MCP exchange')
        args = [r['request']['params']['arguments'] for r in calls]
        require([a['command'] for a in args] == expected, 'Missing reads or intervening commands')
        bodies = [r['response']['result']['structuredContent'] for r in calls]
        for offset in range(0, len(expected) - int(not interrupted), 3):
            groups.append((segment, offset, args, bodies))
    previous = baseline = host = path = initial_target = None
    results, runs, epochs, views = [], set(), [], []
    for group, (segment, i, args, bodies) in enumerate(groups):
        session = bodies[i]
        project, tracks = session['project'], session['tracks']
        start, end = [datetime.fromisoformat(session['capture'][k].replace('Z', '+00:00'))
                      for k in ('began_at', 'ended_at')]
        require(start.tzinfo and end.tzinfo and start <= end and (previous is None or previous < start),
                'Out-of-order captures')
        previous = end
        if group == 0:
            path, host = project['file_path'], session['host_observation']
        require(project['status'] == 'issued' and project['file_path'] == path and host['logic_build']
                and same(session['host_observation'], host) and tracks['coverage'] == 'complete'
                and pair['expected_tracks'](tracks) and tracks['rows'][1]['is_selected'] is True,
                'Wrong host, project or selected track')
        refs = dict(project_ref=project['project_ref'], target_ref=tracks['rows'][1]['track_ref'])
        require(all(refs.values()), 'Missing target')
        target = [refs, project['project_epoch'], project['topology_generation']]
        if split and group == split + 2:
            require(same(target[1:], initial_target[1:]), 'Changed epoch or topology across reconnect')
            old, new = groups[0][3][1], bodies[1]
            keys = ('project_ref', 'target_ref', 'instrument_ref')
            require(all(old[k] and new[k] for k in keys) and
                    all((old[k] != new[k]) == (split < n or missing_save) for k in keys[:2]) and old['instrument_ref'] != new['instrument_ref'],
                    'Unexpected reference continuity on reconnect')
            initial_target = target
        if initial_target is None:
            initial_target = target
        if existing:
            require(same(target, initial_target), 'Changed target in existing-document control')
        epochs.append(project['project_epoch'])
        if split and group == split + 1 and not missing_save:
            continue  # The interrupted connection ended immediately after inspection.
        if args[i+1]['command'] == 'get_alchemy_state':
            for j, option in [(i+1, 'open_editor'), (i+2, 'close_editor')]:
                read = bodies[j]
                require(same(args[j]['params'], dict(refs, **{option: True}))
                        and all(read[k] == v for k, v in refs.items())
                        and read['operation'] == 'plugin.get_alchemy_state'
                        and read['state'] == 'A' and read['verified'] is True and read['success'] is True
                        and read['write_attempted'] is False and read['verify_source'] == 'native_alchemy_save_copy'
                        and read['editor_closed'] is (option == 'close_editor'), 'Unverified native read')
                views.append(read.get('editor_layout', {}).get('view'))
                sound = {k: read[k] for k in ('preset', 'sound_fingerprint', 'snapshot_hash', 'parameters',
                                               'routes', 'samples', 'source_digests')}
                if baseline is None:
                    baseline = sound
                require(baseline['parameters'] and same(sound, baseline), 'Native state changed')
            continue
        wav = files[len(results)]
        export = bodies[i+2]
        require(export['projects'][0]['opened'] is (not existing), 'Unexpected export open policy')
        observed, run, peak = pair['check_render'](refs, [segment[0], *segment[i+1:i+4]], wav, sustained=sustained,
                                                   three_notes=three_notes)
        require(observed == path and run and run not in runs, 'Wrong project or duplicate run')
        runs.add(run)
        audio = pair['audio'](wav)
        require(abs(audio['peak_dbfs'] - peak) <= .001, 'WAV peak differs from export')
        evidence = export['projects'][0]['artifacts'][0]['evidence']
        ratio = evidence['silence_ratio']
        require(type(ratio) in (float, int) and ratio == pair['silence_ratio'](audio)
                and not pair['near_silent'](audio), 'WAV silence differs from verified export')
        results.append(audio)
    require(len(results) == n, 'Missing exports')
    save = bodies[-1]
    require(save['document_path'] == path and save['state'] == 'A' and save['success'] is True
            and save['verified'] is True, 'Unverified save')
    failures = [{'renders': [a+1, b+1], 'checks': checks} for a, b in combinations(range(n), 2)
                if (checks := pair['differences'](results[a], results[b]))]
    result = dict(preset=baseline['preset'], sound=baseline['sound_fingerprint'],
                  parameter_count=len(baseline['parameters']), project_epochs=epochs,
                  export_requested_open=not existing, views=views, renders=results, failures=failures)
    if sustained:
        result.update(diagnostic='sustained_7s', factory_qualified=False)
    return result


def all_comparisons(before, after, *, anchors=None):
    """Keep chronological denominators for the existing asymmetric centroid test."""
    require(len(before) == len(after) and 2 <= len(before) <= 8, 'Expected balanced repeat series')

    if anchors is not None:
        # Each anchor is the original factory render, chronologically first
        # in its own session. The 2–8 limit applies to extra exports only.
        require(len(anchors) == 2, 'Expected both original factory renders')
        before = [anchors[0], *before]
        after = [anchors[1], *after]

    def checks(a, b, indices):
        return [dict(renders=[i+1, j+1], checks=pair['differences'](a[i], b[j])) for i, j in indices]

    indices = range(len(before))
    return dict(before=checks(before, before, combinations(indices, 2)),
                after=checks(after, after, combinations(indices, 2)),
                across=checks(before, after, ((i, j) for i in indices for j in indices)))


def export_ids(rows, continuation=None):
    # Each validated segment starts with initialize and a three-call native read.
    # Its exports end with either a full read and save or the interruption.
    exports = rows[6:-4:3] if continuation is None else rows[6:18:3] + continuation[6:-4:3]
    return [r['response']['result']['structuredContent']['run_id'] for r in exports]


def repeat_sessions(logs, states, repeats, anchors, *, three_notes=False, sustained=False, after_resume=None):
    """Bind two extra series to an independently verified load and project cycle."""
    def body(row):
        return row['response']['result']['structuredContent']

    def moment(row, field):
        value = datetime.fromisoformat(body(row)['capture'][field].replace('Z', '+00:00'))
        require(value.tzinfo, 'Missing capture timezone')
        return value

    require(len(repeats) == len(anchors) == 2, 'Missing repeat session')
    runs, files, reports = set(), set(), []
    for row, wav in zip((logs[2][3], logs[6][3]), anchors):
        require(body(row)['projects'][0]['opened'] is False, 'Anchor reopened project')
        runs.add(body(row)['run_id'])
        files.add((wav.stat().st_dev, wav.stat().st_ino))
    require(len(runs) == len(files) == 2, 'Repeated anchor export or file')
    for i, (rows, wavs) in enumerate(repeats):
        continuation = after_resume if i else None
        report = series(rows, wavs, existing=True, three_notes=three_notes, sustained=sustained,
                        resume=continuation)
        require(len(report['renders']) == len(wavs), 'Missing repeat measurements')
        start = 2 if i == 0 else 6
        reference, current = body(logs[start][1]), body(rows[1])
        require(moment(logs[start][1], 'ended_at') < moment(rows[1], 'began_at')
                and moment((continuation or rows)[-4], 'ended_at') < moment(logs[start+1][1], 'began_at'),
                'Series outside its session')
        require(same(reference['host_observation'], current['host_observation'])
                and reference['project']['file_path'] == current['project']['file_path'],
                'Changed host or project')
        read = body(rows[2])
        require(all(same(read[k], states[i][k]) for k in
                    ('preset', 'snapshot_hash', 'sound_fingerprint', 'parameters', 'routes', 'samples', 'source_digests'))
                and report['views'] == [states[i]['editor_layout']['view']] * (6 if continuation and (len(continuation) > 5 or len(rows) == 19) else 4),
                'Series differs from the native pair')
        for j, wav in enumerate(wavs):
            run = export_ids(rows, continuation)[j]
            identity = wav.stat().st_dev, wav.stat().st_ino
            require(run not in runs and identity not in files, 'Repeated export or file')
            runs.add(run)
            files.add(identity)
        reports.append(report)
    prior, later = [body(rows[2]) for rows, _ in repeats]
    for field in ('project_ref', 'target_ref', 'instrument_ref'):
        require(prior[field] and later[field] and prior[field] != later[field], 'Stale series reference')
    first, last = reports
    return dict(comparisons=all_comparisons(first['renders'], last['renders']),
                before=first['renders'], after=last['renders'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('log', type=Path)
    parser.add_argument('wav', type=Path, nargs='+')
    parser.add_argument('--existing', action='store_true', help='Require every bounce to reuse the same open document and references')
    parser.add_argument('--sustained-diagnostic', action='store_true',
                        help='Check seven-second notes in one open document. Never qualifies a preset.')
    comparison = parser.add_mutually_exclusive_group()
    comparison.add_argument('--compare-historical', nargs=2, type=Path, metavar=('FIRST', 'REOPENED'),
                            help='Compare with the archived failure using both original render logs')
    comparison.add_argument('--compare-factory', action='store_true',
                        help='Compare an existing-document series with the measured factory failure')
    parser.add_argument('--solo-logs', required=True, type=Path, nargs=2, metavar=('ON', 'OFF'))
    options = parser.parse_args()
    if options.sustained_diagnostic and (not options.existing or options.compare_factory):
        parser.error('Use --sustained-diagnostic with --existing and without --compare-factory')
    if options.compare_historical and (not options.existing or options.sustained_diagnostic):
        parser.error('--compare-historical requires --existing and the standard eight notes')
    if options.compare_factory and not options.existing:
        parser.error('--compare-factory requires --existing')
    rows = [json.loads(row) for row in options.log.read_text().splitlines()]
    report = series(rows, options.wav, existing=options.existing, sustained=options.sustained_diagnostic)
    for log, enabled, index in zip(options.solo_logs, (True, False), (1, -4)):
        check_solo([json.loads(row) for row in log.read_text().splitlines()], enabled,
                   rows[index]['response']['result']['structuredContent'])
    if options.compare_factory:
        report['factory_comparison'] = compare_factory(report)
    if options.compare_historical:
        report['historical_comparison'] = historical_comparison(report, options.compare_historical)
        report['factory_qualified'] = False
    print(json.dumps(report, indent=2))
    raise SystemExit(int(options.sustained_diagnostic or bool(report['failures'])))
