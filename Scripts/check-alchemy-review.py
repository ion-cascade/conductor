"""Count saved values still under review without publishing patch contents.

Run after the two legacy Swift recall tests on the same independent copies.
These counts describe serialized fields, not control semantics or editability.
"""
import argparse
import csv
from collections import Counter, defaultdict
import hashlib
from pathlib import Path
import re
import runpy
import sys


coverage = runpy.run_path(str(Path(__file__).with_name('check-alchemy-coverage.py')))
DOCS = coverage['DOCS']
COLUMNS = ('Section', 'Native key', 'Installed files', 'Distinct installed values', 'Distinct exported values',
           'Same', 'Added', 'Changed', 'Removed', 'Absent', 'Different after reopening')


def fields(data, keys):
    values = defaultdict(list)
    section = None
    for line in data.decode('utf-8').splitlines():
        if line.startswith('<'):
            section = line.strip('<>')
            continue
        name, sep, value = line.partition(' = ')
        if sep and (section, name) in keys:
            values[section, name].append(value)
    return {key: tuple(items) for key, items in values.items()}


def check_saved_settings(data, report):
    """Check the other review rows without echoing location or user data."""
    private = {'DataLoc', 'PrsetLoc', 'UserData'}
    with (DOCS / 'alchemy-review.csv').open(newline='') as f:
        keys = {(r['Section'], r['Native key']) for r in csv.DictReader(f)
                if r['Section'] in ('alchemypreset', 'extensions')
                and not r['Native key'].startswith(('MIDI', 'Midi', 'HasMidiCC74'))
                and not r['Native key'].endswith('LegacySpectralNoiseGain')}
    if len(keys) != 49 or not isinstance(report, dict) or set(report) != {k for _, k in keys}:
        raise ValueError('Incomplete saved settings')
    raw = fields(data, keys)
    for section, key in keys:
        rows = raw.get((section, key), ())
        if len(rows) != 1:
            raise ValueError('Missing or duplicated setting ' + key)
        value, = rows
        if key in private:
            value = 'present' if value else 'empty'
        elif len(value) > 32 or not re.fullmatch(r'-?(?:0|[1-9][0-9]*)(?:[.][0-9]+)?', value):
            raise ValueError('Invalid numeric setting ' + key)
        if report[key] != value:
            raise ValueError('Saved setting mismatch for ' + key)


def rack_filter_rows(data):
    """Read type 5 setup independently of the automation field count."""
    sections = re.split(r'(?m)^<effects>\r?$', data.decode('utf-8'))
    if len(sections) == 1:
        return {}
    if len(sections) != 2:
        raise ValueError('Duplicate effects section')
    body = re.split(r'(?m)^<', sections[1], maxsplit=1)[0]
    rows = [row for row in body.splitlines() if row and not row.startswith(' ')]
    starts = [i for i, row in enumerate(rows) if row.startswith('EffectRack = ')]
    if [r for r in rows if r.startswith('NumEffects = ')] != [f'NumEffects = {len(starts)}']:
        raise ValueError('Unexpected effect count')
    result = {}
    occupied = set()
    for start, end in zip(starts, starts[1:] + [len(rows)]):
        block = rows[start:end]
        match = re.fullmatch(r'EffectRack = ([0-4])\nEffectSlot = ([0-9]|1[0-5])\nEffectType = (0|[1-9][0-9]*)',
                             '\n'.join(block[:3]))
        if not match or match.groups()[:2] in occupied:
            raise ValueError('Ambiguous effect slot')
        occupied.add(match.groups()[:2])
        rack, slot, effect = map(int, match.groups())
        if effect != 5:
            continue
        expected = ['FilCut', 'FilRes', 'FilDrive', 'FilMix', 'FilType', 'FilVer', 'FilFat']
        if (block[3:6] != ['ExtraData = n/a', 'AutomatableParams = 4', 'NonAutomatableParams = 3']
                or [r.partition(' = ')[0] for r in block[6:13]] != expected
                or any(r.partition(' = ')[0] in expected for r in block[13:])):
            raise ValueError('Unexpected rack filter layout')
        settings = dict(r.split(' = ', 1) for r in block[10:13])
        if (not re.fullmatch(r'0|[1-9][0-9]{0,18}', settings['FilType'])
                or int(settings['FilType']) >= 2**63
                or any(settings[key] not in ('0.000', '1.000') for key in ('FilVer', 'FilFat'))):
            raise ValueError('Invalid native rack filter setup')
        result[f'effects.{rack+1}.{slot+1}.type_5'] = settings
    return result


def check_rack_filters(data, state):
    filters = rack_filter_rows(data)
    if filters != state['rack_filter_settings']:
        raise ValueError('Rack filter settings differ from native export')
    expected = {}
    for prefix, saved in filters.items():
        number = int(saved['FilType'])
        if saved['FilVer'] == '0.000' and number in (0, 1, 4, 10, 12, 13, 15, 17, 21, 28, 29, 33, 34, 36):
            expected[prefix + '.FilType'] = number
    edits = {k: v for k, v in state['parameters'].items()
             if '.type_5.' in k and k.endswith(('.FilType', '.FilVer', '.FilFat'))}
    if edits != expected or any(type(v) is not int for v in edits.values()):
        raise ValueError('Unexpected editable rack filter settings')


def compare_readback(data, state):
    """Check raw fields in their own sections, including repeated source rows."""
    if 'rack_filter_settings' in state:
        check_rack_filters(data, state)
    if 'read_only_saved_settings' in state:
        check_saved_settings(data, state['read_only_saved_settings'])
    groups = {
        ('perform', 'read_only_performance'): ('PerCur', 'PerNum', 'PerOctav', 'PerTime', 'PerModWl'),
        ('morph', 'read_only_compatibility'): ('LegLogN', 'LegXfad'),
        ('source', 'read_only_compatibility'): ('SMorph', 'SIntKSw', 'SPCorMd'),
        ('extensions', 'read_only_midi_extensions'): (
            'MidiMonoMode', 'MidiMonoPitchbendRange', 'MIDICtrlA', 'MIDICtrlB',
            'MIDICtrlC', 'MIDICtrlD', 'MIDICtrlBipolar', 'HasMidiCC74AutoAssignment')
    }
    expected = {}
    for (section, report), keys in groups.items():
        for key in keys:
            value = state[report][key]
            if section in ('source', 'morph'):
                count = 4 if section == 'source' else 1
                if not isinstance(value, list) or len(value) != count:
                    raise ValueError('Unexpected number of native rows for ' + key)
                expected[section, key] = tuple(value)
            else:
                expected[section, key] = (value,)
    for n, source in enumerate('abcd', 1):
        expected['extensions', f'S{n}LegacySpectralNoiseGain'] = (state['read_only_spectral_noise_gain'][source],)
    # Preserve which occurrence owns a repeated source row. A duplicate
    # on A cannot compensate for a missing value on B.
    sources = re.split(r'(?m)^<source>\r?$', data.decode('utf-8'))[1:]
    if len(sources) != 4:
        raise ValueError('Expected four native source sections')
    for i, source in enumerate(sources):
        rows = re.split(r'(?m)^<', source, maxsplit=1)[0].splitlines()
        for key in groups['source', 'read_only_compatibility']:
            values = [row for row in rows if row.startswith(key + ' = ')]
            if values != [key + ' = ' + expected['source', key][i]]:
                raise ValueError('Source row mismatch for ' + key)
    if fields(data, expected.keys()) != expected:
        raise ValueError('Native export differs from read-only Alchemy values')


def inventory(keys):
    revisions, _ = coverage['reference_tables']()
    files = {}
    for group, name, _, _, digest in coverage['installed']():
        kind = 'bundled' if group == 'Bundled' else 'factory'
        relative = coverage['relative'](group, name)
        key = hashlib.sha256(f'{kind}/{relative}'.encode()).hexdigest()
        if revisions.pop(key, None) != digest or name in files:
            raise ValueError('Unexpected installed revision')
        base = (Path('/Applications/Logic Pro.app/Contents/Resources/Library.bundle')
                if kind == 'bundled' else Path.home() / 'Music/Logic Pro Library.bundle')
        data = (base / 'Plug-In Settings/Alchemy' / relative).read_bytes()
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError('Installed preset changed during review')
        files[name] = fields(data, keys)
    if revisions:
        raise ValueError('Missing installed revisions')
    return files


def pairs(directory, keys):
    guide = (DOCS / 'alchemy-legacy-recall.md').read_text()
    rows = re.findall(r'^\| (.+?) \| `([a-zA-Z0-9_-]+\.acp)` \| `([a-zA-Z0-9_-]+\.acp)` \|$', guide, re.M)
    if not rows or len(rows) != len(set(name for name, _, _ in rows)):
        raise ValueError('Missing or duplicate legacy preset')
    seen = set()
    result = {}
    for name, first, second in rows:
        copies = []
        for filename in (first, second):
            path = directory / filename
            if not path.is_file() or path.is_symlink() or path.stat().st_size > 8 * 1024 * 1024:
                raise ValueError('Invalid export for ' + name)
            data = path.read_bytes()
            digest = hashlib.sha256(data).digest()
            if digest in seen or not re.search(rb'^Version = 166\r?$', data, re.M):
                raise ValueError('Duplicate or invalid export for ' + name)
            seen.add(digest)
            copies.append(fields(data, keys))
        result[name] = copies
    return result


def summarize(keys, installed, exports):
    for key in sorted(keys):
        values = [item[key] for item in installed.values() if key in item]
        native = set()
        counts = Counter()
        for name, (first, reopened) in exports.items():
            before, after = installed[name].get(key), first.get(key)
            if after is not None:
                native.add(after)
            if after != reopened.get(key):
                counts['Different after reopening'] += 1
            elif after is None:
                counts['Absent' if before is None else 'Removed'] += 1
            elif before is None:
                counts['Added'] += 1
            else:
                counts['Same' if before == after else 'Changed'] += 1
        yield (*key, len(values), len(set(values)), len(native), *(counts[label] for label in COLUMNS[5:]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, help='Directory of independently verified legacy export pairs')
    args = parser.parse_args()
    with (DOCS / 'alchemy-section-coverage.csv').open(newline='') as f:
        keys = {(row['Section'], row['Native key']) for row in csv.DictReader(f) if row['Binding review'] == 'Review'}
    if not keys:
        raise ValueError('Missing review inventory')
    rows = list(summarize(keys, inventory(keys), pairs(args.directory, keys)))
    writer = csv.writer(sys.stdout, lineterminator='\n')
    writer.writerow(COLUMNS)
    writer.writerows(rows)


if __name__ == '__main__':
    main()
