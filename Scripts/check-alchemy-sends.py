"""Measure all four source sends in the fixed-phase Conductor Echo fixture."""
import argparse
import json
import math
from pathlib import Path
import runpy

audio = runpy.run_path(str(Path(__file__).with_name("check-alchemy-zone-mix.py")))
factory = runpy.run_path(str(Path(__file__).with_name("check-alchemy-factory-pair.py")))
require = factory['require']
FREQUENCIES = tuple(440 * 2**((pitch - 69)/12) for pitch in (48, 54, 60, 66))


def amplitudes(samples):
    # Hann-weighted Goertzel bins isolate each source during the note sustain.
    size = len(samples)
    y = [v * (1 - math.cos(2 * math.pi * i / size)) for i, v in enumerate(samples)]
    result = []
    for hz in FREQUENCIES:
        coefficient = 2 * math.cos(2 * math.pi * hz / audio['RATE'])
        a = b = 0.
        for v in y:
            a, b = v + coefficient*a - b, a
        result.append(2 * math.sqrt(a*a + b*b - coefficient*a*b) / size)
    return result


def levels(data):
    return [amplitudes(audio['window'](data, channel, 100 + 1000*note))
            for note in range(8) for channel in (0, 1)]


def fixture(first, right, racks, filters):
    p = {'master.volume': 0.5, 'effects.1.1.enabled': True, 'effects.1.1.type_22.CoPOGain': 0}
    for n, value in enumerate(racks, 2):
        p[f'effects.{n}.main_mix'] = value
    for n, value in enumerate(filters, 1):
        p[f'filter.{n}.effects_destination'] = value
        p[f'filter.{n}.enabled'] = True
        p[f'filter.{n}.mix'] = 1
    for i, source in enumerate('abcd'):
        prefix = f'source.{source}.'
        p.update({prefix + 'enabled': True, prefix + 'waveform': 'sine',
                  prefix + 'level': 0.7943, prefix + 'oscillator.enabled': True,
                  prefix + 'oscillator.phase': 0, prefix + 'tune_coarse': 0.5 + i/16,
                  prefix + 'filter_mix': right, prefix + 'send_destination': first + i if first else 0})
    return p


def read(paths, expected, reopened=False):
    state_path, log, wav = paths
    s = json.loads(state_path.read_text())
    command = 'get_alchemy_state' if reopened else 'edit_alchemy_patch'
    require(s['state'] == 'A' and s['verified'] is True and s['success'] is True
            and s['verify_source'] == 'native_alchemy_save_copy'
            and s['operation'] == 'plugin.' + command and s['write_attempted'] is (not reopened),
            f'{state_path}: expected native {command}')
    for key, value in expected.items():
        actual = s['parameters'][key]
        require(isinstance(actual, bool) == isinstance(value, bool) and actual == value,
                f'{state_path}: wrong {key}')
    rows = [json.loads(row) for row in log.read_text().splitlines()]
    project, run, peak = factory['check_render'](s, rows, wav)
    pcm = audio['pcm'](wav)
    extreme = max(abs(int.from_bytes(pcm[i:i+3], 'little', signed=True)) for i in range(0, len(pcm), 3))
    require(0 < extreme < 8388607 and abs(20*math.log10(extreme/8388608) - peak) < 0.001,
            f'{wav}: silent, clipped or incorrect peak')
    return s, project, run, pcm


STAIRS = (0, 0.25, 0.5, 0.75)
CASES = {
    'flat': fixture(1, 1, (0, 0, 0, 0), (1, 0)),
    'right': fixture(1, 1, STAIRS, (1, 0)),
    'high': fixture(5, 1, STAIRS, (1, 0)),
    'upper': fixture(5, 0, STAIRS, (1, 4)),
    'lower': fixture(1, 0, STAIRS, (1, 4)),
    'zero': fixture(0, 0, STAIRS, (1, 4)),
    'other': fixture(0, 1, STAIRS, (1, 4)),
    'reopened': fixture(0, 1, STAIRS, (1, 4)),
}


def verify_sessions(records):
    first, project, _, _ = records['flat']
    runs = set()
    for name, (current, path, run, pcm) in records.items():
        require(path == project and run and run not in runs, f'{name}: different project or repeated export')
        runs.add(run)
        require(current['parameters'] == {**first['parameters'], **CASES[name]},
                f'{name}: other parameters changed')
        require(current['routes'] == first['routes'], f'{name}: changed routes')
        require(current['samples'] == {} and current['source_digests'] == {} and 'sample_digest' not in current,
                f'{name}: unexpected sample in sine fixture')
    before, _, _, pcm = records['other']
    after, _, _, reopened = records['reopened']
    for key in ('project_ref', 'target_ref', 'instrument_ref'):
        require(before[key] and after[key] and before[key] != after[key], f'reused {key}')
    require(before['sound_fingerprint'] and before['sound_fingerprint'] == after['sound_fingerprint']
            and pcm == reopened, 'Sound or PCM changed on reopening')


def verify_levels(observed):
    """Compare each note and each channel to its own all-dry reference."""
    report = {}
    for name, targets in TARGETS.items():
        ratios = [[] for _ in FREQUENCIES]
        require(len(observed[name]) == len(observed['flat']) == 16, 'Expected eight stereo notes')
        for i, (row, base) in enumerate(zip(observed[name], observed['flat'])):
            require(len(row) == len(base) == 4, 'Expected four sine sources')
            for j, (a, b, expected) in enumerate(zip(row, base, targets)):
                require(0.059 < b < 0.062, f'Unexpected reference amplitude for source {j+1}')
                require(abs(a/b - expected) < 0.025,
                        f'{name}: wrong routing on source {j+1}, note {i//2+1}, channel {i%2+1}')
                ratios[j].append(a/b)
        report[name] = [round(sum(series)/len(series), 4) for series in ratios]
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in CASES:
        parser.add_argument('--' + name, type=Path, required=True, nargs=3, metavar=('STATE', 'EXPORT_LOG', 'WAV'))
    args = parser.parse_args()
    records = {name: read(getattr(args, name), expected, name == 'reopened')
               for name, expected in CASES.items()}
    verify_sessions(records)
    print(json.dumps(verify_levels({name: levels(record[3]) for name, record in records.items()}), indent=2))


# Ratios for this fixture only. The filter path also changes the level.
A, B, C, D = 1., 0.775, 0.517, 0.276
F1, F2, ALL_F2 = 0.908, 0.259, 0.250
TARGETS = {
    'right': (A, A, B, B), 'high': (C, C, D, D),
    'upper': (F1, F2, F1, F2), 'lower': (F1, F2, F1, F2),
    'zero': (F1,)*4, 'other': (ALL_F2,)*4, 'reopened': (ALL_F2,)*4,
}

if __name__ == '__main__':
    main()
