"""Verify Add+Spec sources A+B (or explicitly A alone) against independent native ACP and AAZ copies.

Supply the original Mac home path even for offline checks. Only the explicit
local copies, sibling export directories and supplied WAVs are read. Never follow a media
path taken from a preset. A fresh analysis cannot certify prior equivalence.
"""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import runpy
import struct
import wave

inventory = runpy.run_path(str(Path(__file__).with_name('check-alchemy-field-inventory.py')))
pair = inventory['pair']
require = pair['require']


def analysis_digest(data, source):
    path, sep, payload = data[4:].partition(b'\0')
    require(data[:4] == b'AAZ\x14' and sep and payload and path == source.encode(),
            'Missing or mismatched embedded WAV')
    return hashlib.sha256(data).hexdigest()


def verify_copy(copy, state, home, originals, keys, project=None, *, transferred=False):
    require(state['verified'] is True and state['state'] == 'A'
            and state['verify_source'] == 'native_alchemy_save_copy', 'Unverified patch')
    rows, markers, _, name = pair['native_copy'](copy, allow_empty_tags=True)
    require(copy.stem == name and copy.suffix == '.acp', 'Wrong export name')
    folder = copy.with_suffix('')
    require(folder.is_dir() and not folder.is_symlink(), 'Missing independent analysis directory')
    sources = [i for i in markers if rows[i] == '<source>']
    require(len(sources) == 4 and set(state['samples']) == set(keys), 'Unexpected imported sources')
    identities = state.get('spectral_analysis_by_source', {})
    if originals is None:
        require(not identities, 'Expected original import')
    else:
        require(set(identities) == set(originals) == set(keys)
                and state['prior_analysis_equivalence'] == 'unverified', 'Missing analysis separation')
    observed, changes = {}, {}
    canonical = list(rows)
    zones = []
    for index, key in enumerate(keys):
        section = range(sources[index], sources[index + 1])

        def entry(field):
            found = [i for i in section if rows[i].startswith(field + ' = ')]
            require(len(found) == 1, 'Expected one ' + field)
            return found[0], rows[found[0]].partition(' = ')[2]

        src, source = entry('SFile')
        zone, path = entry('ZnFile')
        zones.append(zone)
        wav = PurePosixPath(source)
        require(source.startswith('~/Music/') and str(wav) == source and '..' not in wav.parts
                and wav.suffix == '.wav' and source == '~/Music/' + wav.name, 'Expected direct Music WAV')
        require(all(entry(f)[1] == '1' for f in ('SAdOn', 'SAdMode', 'SSpOn', 'SFmtAOn')),
                'Expected Add+Spec with formants')
        file = PurePosixPath(path)
        stems = [wav.stem] if originals is None else [wav.stem, originals[key]]
        require(str(file) == path and '..' not in file.parts and file.parent.name == name and file.name in
                [f'{name}{key.upper()}0000-{stem}-ASF.aaz' for stem in stems], 'Wrong analysis slot')
        local = folder / file.name
        require(local.is_file() and not local.is_symlink(), 'Missing independent analysis')
        data = local.read_bytes()
        digest = analysis_digest(data, source)
        observed[key] = digest
        if originals is not None:
            require(identities[key] == dict(packaged_analysis_sha256=originals[key],
                    fresh_analysis_sha256=digest, prior_analysis_equivalence='unverified'),
                    'Packaged or exported analysis changed')
            if project is not None:
                packaged = project / f'#init{key.upper()}0000-{wav.stem}-ASF.aaz'
                if transferred:
                    # A transfer creates hash-named copies. A matching #init
                    # file from a prior import cannot stand in for either one.
                    packaged = project / (originals[key] + '.aaz')
                require(packaged.is_file() and not packaged.is_symlink() and packaged.stat().st_nlink == 1,
                        'Missing independent project analysis')
                saved = packaged.read_bytes()
                require(analysis_digest(saved, source) == originals[key], 'Project analysis changed')
                # The header and embedded path are identical by construction.
                # A difference beyond them does not identify its acoustic effect.
                changes[key] = dict(packaged_bytes=len(saved), fresh_bytes=len(data),
                                    changed_positions=sum(x != y for x, y in zip(saved, data)),
                                    length_difference=len(data) - len(saved))
        canonical[src] = 'SFile = ' + str(home / source[2:])
        canonical[zone] = 'ZnFile = ' + str(home / 'Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/Analysis'
                                           / (digest + '.aaz'))
    inventory['engine_sources'](('\n'.join(canonical)).encode(), state)
    skip = {'Name', 'Author', 'PresetId', 'SrchAttr', 'SrchText', 'SrchCols', 'Browse1', 'Browse2'}
    header = canonical[:markers[1]]
    require(sum(row.startswith('Attribs = ') for row in header) == 1, 'Invalid browser tags')
    body = ['Attribs = ' if row == 'Attribs = 1' else row
            for row in header if row.partition(' = ')[0] not in skip] + canonical[markers[1]:]
    fingerprint = hashlib.sha256('\n'.join(body).strip().encode()).hexdigest()
    require(fingerprint == state['snapshot_hash'] == state['snapshot'], 'Native snapshot mismatch')
    data = copy.read_bytes()
    raw = data.rstrip(b' ')
    require(len(data) % 4 == 0 and len(data) - len(raw) < 4 and raw.endswith(b'\r\n')
            and data.decode().splitlines() == rows, 'Changed or malformed export')
    for zone in zones:
        marker = b'\r\n' + rows[zone].encode() + b'\r\n'
        require(raw.count(marker) == 1, 'Ambiguous zone')
        raw = raw.replace(marker, b'\r\nZnFile = \r\n')
    return observed, raw + b' ' * (-len(raw) % 4), changes


def pcm_record(wav, key):
    """Reproduce the Mac decoder's Float32 byte order for the two PCM16 fixture WAVs."""
    require(wav.is_file() and not wav.is_symlink(), 'Missing independent WAV')
    with wave.open(str(wav), 'rb') as source:
        channels, width, rate, frames = source.getparams()[:4]
        require(channels in (1, 2) and width == 2 and 0 < frames <= 32 * 1024 * 1024
                and source.getcomptype() == 'NONE' and rate > 0, 'Expected PCM16 fixture')
        audio = hashlib.sha256()
        for start in range(0, frames, 16384):
            count = min(16384, frames-start)
            data = source.readframes(count)
            require(len(data) == count * channels * 2, 'Truncated fixture')
            samples = struct.unpack(f'<{count * channels}h', data)
            for channel in range(channels):
                values = (s / 32768 for s in samples[channel::channels])
                audio.update(struct.pack(f'<{count}f', *values))
    rate_bits = struct.unpack('<Q', struct.pack('<d', rate))[0]
    return f'pcm1|{key}|0|{rate_bits}|{channels}|{frames}|'.encode() + audio.digest()


def check_audio(state, analyses, wavs, keys):
    require(len(wavs) == len(keys) and all(w.is_file() and not w.is_symlink() for w in wavs)
            and (len(keys) == 1 or not wavs[0].samefile(wavs[1])), 'Expected distinct input fixtures')
    digests = {}
    for key, wav in zip(keys, wavs):
        require(wav.name == state['samples'][key][0], 'Wrong WAV for source ' + key)
        record = pcm_record(wav, key) + f'aaz1|{key}|1|{analyses[key]}'.encode()
        digests[key] = hashlib.sha256(record).hexdigest()
    require(state['source_digests'] == digests, 'Source audio or analysis digest mismatch')
    ordered = '\n'.join(f'{key}={digests[key]}' for key in keys)
    require(state.get('sample_digest') == hashlib.sha256(ordered.encode()).hexdigest(),
            'Aggregate sample digest mismatch')


def compare(original, reopened, home, wavs, *, single=False, project=None, transfer=None):
    if transfer is not None:
        require(not single and project is not None, 'Transfer requires two sources and the destination project')
    keys = 'a' if single else 'ab'
    if project is not None:
        require(project.is_dir() and not project.is_symlink(), 'Missing project analysis folder')
    require(not original[0].samefile(reopened[0]), 'Reused copy')
    before, after = [json.loads(p.read_bytes()) for _, p in (original, reopened)]
    prior, first, _ = verify_copy(original[0], before, home, None, keys)
    fresh, second, changes = verify_copy(reopened[0], after, home, prior, keys, project,
                                         transferred=transfer is not None)
    pair['check_native_bytes'](first, second)
    check_audio(before, prior, wavs, keys)
    check_audio(after, fresh, wavs, keys)
    for field in ('parameters', 'routes'):
        require(pair['same_json'](before[field], after[field]), 'Changed ' + field)
    for field in ('project_ref', 'target_ref', 'instrument_ref'):
        require(before[field] and after[field] and before[field] != after[field], 'Reused ' + field)
    result = dict(original=prior, fresh=fresh, prior_analysis_equivalence='unverified')
    if transfer is not None:
        require(all(not transfer[0].samefile(path) for path in (original[0], reopened[0])), 'Reused transfer copy')
        loaded = json.loads(transfer[1].read_bytes())
        require(loaded.get('operation') == 'plugin.load_alchemy_preset'
                and loaded.get('recall_method') == 'portable_analysis_pair'
                and loaded.get('success') is True and loaded.get('write_attempted') is True,
                'Expected a verified portable pair load')
        analyses, middle, _ = verify_copy(transfer[0], loaded, home, prior, keys)
        check_audio(loaded, analyses, wavs, keys)
        pair['check_native_bytes'](first, middle)
        pair['check_native_bytes'](middle, second)
        require(analyses == fresh, 'Transfer analysis changed on reopen')
        for field in ('parameters', 'routes'):
            require(pair['same_json'](loaded[field], after[field]), 'Transfer changed ' + field)
        for field in ('project_ref', 'target_ref', 'instrument_ref'):
            require(loaded[field] and loaded[field] not in (before[field], after[field]), 'Reused transfer ' + field)
        result['transfer'] = analyses
    if project is not None:
        result['project_to_export'] = changes
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('home', type=PurePosixPath)
    parser.add_argument('--project-analyses', type=Path, help='Archived Alchemy Samples folder from the reopened project')
    parser.add_argument('--transfer-load', nargs=2, type=Path, metavar=('ACP', 'JSON'),
                        help='Verify an A+B portable load and the hash-named destination files after reopening')
    inputs = parser.add_mutually_exclusive_group(required=True)
    inputs.add_argument('--source-a', type=Path, help='Single-source fixture WAV. Requires an A-only export.')
    inputs.add_argument('--wavs', type=Path, nargs=2, metavar=('A', 'B'),
                        help='Explicit archived PCM16 inputs in source order')
    for stage in ('original', 'reopened'):
        parser.add_argument(stage, nargs=2, type=Path, help='Independent ACP and matching state JSON')
    args = parser.parse_args()
    print(json.dumps(compare(args.original, args.reopened, args.home, args.wavs or [args.source_a],
                             single=args.source_a is not None, project=args.project_analyses, transfer=args.transfer_load)))
