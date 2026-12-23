"""Audit replacement of stored factory wheel settings on the disposable Wheel Probe track."""
import argparse
import hashlib
import json
from pathlib import Path
import runpy

scripts = Path(__file__).parent
wheel = runpy.run_path(str(scripts / 'check-alchemy-wheel.py'))
review = runpy.run_path(str(scripts / 'check-alchemy-review.py'))
coverage = runpy.run_path(str(scripts / 'check-alchemy-coverage.py'))
pair, require, same, key = (wheel[k] for k in ('pair', 'require', 'same', 'TARGET'))
CASES = {18: 'Spring Boing', 19: 'Harmonies', 21: 'Uncertain Voices', 23: 'Angle Of Elevation',
         24: 'Droplet Harp', 25: 'Sun Setting in Bora Bora', 26: 'Europa X-12', 27: 'Antique Oriental'}


def check_change(index, original, edited, reopened):
    require(index in CASES, 'Unknown stored assignment')
    for patch, expected in [(original, index), (edited, 0), (reopened, 0)]:
        require(same(patch['parameters'][key], expected)
                and patch['read_only_performance']['PerModWl'] == str(expected)
                and patch['units'][key] == 'native_index'
                and same(patch['choices'][key], list(range(16)) + [17]), 'Wrong wheel setting or choices')
    require(original['sound_fingerprint'] != edited['sound_fingerprint']
            and edited['sound_fingerprint'] == reopened['sound_fingerprint'], 'Unexpected sound fingerprint')
    for patch in (edited, reopened):
        require(same(patch['parameters'], {**original['parameters'], key: 0})
                and same(patch['read_only_performance'], {**original['read_only_performance'], 'PerModWl': '0'}),
                'More than the assignment changed')
        for prop in ('routes', 'source_digests', 'sample_digest', 'read_only_saved_settings', 'read_only_effect_settings'):
            require(same(patch[prop], original[prop]), 'Changed ' + prop)
    for prop in ('project_ref', 'target_ref', 'instrument_ref'):
        require(edited[prop] and reopened[prop] and edited[prop] != reopened[prop], 'Stale ' + prop)


def check_copies(paths, states, index):
    # Compare the entire sound, including unbound rows, after substituting only
    # the assignment. Header metadata is handled by the factory fingerprint.
    pair['check_midi_copies'](states[1:], paths[1:])
    for path, state in zip(paths, states):
        review['compare_readback'](path.read_bytes(), state)
        _, _, sound, name = pair['native_copy'](path)
        require(sound == state['sound_fingerprint'] and name == path.stem, 'Wrong independent native copy')

    def body(path):
        _, markers, _, _ = pair['native_copy'](path)
        # Logic pads the last line with spaces to a word boundary.
        return path.read_text(encoding="utf-8").rstrip(" ").splitlines()[markers[1]:]

    before = body(paths[0])
    old = 'PerModWl = ' + str(index)
    require(before.count(old) == 1, 'Missing original wheel row')
    before[before.index(old)] = 'PerModWl = 0'
    require(before == body(paths[1]) == body(paths[2]), 'Other native rows changed')


def verify(root, index):
    stem = f'replace{index}x291'
    read = 'get_alchemy_state'
    commands = [read, 'list_alchemy_presets', 'initialize_alchemy', 'load_alchemy_preset',
                'edit_alchemy_patch', read, 'save']
    info, initial, listing, initialized, loaded, edited, closed, saved = wheel['session'](root, stem, commands)
    after, reopened, end, final = wheel['session'](root, stem + 'back', [read, read, 'save'])
    preset = loaded['loaded_preset']
    revisions, pins = coverage['reference_tables']()
    location = hashlib.sha256(f"factory/{preset['category']}/{preset['name']}.acp".encode()).hexdigest()
    require(preset['origin'] == 'factory' and loaded['preset'] == preset['name'] == CASES[index]
            and revisions[location] == preset['sha256'] and pins[preset['sha256']] == loaded['sound_fingerprint']
            and initialized['initialized'] is True and listing['verified'] is True, 'Wrong factory load')
    path, = root.glob(stem + '-[0-9]*.jsonl')
    requests = [json.loads(line)['request']['params']['arguments']['params'] for line in path.read_text().splitlines()[1:]]
    matches = [row for row in listing['presets'] if row['preset_id'] == preset['preset_id']]
    require(len(matches) == 1 and all(matches[0][k] == preset[k] for k in ('name', 'category', 'origin')),
            'Ambiguous or mismatched catalogue item')
    require(requests[3]['confirmed'] is True and requests[4]['preset_id'] == preset['preset_id']
            and same(requests[5]['changes'], {key: 0}), 'Unexpected replacement request')
    for request, prior in zip(requests[3:6], [initial, initialized, loaded]):
        require(prior['project_ref'] == info['project']['project_ref']
                and prior['target_ref'] == info['tracks']['rows'][2]['track_ref']
                and request['expected_snapshot'] == prior['snapshot_hash']
                and all(request[k] == prior[k] for k in ('project_ref', 'target_ref', 'instrument_ref')),
                'Wrong edit authority')
    for session, patch, closing, save in [(info, edited, closed, saved), (after, reopened, end, final)]:
        require(patch['project_ref'] == session['project']['project_ref']
                and patch['target_ref'] == session['tracks']['rows'][2]['track_ref']
                and closing['editor_closed'] is True and closing['snapshot_hash'] == patch['snapshot_hash']
                and save['verified'] is True, 'Wrong target, close or save')
    for patch, operation in [(initial, read), (initialized, 'initialize_alchemy'), (loaded, 'load_alchemy_preset'),
                             (edited, 'edit_alchemy_patch'), (closed, read), (reopened, read), (end, read)]:
        require(patch['operation'] == 'plugin.' + operation and patch['write_attempted'] is (operation != read),
                'Unexpected operation on Wheel Probe')
        require(patch['success'] is True and patch['verified'] is True and patch['state'] == 'A'
                and patch['verify_source'] == 'native_alchemy_save_copy', 'Unverified native read')
    before, save, close, opened = wheel['session'](root, stem + '-save', ['save', 'close', 'open'])
    ready, = wheel['session'](root, stem + '-ready', [])
    require(all(action['success'] is True for action in (save, close, opened))
            and before['project']['file_path'] == opened['path'] == ready['project']['file_path']
            and ready['project']['project_epoch'] > before['project']['project_epoch'], 'No verified reopen')
    check_change(index, loaded, edited, reopened)
    paths = [root.parent / (stem + suffix + '118.acp') for suffix in ('before', '', 'back')]
    check_copies(paths, [loaded, edited, reopened], index)
    runs, metrics = [], []
    for label, patch in [(stem, edited), (stem + 'back', reopened)]:
        wav, = root.glob(label + '-[0-9]*.wav')
        audio = pair['audio'](wav)
        require(not pair['near_silent'](audio), 'Near-silent bounce')
        runs.append(wheel['render'](root, label, patch, audio['pcm']))
        run = wheel['session'](root, label + 'audio', ['export_track_midi', 'inspect_session', 'export_run'])[-1]
        evidence = run['projects'][0]['artifacts'][0]['evidence']
        require(evidence['silence_ratio'] == pair['silence_ratio'](audio), 'Wrong silent frame ratio')
        metrics.append(audio)
    return runs, metrics, pair['differences'](*metrics)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    args = parser.parse_args()
    seen = set()
    failed = False
    for index, name in CASES.items():
        runs, metrics, differences = verify(args.directory, index)
        require(all(runs) and len(set(runs) - seen) == 2, 'Reused wheel render')
        seen.update(runs)
        print(index, name, [round(m['rms'], 3) for m in metrics], differences)
        failed |= bool(differences)
    raise SystemExit(int(failed))
