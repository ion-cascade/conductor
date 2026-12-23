"""Check independent source A paired-control captures in the disposable Echo project."""
import argparse
import json
from pathlib import Path
import runpy

mix = runpy.run_path(str(Path(__file__).with_name('check-alchemy-paired-mix.py')))
same, require = mix['same'], mix['require']
CASES = {
    'pan': ('SPan', .5, .25, .032),
    'granular.density': ('SGrDens', .645, .25, .5),
    'stretch': ('SStrtch', .06, .45, .08),
}
STAGES = ['base', 'edit', 'reopened', 'restored']


def check_response(control, mode, metrics, channels):
    require(metrics[0]['pcm'] == metrics[3]['pcm'] and metrics[1]['pcm'] == metrics[2]['pcm'],
            'Expected sample-identical reopen and restore')
    if mode == '1':
        require(control == 'stretch' and metrics[0]['pcm'] == metrics[1]['pcm'],
                'Expected unchanged sampler playback')
        return
    require(mode == '0' and metrics[0]['pcm'] != metrics[1]['pcm'], 'Missing granular response')
    left, right = channels[1]
    a, b = channels[0]
    if control == 'pan':
        require(abs(a - b) < .01 and 6 < left - right < 8, 'Pan change missing or reversed')
    elif control == 'granular.density':
        require(3 < left - a < 4 and 3 < right - b < 4, 'Unexpected grain density response')
    else:
        require(3 < left - a < 4 and 4 < right - b < 5, 'Unexpected stretch response')


def audit(groups, control):
    row, initial, edited, suffix = CASES[control]
    name = 'source.a.' + control
    primary = name + '.primary'

    def check(state, base, value):
        require(state['verified'] is True and state['state'] == 'A' and
                state['verify_source'] == 'native_alchemy_save_copy', 'Unverified native read')
        p = state['parameters']
        require(same(p, {**base['parameters'], primary: value}) and name not in p
                and same(state['read_only_pairs'], {name: [value, suffix]})
                and state['units'][primary] == 'normalized'
                and all(k not in state['route_destinations'] for k in (primary, name)), 'Unexpected paired edit')
        require(all(p['source.'+s+'.enabled'] is (s == 'a') for s in 'abcd')
                and p['source.a.granular.enabled'] is True and p['morph.a.enabled'] is False
                and p['source.a.granular.random_time'] == p['source.a.granular.random_pan'] == 0
                and not any(v for k, v in p.items() if k.startswith('effects.') and k.endswith('.enabled')
                            and len(k.split('.')) == 4), 'Source A is not isolated')
        for k in ('routes', 'samples', 'sample_digest', 'source_digests'):
            require(same(state[k], base[k]), 'Changed ' + k)

    def normalize(data, value):
        return mix['source_rows'](data, 1, [(row, value, suffix)])

    values = [(v,) for v in (initial, edited, edited, initial)]
    states, metrics, channels = mix['captures'](groups, values, check, normalize)
    mix['compare'](states, metrics, [1])
    require(states[0]['sound_fingerprint'] != states[1]['sound_fingerprint'], 'Unchanged patch')
    check_response(control, states[0]['parameters']['source.a.granular.mode'], metrics, channels)
    return {stage: dict(m, stereo_dbfs=c) for stage, m, c in zip(STAGES, metrics, channels)}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('control', choices=CASES)
    for stage in STAGES:
        parser.add_argument(stage, nargs=4, type=Path, help='State JSON, independent ACP, render JSONL and stereo WAV')
    args = parser.parse_args()
    print(json.dumps(audit([getattr(args, key) for key in STAGES], args.control), indent=2))
