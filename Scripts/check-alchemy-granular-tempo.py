"""Audit an isolated synchronized Alchemy source with the one-second 220–1180 Hz sweep.

Supply baseline, edit and reopened groups of STATE ACP RENDER_LOG WAV. Keep the
exported CAF beside each ACP in Logic's original same-stem subdirectory.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import runpy
import struct
import tempfile
import wave

pair = runpy.run_path(str(Path(__file__).with_name('check-alchemy-factory-pair.py')))
review = runpy.run_path(str(Path(__file__).with_name('check-alchemy-review.py')))
require, same = pair['require'], pair['same_json']
# This Logic 13.0.1 ALAC copy decoded to the original mono PCM16 sweep at 48 kHz.
SWEEP_CAF = 'efd1c6a9cb105f179ed9d905288bde2eacf2e7250c519d9989932f5c6f37a2d5'
SWEEP_WAV = '8c7128b6c94cb4fb65a7f71f818413e6ae7a450b840ae8ef0ba706942640add0'
# The same sweep decoded as one channel of little-endian Float32.
SWEEP_PCM = bytes.fromhex('9a158732bce349dc51bd9acb0241266f6c81c377415a0b2374dca200be6c174a')


def check_sample_identity(state, source):
    # Mirror AlchemySampleReadback.pcmRecord for the source and its one zone.
    rate, = struct.unpack('<Q', struct.pack('<d', 48000.0))
    records = b''.join(f'pcm1|{source}|{role}|{rate}|1|48000|'.encode() + SWEEP_PCM for role in (0, 1))
    digest = hashlib.sha256(records).hexdigest()
    total = hashlib.sha256(f'{source}={digest}'.encode()).hexdigest()
    require(state['source_digests'] == {source: digest} and state['sample_digest'] == total,
            'Decoded sweep does not match the selected source')


def check_transfer(files, name):
    original, packaged = files
    require(not original.samefile(packaged), 'Reused original as packaged media')
    for path in files:
        require(path.name == name and hashlib.sha256(path.read_bytes()).hexdigest() == SWEEP_WAV,
                'Unexpected sweep transfer')


def native(path, state, source, project, transfer=None, *, mode=None):
    check_sample_identity(state, source)
    data = path.read_bytes()
    lines = data.decode().splitlines()
    samples = state['samples']
    require(set(samples) == {source} and len(samples[source]) == 2, 'Expected a single source and zone')
    name, zone = samples[source]
    require(name == zone and re.fullmatch(r'[A-Za-z0-9_-]+[.]wav', name), 'Unexpected sample names')
    project = Path(project)
    require(project.is_absolute() and project.parts[:2] == ('/', 'Users') and len(project.parts) >= 5,
            'Expected a project inside a Mac user directory')
    home = Path(*project.parts[:3])
    packaged = project / 'Media/Alchemy Samples' / name
    original = packaged
    if transfer:
        check_transfer(transfer, name)
        original = home / 'Music' / name
    caf = path.with_suffix('') / Path(name).with_suffix('.caf')
    require(hashlib.sha256(caf.read_bytes()).hexdigest() == SWEEP_CAF, 'Wrong granular sweep')
    copy = project.parent / path.stem / caf.name
    check_file_owners(lines)
    for key, expected in [('SFile', original), ('ZnFile', copy)]:
        indices = [i for i, line in enumerate(lines) if line.startswith(key + ' = ')]
        require(len(indices) == 4, 'Expected one sample zone per source')
        for owner, index in zip('abcd', indices):
            value = '~/' + str(expected.relative_to(home)) if owner == source else ''
            require(lines[index] == key + ' = ' + value, 'Wrong sample location or owner')
            if owner == source:
                lines[index] = key + ' = ' + str(original)
    check_isolation(lines, source, mode='0' if mode is None else mode)
    # Logic names each lossless zone copy after that export. Reconstruct the
    # same project sample paths used by AlchemySampleReadback before hashing.
    with tempfile.TemporaryDirectory() as folder:
        canonical = Path(folder) / 'canonical.acp'
        canonical.write_text('\n'.join(lines))
        _, _, sound, title = pair['native_copy'](canonical, allow_empty_tags=True)
    require(title == path.stem and sound == state['sound_fingerprint'], 'Wrong native sound')
    review['compare_readback'](data, state)
    # Only the first save may move this exact WAV into the project.
    # Fingerprint the actual originating path before comparing relocated rows.
    if transfer:
        for key in ('SFile', 'ZnFile'):
            index = lines.index(key + ' = ' + str(original))
            lines[index] = key + ' = ' + str(packaged)
    return comparison_rows(lines, source, mode=mode)


def check_file_owners(lines):
    structure = []
    for row in lines:
        if row in ('<source>', '<zone>'):
            structure.append(row)
        elif row.startswith(('SFile = ', 'ZnFile = ')):
            structure.append(row.partition(' = ')[0])
    require(structure == ['<source>', 'SFile', '<zone>', 'ZnFile'] * 4, 'Misplaced sample row')


def check_isolation(lines, source, *, mode='0'):
    require(mode in ('0', '1'), 'Unexpected mode')
    sections = [i for i, row in enumerate(lines) if row == '<source>']
    require(len(sections) == 4, 'Expected four sources')
    for owner, start in zip('abcd', sections):
        end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith('<')), len(lines))
        expected = {'SOn': '1' if owner == source else '0'}
        if owner == source:
            expected.update(SGrOn='1', SGrMode=mode, SGrRTim='0.0000', SGrRPan='0.0000',
                            SAdOn='0', SVAOn='0', SNsOn='0', SSpOn='0')
        for key, value in expected.items():
            rows = [r for r in lines[start+1:end] if r.startswith(key + ' = ')]
            require(rows == [key + ' = ' + value], 'Unexpected native ' + owner + '.' + key)
    sync = 'S' + str('abcd'.index(source) + 1) + 'GrSync'
    require([r for r in lines if r.startswith(sync + ' = ')] == [sync + ' = 1'], 'Sync disabled')


def comparison_rows(lines, source, *, mode=None):
    # Retain opaque and inactive rows. The export name and default browser
    # attribute can change on save. Ignore only trailing file padding.
    section = None
    key = source.upper() + '-SSTempo'
    slot = -1
    found = False
    body = []
    for line in lines:
        if line.startswith('<'):
            section = line
        if section == '<alchemypreset>':
            if line.startswith('Name = '):
                continue
            if line == 'Attribs = 1':
                line = 'Attribs = '
        if line == '<source>':
            slot += 1
        if mode is not None:
            if section == '<source>' and slot == 'abcd'.index(source) and line.startswith('SGrMode = '):
                require(not found and line == 'SGrMode = ' + mode, 'Missing or ambiguous source mode')
                found = True
                line = 'SGrMode'
        elif line.startswith(key + ' = '):
            require(not found and section == '<extensions>', 'Ambiguous tempo row')
            found = True
            line = key
        body.append(line)
    require(found, 'Missing mode row' if mode is not None else 'Missing tempo row')
    return '\n'.join(body).rstrip()



def note_bands(wav, expected_pcm):
    import numpy as np
    with wave.open(str(wav)) as f:
        require(f.getparams()[:4] == (2, 3, 48000, 384000), 'Unexpected bounce format')
        raw = f.readframes(384000)
    require(hashlib.sha256(raw).hexdigest() == expected_pcm, 'Bounce changed during analysis')
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 3).astype(np.int32)
    signed = (b[:, 0] | b[:, 1] << 8 | b[:, 2] << 16) << 8
    notes = (signed / 2147483648.).reshape(8, 10, 4800, 2)[:, :5]
    power = (np.abs(np.fft.rfft(notes * np.hanning(4800)[None, None, :, None], axis=2)) ** 2).mean(axis=3)
    require((power.max(axis=2) > 0).all(), 'Silent note window')
    return (10 * power.argmax(axis=2)).tolist()


def validate(states, source, metrics, bands, *, mode_roundtrip=False):
    root = 'source.' + source + '.'
    count = 4 if mode_roundtrip else 3
    require(len(states) == len(metrics) == len(bands) == count, 'Missing capture or audio measurement')
    base, edit, back = states[:3]
    key = root + ('granular.mode' if mode_roundtrip else 'SSTempo')
    require(set(base['source_digests']) == {source} and base['source_digests'][source]
            and base['sample_digest'], 'Missing source identity')
    expected = {root + 'granular.' + k: v for k, v in
                [('enabled', True), ('mode', '0'), ('sync', True), ('random_time', 0), ('random_pan', 0)]}
    expected.update({'source.' + s + '.enabled': s == source for s in 'abcd'})
    require(all(same(base['parameters'][k], v) for k, v in expected.items()), 'Wrong granular setup')
    for i, state in enumerate(states):
        operation = 'get_alchemy_state' if i == 2 else 'edit_alchemy_patch'
        require(state['operation'] == 'plugin.' + operation and state['verified'] is True
                and state['success'] is True and state['state'] == 'A'
                and state['write_attempted'] is (i != 2)
                and state['verify_source'] == 'native_alchemy_save_copy', 'Unverified capture')
        target = ('0', '1', '1', '0')[i] if mode_roundtrip else (0.5 if i else 0)
        require(same(state['parameters'], {**base['parameters'], key: target}), 'Unexpected edit')
        for field in ('routes', 'source_digests', 'sample_digest', 'samples'):
            require(same(state[field], base[field]), 'Changed ' + field)
    for field in ('project_ref', 'instrument_ref', 'target_ref'):
        require(edit[field] and back[field] and edit[field] != back[field], 'Stale ' + field)
    require(base['sound_fingerprint'] != edit['sound_fingerprint'] == back['sound_fingerprint'],
            'Sound did not persist')
    require(metrics[0]['pcm'] != metrics[1]['pcm'] == metrics[2]['pcm'], 'Audio did not persist')
    if mode_roundtrip:
        require(states[3]['sound_fingerprint'] == base['sound_fingerprint']
                and metrics[3]['pcm'] == metrics[0]['pcm'], 'Reset did not restore sound and audio')
        require(bands[0] == bands[3] and bands[1] == bands[2]
                and all(len(notes) == 8 and all(len(b) == 5 for b in notes) for notes in bands)
                and all(a != b for a, b in zip(bands[0], bands[1])), 'Inconsistent mode response')
        return
    for i, notes in enumerate(bands):
        expected_hz = [120, 130, 130, 140, 180] if i else [140, 160, 220, 270, 330]
        require(notes == [expected_hz] * 8, 'Unexpected sweep trajectory')


def audit(groups, source, transfer=None, *, mode_roundtrip=False):
    count = 4 if mode_roundtrip else 3
    require(len(groups) == count and source in tuple('abcd'), 'Expected a complete set of captures for one source')
    for column in zip(*groups):
        require(len({(p.stat().st_dev, p.stat().st_ino) for p in column}) == count, 'Reused input')
    states, metrics, bands, bodies = [], [], [], []
    runs, projects, names = set(), set(), set()
    for state_file, copy, log, wav in groups:
        state = json.loads(state_file.read_text())
        records = [json.loads(line) for line in log.read_text().splitlines()]
        project, run, peak = pair['check_render'](state, records, wav)
        require(run and run not in runs, 'Repeated or missing render')
        runs.add(run)
        projects.add(project)
        mode = ('0', '1', '1', '0')[len(states)] if mode_roundtrip else None
        bodies.append(native(copy, state, source, project, transfer if not states else None, mode=mode))
        audio = pair['audio'](wav)
        require(abs(audio['peak_dbfs'] - peak) <= .001 and not pair['near_silent'](audio), 'Invalid render')
        job, = records[3]['response']['result']['structuredContent']['projects']
        artifact, = job['artifacts']
        ratio = artifact['evidence']['silence_ratio']
        require(type(ratio) in (float, int) and ratio == pair['silence_ratio'](audio), 'Wrong silence ratio')
        names.add(copy.stem)
        states.append(state)
        metrics.append(audio)
        bands.append(note_bands(wav, audio['pcm']))
    require(len(projects) == 1 and len(names) == count, 'Project changed or native copy reused')
    require(len(set(bodies)) == 1, 'Unrelated native row changed')
    validate(states, source, metrics, bands, mode_roundtrip=mode_roundtrip)
    return dict(source=source, parameters=len(states[0]['parameters']), pcm=[a['pcm'] for a in metrics],
                dominant_hz_per_100ms=[notes[0] for notes in bands])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', choices=list('abcd'))
    parser.add_argument('--transfer', nargs=2, type=Path, metavar=('ORIGINAL_WAV', 'PACKAGED_WAV'),
                        help='Verify a baseline sweep copied from Music into the project on first save')
    for stage in ('base', 'edit', 'back'):
        parser.add_argument(stage, nargs=4, type=Path, metavar=stage.upper(),
                            help='State JSON, independent ACP, render JSONL and stereo WAV')
    parser.add_argument('--mode-reset', nargs=4, type=Path, metavar='RESET',
                        help='Verify granular → sampler → reopened sampler → granular with reset JSON, ACP, log and WAV')
    args = parser.parse_args()
    groups = [args.base, args.edit, args.back]
    if args.mode_reset:
        groups.append(args.mode_reset)
    print(json.dumps(audit(groups, args.source, args.transfer, mode_roundtrip=bool(args.mode_reset)), indent=2))
