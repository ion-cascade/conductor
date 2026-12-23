"""Audit the Wheel Probe's isolated native modulation sources against recorded CC1."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy

wheel = runpy.run_path(str(Path(__file__).with_name('check-alchemy-wheel.py')))
pair, same, require = (wheel[k] for k in ('pair', 'same', 'require'))
review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))
cycle = runpy.run_path(str(Path(__file__).with_name('check-alchemy-native-pan.py')))['cycle']
RIGHT = 'c416b6934bba22821747ade3bc80236575ce8ffcbe24b69b80905ac4671d4ac3'
DEST = 'source.a.pan'
KEY = wheel['POLARITY']
FIVE = 'native.5.5'
MACRO = 'macro.1'


def changes(source, target):
    return {'routes': [dict(action='remove', source=source, destination=DEST),
                       dict(action='add', source=target, destination=DEST, depth=1)]}


def check_patch(base, patch, source, bipolar):
    wheel['target'](patch, 17, 17)
    review['check_controller_bipolar'](patch)
    require(patch['parameters'][KEY] is bipolar and same(patch['parameters'], {**base['parameters'], KEY: bipolar}),
            'Unexpected direct route parameters')
    require(same(patch['read_only_midi_extensions'], {**base['read_only_midi_extensions'],
                                                     'MIDICtrlBipolar': str(int(bipolar))}),
            'Changed controller assignment')
    expected = [dict(r, source=source) if r['destination'] == DEST else r for r in base['routes']]
    require(same([r for r in expected if r['destination'] == DEST],
                 [dict(source=source, destination=DEST, depth=1, depth_unit='normalized', mod_map=0)])
            and same(patch['routes'], expected), 'Unexpected direct pan route')


def capture(root, stem, operation):
    read = 'get_alchemy_state'
    steps = {'load': [read, 'list_alchemy_presets', 'load_alchemy_preset'],
             'edit': [read, 'edit_alchemy_patch'], 'read': [read]}[operation]
    info, *actions, patch, closed, saved = wheel['session'](root, stem, [*steps, read, 'save'])
    require(patch['operation'] == 'plugin.' + steps[-1] and patch['verified'] is True
            and patch['state'] == 'A' and patch['success'] is True and patch['write_attempted'] is (operation != 'read')
            and patch['verify_source'] == 'native_alchemy_save_copy'
            and patch['project_ref'] == info['project']['project_ref']
            and patch['target_ref'] == info['tracks']['rows'][2]['track_ref']
            and closed['verified'] is True and closed['editor_closed'] is True
            and closed['snapshot_hash'] == patch['snapshot_hash'] and saved['verified'] is True,
            'Unverified patch or wrong target')
    copy = root.parent / (stem + '118.acp')
    _, _, sound, name = pair['native_copy'](copy, allow_empty_tags=True)
    require(sound == patch['sound_fingerprint'] and name == copy.stem, 'Wrong native export')
    review['compare_readback'](copy.read_bytes(), patch)
    if actions:
        log, = root.glob(stem + '-[0-9]*.jsonl')
        request = json.loads(log.read_text().splitlines()[-3])['request']['params']['arguments']['params']
        prior = actions[0]
        require(prior['verified'] is True and prior['write_attempted'] is False
                and prior['snapshot_hash'] == request['expected_snapshot']
                and all(prior[k] == request[k] for k in ('project_ref', 'instrument_ref', 'target_ref')),
                'Wrong edit authority')
        if operation == 'load':
            loaded = patch['loaded_preset']
            data = (root / (stem + '-input.acp')).read_bytes()
            require(loaded['origin'] == 'user' and loaded['preset_id'] == request['preset_id']
                    and loaded['sha256'] == hashlib.sha256(data).hexdigest()
                    and data.split(b'<perform>')[1].rstrip() == copy.read_bytes().split(b'<perform>')[1].rstrip(),
                    'Wrong user copy or changed native rows')
        else:
            return patch, prior, request['changes']
    return patch, None, None


def verify(root):
    base, _, _ = capture(root, 'neutral300', 'load')
    runs = [wheel['render'](root, 'neutral300', base, wheel['CENTER'])]
    controls = {}
    for i in (2, 3, 5, 6, 7):
        stem = f'cc{i}x300'
        control, _, _ = capture(root, stem, 'load')
        check_patch(base, control, f'native.5.{i}', True)
        runs.append(wheel['render'](root, stem, control, RIGHT if i == 5 else wheel['CENTER']))
        controls[i] = control

    previous = base
    body = wheel['polarity_copy'](root.parent / 'cc5x300118.acp', controls[5], True)
    for label, source, enabled, edit in [
            ('panFive300', FIVE, True, changes(MACRO, FIVE)),
            ('panFive300back', FIVE, True, None),
            ('uniFive300', FIVE, False, {KEY: False}),
            ('uniFive300back', FIVE, False, None),
            ('restore300', MACRO, True, {**changes(FIVE, MACRO), KEY: True})]:
        patch, prior, requested = capture(root, label, 'edit' if edit else 'read')
        require(FIVE in patch['route_sources'] and same(requested, edit), 'Wrong source availability or request')
        check_patch(base, patch, source, enabled)
        if edit:
            require(prior['sound_fingerprint'] == previous['sound_fingerprint'], 'Unexpected starting patch')
        else:
            path = wheel['session'](root, label, ['get_alchemy_state', 'get_alchemy_state', 'save'])[0]['project']['file_path']
            cycle(root, label[:-4], path)
            require(previous['sound_fingerprint'] == patch['sound_fingerprint']
                    and all(previous[k] and patch[k] and previous[k] != patch[k]
                            for k in ('project_ref', 'target_ref', 'instrument_ref')), 'Stale or changed recall')
        if source == FIVE:
            require(wheel['polarity_copy'](root.parent / (label + '118.acp'), patch, enabled) == body,
                    'More than polarity changed in the native patch')
        if enabled:
            expected = controls[5]['sound_fingerprint'] if source == FIVE else base['sound_fingerprint']
            require(patch['sound_fingerprint'] == expected, 'Direct edit differs from independent user copy')
        runs.append(wheel['render'](root, label, patch, RIGHT if source == FIVE else wheel['CENTER']))
        previous = patch
    require(len(set(runs)) == 11, 'Reused audio evidence')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    verify(parser.parse_args().directory)
    print('Verified five native probes, the macro control and five route captures.')
