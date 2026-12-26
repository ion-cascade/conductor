"""Controlled A-D additive comparison, separate from factory qualification.

Each of 15 stages needs STATE ACP RENDER_LOG WAV in this order: factory,
pitch variation disabled on all sources, then mode 0 / reopen / mode 1
for A, B, C and D in turn, then restore factory pitch variation.
"""
import argparse
import json
from pathlib import Path
import runpy

isolation = runpy.run_path(str(Path(__file__).with_name('check-alchemy-source-isolation.py')))
require, same = isolation['require'], isolation['same']
SOURCES = 'abcd'
STAGES = ['factory', 'controlled'] + [
    source + '_' + phase for source in SOURCES for phase in ('edit', 'reopen', 'reset')
] + ['restored']


def expected_rows(rows):
    result = rows.copy()
    starts = [i for i, line in enumerate(rows) if line == '<source>']
    require(len(starts) == 4, 'Expected four sources')
    for start in starts:
        end = next((i for i in range(start+1, len(rows)) if rows[i].startswith('<')), len(rows))
        flags = [i for i in range(start+1, end) if rows[i].partition(' = ')[0] == 'SAdPVar']
        require(len(flags) == 1 and rows[flags[0]] == 'SAdPVar = 1.0000', 'Wrong pitch variation')
        result[flags[0]] = 'SAdPVar = 0.0000'
    return result


def check_states(states, bodies):
    require(len(states) == len(bodies) == len(STAGES), 'Incomplete control')
    original = states[0]
    modes = [f'source.{s}.additive.mode' for s in SOURCES]
    pitch = [f'source.{s}.additive.pitch_variation' for s in SOURCES]
    for key in modes:
        require(original['parameters'][key] == '1' and original['choices'][key] == ['0', '1'], 'Wrong mode')
    require(all(same(original['parameters'][key], 1) for key in pitch), 'Wrong initial variation')
    require(set(original['source_digests']) == set(SOURCES) and original['sample_digest']
            and all(original['source_digests'][s] and any(f.endswith('.aaz') for f in original['samples'][s])
                    for s in SOURCES), 'Missing analysis')
    working = expected_rows(bodies[0])
    controls = dict.fromkeys(pitch, 0)
    seen = {k: set() for k in ('project_ref', 'instrument_ref', 'target_ref')}
    for i, (stage, state, body) in enumerate(zip(STAGES, states, bodies)):
        edit = stage.endswith(('_edit', '_reopen'))
        reopen = stage.endswith('_reopen')
        factory = stage in ('factory', 'restored')
        operation = 'load_alchemy_preset' if not i else 'get_alchemy_state' if reopen else 'edit_alchemy_patch'
        require(state['operation'] == 'plugin.' + operation and state['success'] is True
                and state['state'] == 'A' and state['verified'] is True and state['write_attempted'] is (not reopen)
                and state['verify_source'] == 'native_alchemy_save_copy', 'Unexpected operation at ' + stage)
        for key, history in seen.items():
            ref = state[key]
            require(ref and (not reopen or ref not in history), 'Stale ' + key)
            history.add(ref)
        expected = original['parameters'].copy()
        if not factory:
            expected.update(controls)
        if edit:
            expected[modes[SOURCES.index(stage[0])]] = '0'
        require(same(expected, state['parameters']), 'Unexpected parameters at ' + stage)
        for key in ('routes', 'samples', 'sample_digest', 'source_digests', 'choices'):
            require(same(original[key], state[key]), 'Changed ' + key)
        target = bodies[0] if factory else working
        if edit:
            target = isolation['disable'](working, stage[0], additive=True)
        require(body == target, 'Unexpected native change at ' + stage)
        anchor = 0 if factory else i-1 if reopen else i if edit else 1
        require(state['sound_fingerprint'] == states[anchor]['sound_fingerprint'], 'Wrong fingerprint at ' + stage)
    require(len({states[i]['sound_fingerprint'] for i in (0, 1, 2, 5, 8, 11)}) == 6, 'Reused sound')


def check_audio(metrics):
    require(len(metrics) == len(STAGES), 'Incomplete audio')
    require(metrics[0]['pcm'] == metrics[-1]['pcm'], 'Original sound did not return')
    for i in range(2, 14, 3):
        isolation['check_mode_audio']([metrics[1], *metrics[i:i+3]])


def audit(groups):
    states, bodies, metrics = isolation['captures'](groups, STAGES)
    record = isolation['factory_record'](states)
    check_states(states, bodies)
    # The source edits above cover the body. Hold the native header,
    # including playback quality and MIDI setup, to the original rules too.
    first = groups[0][1].read_bytes()
    for _, copy, _, _ in groups[1:]:
        raw = copy.read_bytes()
        require(len(raw) % 4 == 0 and len(raw) - len(raw.rstrip(b' ')) < 4
                and raw.rstrip(b' ').endswith(b'\r\n'), 'Unexpected export padding')
        header = raw.split(b'\r\n<', 2)[:2]
        reference = first.split(b'\r\n<', 2)[2].rstrip(b' ')
        restored = b'\r\n<'.join([*header, reference])
        isolation['pair']['check_native_bytes'](first, restored + b' ' * (-len(restored) % 4))
    check_audio(metrics)
    return dict(factory_qualified=False, preset=record['preset'], renders=dict(zip(STAGES, metrics)))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('files', type=Path, nargs=4*len(STAGES), metavar='FILE')
    args = parser.parse_args()
    print(json.dumps(audit([args.files[i:i+4] for i in range(0, len(args.files), 4)]), indent=2))
