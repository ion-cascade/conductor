"""Audit an Echo factory load, one disabled source and its restoration, each edit reopened.

Supply five groups of STATE ACP RENDER_LOG WAV in order. This is a diagnostic
of the edited sound and cannot qualify the original factory pair.
With --additive-mode supply four groups for factory, mode 0, reopen and reset.
"""
import argparse
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))
require, same = pair['require'], pair['same_json']
STAGES = ('factory', 'disabled', 'disabled_reopened', 'restored', 'restored_reopened')


MODE_STAGES = ('factory', 'additive_zero', 'additive_zero_reopened', 'restored')


def disable(rows, source, *, additive=False):
    starts = [i for i, line in enumerate(rows) if line == '<source>']
    require(len(starts) == 4 and source in ('a', 'b', 'c', 'd'), 'Expected four source sections')
    start = starts['abcd'.index(source)] + 1
    end = next((i for i in range(start, len(rows)) if rows[i].startswith('<')), len(rows))
    def active(flag):
        flags = [i for i in range(start, end) if rows[i].partition(' = ')[0] == flag]
        require(len(flags) == 1 and rows[flags[0]] == flag + ' = 1', 'Missing or ambiguous ' + flag)
        return flags[0]

    flag = 'SAdMode' if additive else 'SOn'
    if additive:
        active('SOn')
        active('SAdOn')
    result = rows.copy()
    result[active(flag)] = flag + ' = 0'
    return result


def validate(states, bodies, source, *, additive=False):
    require(len(states) == len(bodies) == (4 if additive else 5), 'Missing or extra captures')
    baseline = states[0]
    key = f'source.{source}.' + ('additive.mode' if additive else 'enabled')
    baseline_value, edited_value = ('1', '0') if additive else (True, False)
    require(same(baseline['parameters'][key], baseline_value), 'Expected enabled baseline')
    if additive:
        require(baseline['source_digests'].get(source) and baseline['sample_digest']
                and any(path.endswith('.aaz') for path in baseline['samples'].get(source, [])),
                'Missing analysis identity')
    muted = disable(bodies[0], source, additive=additive)
    require(states[1]['sound_fingerprint'] != baseline['sound_fingerprint'], 'Unchanged edit')
    for i, (state, body) in enumerate(zip(states, bodies)):
        off = i in (1, 2)
        operation = ('load_alchemy_preset' if i == 0 else
                     'edit_alchemy_patch' if i in (1, 3) else 'get_alchemy_state')
        require(state['operation'] == 'plugin.' + operation and state['verified'] is True
                and state['success'] is True and state['state'] == 'A'
                and state['write_attempted'] is (i in (0, 1, 3))
                and state['verify_source'] == 'native_alchemy_save_copy', 'Unverified operation')
        require(body == (muted if off else bodies[0]), 'Unexpected change in native rows')
        require(state['sound_fingerprint'] == states[int(off)]['sound_fingerprint'], 'Wrong sound')
        require(same(state['parameters'], {**baseline['parameters'], key: edited_value if off else baseline_value}), 'Wrong parameters')
        for field in ('routes', 'source_digests', 'sample_digest', 'samples'):
            require(same(state[field], baseline[field]), 'Changed ' + field)
        if i in (2, 4):
            for field in ('project_ref', 'instrument_ref', 'target_ref'):
                require(state[field] and state[field] != states[i-1][field], 'Stale ' + field)


def check_mode_audio(metrics):
    require(len(metrics) == 4, 'Expected four renders')
    base, edit, reopened, reset = metrics
    require(edit['pcm'] != base['pcm'], 'No audio response to mode switch')
    require(edit['pcm'] == reopened['pcm'] and base['pcm'] == reset['pcm'],
            'Expected exact reopened and reset audio')


def captures(groups, stages):
    require(len(groups) == len(stages), 'Missing or extra captures')
    for column in zip(*groups):
        require(len({(p.stat().st_dev, p.stat().st_ino) for p in column}) == len(stages), 'Reused input')
    states, bodies, metrics = [], [], []
    runs, projects, names = set(), set(), set()
    for state_path, copy, log, wav in groups:
        state = json.loads(state_path.read_text())
        rows, markers, sound, name = pair['native_copy'](copy)
        require(state['sound_fingerprint'] == sound and name == copy.stem, 'Wrong exported patch')
        names.add(name)
        review['compare_readback'](copy.read_bytes(), state)
        bodies.append('\n'.join(rows[markers[1]:]).rstrip().splitlines())
        states.append(state)
        records = [json.loads(r) for r in log.read_text().splitlines()]
        path, run, peak = pair['check_render'](state, records, wav)
        require(run and run not in runs, 'Missing or repeated render')
        projects.add(path)
        runs.add(run)
        audio, _ = pair['analyze_audio'](wav, include_bands=True)
        require(abs(audio['peak_dbfs'] - peak) <= .001 and not pair['near_silent'](audio), 'Invalid render')
        job, = records[3]['response']['result']['structuredContent']['projects']
        artifact, = job['artifacts']
        ratio = artifact['evidence']['silence_ratio']
        require(type(ratio) in (float, int) and ratio == pair['silence_ratio'](audio), 'Wrong silent frame ratio')
        metrics.append(audio)
    require(len(projects) == 1 and len(names) == len(stages), 'Different projects or reused copy name')
    return states, bodies, metrics


def factory_record(states):
    coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
    record = coverage['load_records'](coverage['RECORDS'].read_text())[states[0]['preset']]
    preset = states[0]['loaded_preset']
    require(preset['origin'] == 'factory' and preset['name'] == record['preset']
            and preset['sha256'] == record['revision'] and states[0]['sound_fingerprint'] == record['sound'],
            'Unexpected factory revision or sound')
    return record


def audit(groups, source, *, additive=False):
    stages = MODE_STAGES if additive else STAGES
    states, bodies, metrics = captures(groups, stages)
    validate(states, bodies, source, additive=additive)
    record = factory_record(states)
    if additive:
        check_mode_audio(metrics)
        return dict(factory_qualified=False, preset=record['preset'], source=source, renders=dict(zip(stages, metrics)))
    return dict(factory_qualified=False, preset=record['preset'], source=source, renders=dict(zip(STAGES, metrics)),
                level_changes={STAGES[i]: pair['level_changes'](metrics[i]['mean_square_by_second'],
                                                               metrics[i+1]['mean_square_by_second'])
                               for i in (1, 3)},
                failed_checks={STAGES[i]: pair['differences'](metrics[i], metrics[i+1]) for i in (1, 3)})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', choices=list('abcd'))
    parser.add_argument('--additive-mode', action='store_true')
    parser.add_argument('files', nargs='+', type=Path, metavar='FILE')
    args = parser.parse_args()
    if len(args.files) != 4 * len(MODE_STAGES if args.additive_mode else STAGES):
        parser.error('Supply STATE ACP RENDER_LOG WAV once per stage')
    report = audit([args.files[i:i+4] for i in range(0, len(args.files), 4)], args.source,
                   additive=args.additive_mode)
    print(json.dumps(report, indent=2))
    raise SystemExit(int(any(report.get('failed_checks', {}).values())))
