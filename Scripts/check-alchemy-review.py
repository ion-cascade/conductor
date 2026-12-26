"""Count saved values still under review without publishing patch contents.

Run after the two legacy Swift recall tests on the same independent copies.
These counts describe serialized fields, not control semantics or editability.
"""
import argparse
import csv
from collections import Counter, defaultdict
import hashlib
import json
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
    # The raw saved settings include the sixteen rows that now have direct bindings.
    keys.update(('extensions', f'{source}-{suffix}') for source in 'ABCD' for suffix in ('End', 'GrTDel', 'GrTInt', 'SSTempo'))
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


def check_source_timing(settings, parameters):
    """Match each exposed control to its own source in the independent export."""
    bindings = {f'source.{source}.{name}': f'{source.upper()}-{key}' for source in 'abcd'
                for name, key in [('end', 'End'), ('granular.GrTDel', 'GrTDel'), ('granular.GrTInt', 'GrTInt')]}
    if not isinstance(parameters, dict):
        raise ValueError('Invalid source timing parameters')
    tempo = {f'source.{s}.SSTempo': f'{s.upper()}-SSTempo' for s in 'abcd'}
    if tempo.keys() & parameters.keys():
        bindings.update(tempo)
    if not bindings.keys() & parameters.keys():
        return  # Older readbacks predate editable source timing.
    if settings.get('HasExtraLoopAndTempoParameters') != '1' or settings.get('LegacyCRStartEnd') != '0':
        raise ValueError('Unexpected source timing layout')
    for name, key in bindings.items():
        value = parameters.get(name)
        places = 8 if name in tempo else 4
        if (type(value) not in (float, int) or not 0 <= value <= 1
                or settings.get(key) != f'{value:.{places}f}' or float(settings[key]) != value):
            raise ValueError('Source timing mismatch for ' + name)


def filter_value(rows, destination, sources):
    """Decode the four native controls and their ordered depth routes."""
    lines = iter(rows)

    def take(key, indent):
        prefix = '  ' * indent + key + ' = '
        row = next(lines, '')
        if not row.startswith(prefix):
            raise ValueError('Unexpected rack filter route row')
        return row[len(prefix):]

    def index(key, indent):
        value = take(key, indent)
        if not re.fullmatch(r'0|[1-9][0-9]{0,4}', value) or int(value) > 65535:
            raise ValueError('Invalid rack filter route index')
        return int(value)

    def source(kind, number):
        raw = f'native.{kind}.{number}'
        modules = {1: 'lfo', 2: 'envelope', 3: 'mseg', 4: 'sequencer', 6: 'macro', 7: 'envelope_follower'}
        if kind in modules and number < (8 if kind == 6 else 16):
            name = f'{modules[kind]}.{number+1}'
            if name in sources:
                return name
        return raw

    def decode(key, target, level):
        fields = take(key, level).split(' ')
        if len(fields) not in (1, 3) or not re.fullmatch(r'0[.][0-9]{4}|1[.]0000', fields[0]):
            raise ValueError('Invalid rack filter value')
        value = float(fields[0])
        routes = []
        if len(fields) == 3:
            if (level >= 8 or not re.fullmatch(r'-?[0-9]+[.][0-9]{4}', fields[1])
                    or not re.fullmatch(r'[1-9][0-9]?', fields[2]) or int(fields[2]) > 64):
                raise ValueError('Invalid rack filter modulation')
            for _ in range(int(fields[2])):
                kind = index('Type', level + 1)
                number = index('Id', level + 1)
                mapping = index('ModMap', level + 1)
                depth, nested = decode('Depth', 'depth', level + 1)
                route = dict(source=source(kind, number), destination=target,
                             mod_map=mapping, depth_unit='normalized', depth=depth)
                if nested:
                    route['depth_routes'] = nested
                routes.append(route)
        return int(value) if value.is_integer() else value, routes

    result = decode(destination.split('.')[-1], destination, 0)
    if next(lines, None) is not None:
        raise ValueError('Unexpected extra rack filter routing')
    return result


EFFECT_LAYOUTS = {
    22: (['CoPAttck', 'CoPRelse', 'CoPThrsh', 'CoPRatio', 'CoPIGain', 'CoPOGain'], ['CoPBasMd']),
    23: (['WSMix', 'WSPrGain', 'WSPrFreq', 'WSPoGain', 'WSPoFreq'], ['WSPrRoll', 'WSPoRoll', 'WsBipolr']),
}
SETUP_NAMES = {name for _, names in EFFECT_LAYOUTS.values() for name in names}


def effect_settings(block, effect, offsets):
    keys = [line.partition(' = ')[0] for line in block[6:]]
    present = SETUP_NAMES.intersection(keys)
    if effect not in EFFECT_LAYOUTS:
        if present:
            raise ValueError('Setup in wrong effect')
        return None
    controls, setup = EFFECT_LAYOUTS[effect]
    counts = ['ExtraData = n/a', f'AutomatableParams = {len(controls)}', f'NonAutomatableParams = {len(setup)}']
    if not present and block[5:6] != counts[2:]:
        return None
    size = len(controls) + len(setup)
    if (block[3:6] != counts or keys[:size] != controls + setup
            or (SETUP_NAMES | set(controls)).intersection(keys[size:])):
        raise ValueError('Unexpected effect setup layout')
    saved = {}
    for i, key in enumerate(setup, 6 + len(controls)):
        value = block[i].partition(' = ')[2]
        if offsets[i + 1] != offsets[i] + 1 or not re.fullmatch(r'0[.][0-9]{3}|1[.]000', value):
            raise ValueError('Invalid effect setup row')
        saved[key] = value
    return saved


def check_wave_controls(data, settings, state):
    sections = re.split(r'(?m)^<waveshaperenv>\r?$', data.decode('utf-8'))[1:]
    blocks = [re.split(r'(?m)^<', s, maxsplit=1)[0].splitlines() for s in sections]
    expected = {}
    for slot in list(settings):
        if not slot.endswith('.type_23'):
            continue
        _, rack, index, _ = slot.split('.')
        key = f'WaveshaperEnvR{int(rack)-1}S{int(index)-1} = '
        matches = [(b, i) for b in blocks for i, row in enumerate(b) if row.startswith(key)]
        if len(matches) != 1:
            continue
        block, start = matches[0]
        if block[start] != key + '3 2' or start + 3 >= len(block):
            continue
        for axis, name in enumerate(('positions', 'levels', 'curves'), 1):
            vector = block[start + axis]
            if not re.fullmatch(r'(?:(?:0[.][0-9]{8}|1[.]00000000)\t){3}', vector):
                raise ValueError('Malformed waveshaper vector')
            points = [float(n) for n in vector.split()]
            if axis == 1 and not (points[0] == 0 < points[1] < points[2] == 1):
                raise ValueError('Invalid waveshaper positions')
            expected[slot + '.' + name] = ([int(n) if n.is_integer() else n for n in points], 'normalized_points')
        for name, raw in settings.pop(slot).items():
            if name == 'WsBipolr':
                if raw not in ('0.000', '1.000'):
                    raise ValueError('Invalid waveshaper polarity')
                expected[slot + '.' + name] = (raw == '1.000', 'bool')
            else:
                n = float(raw)
                expected[slot + '.' + name] = (int(n) if n.is_integer() else n, 'normalized')
    actual = {k for k in state['parameters'] if k.rsplit('.', 1)[-1] in SETUP_NAMES
              or ('.type_23.' in k and k.endswith(('.positions', '.levels', '.curves')))}
    if actual != set(expected):
        raise ValueError('Unexpected editable effect settings')
    for key, (value, unit) in expected.items():
        if (json.dumps(state['parameters'][key]) != json.dumps(value) or state['units'].get(key) != unit
                or key in state['route_destinations']):
            raise ValueError('Waveshaper control mismatch for ' + key)


def check_effect_settings(data, state):
    expected = {}
    rack_filter_rows(data, saved_effects=expected)
    check_wave_controls(data, expected, state)
    if state['read_only_effect_settings'] != expected:
        raise ValueError('Effect settings differ from native export')


def rack_filter_rows(data, controls=None, saved_effects=None):
    """Read effect setup independently of the automation field count."""
    sections = re.split(r'(?m)^<effects>\r?$', data.decode('utf-8'))
    if len(sections) == 1:
        return {}
    if len(sections) != 2:
        raise ValueError('Duplicate effects section')
    body = re.split(r'(?m)^<', sections[1], maxsplit=1)[0]
    raw = [row for row in body.splitlines() if row]
    offsets = [i for i, row in enumerate(raw) if not row.startswith(' ')]
    rows = [raw[i] for i in offsets]
    offsets.append(len(raw))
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
        if saved_effects is not None:
            saved = effect_settings(block, effect, offsets[start:end + 1])
            if saved is not None:
                saved_effects[f'effects.{rack+1}.{slot+1}.type_{effect}'] = saved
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
        prefix = f'effects.{rack+1}.{slot+1}.type_5'
        result[prefix] = settings
        if any(offsets[i+1] != offsets[i] + 1 for i in range(start+10, start+13)):
            raise ValueError('Unexpected routing on rack filter setup')
        if controls is not None:
            for i, key in enumerate(expected[:4], start+6):
                controls[prefix + '.' + key] = raw[offsets[i]:offsets[i+1]]
    return result


def check_rack_filters(data, state):
    controls = {}
    filters = rack_filter_rows(data, controls)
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

    check_filter_values(controls, state)


def check_filter_values(controls, state):
    actual_keys = {key for key in state['parameters'] if '.type_5.' in key
                   and key.endswith(('.FilCut', '.FilRes', '.FilDrive', '.FilMix'))}
    if actual_keys != set(controls):
        raise ValueError('Rack filter controls belong to different slots')
    expected_routes = []
    for key, rows in sorted(controls.items()):
        value, routes = filter_value(rows, key, state['route_sources'])
        actual = state['parameters'].get(key)
        if type(actual) not in (int, float) or actual != value or state['units'].get(key) != 'normalized':
            raise ValueError('Rack filter control mismatch for ' + key)
        expected_routes.extend(routes)
    observed = [r for r in state['routes'] if '.type_5.' in r['destination']]
    if json.dumps(expected_routes, sort_keys=True) != json.dumps(observed, sort_keys=True):
        raise ValueError('Rack filter routes differ from native export')


def check_controller_bipolar(state):
    key = 'midi.controller_bipolar'
    value = state.get('parameters', {}).get(key)
    header = state.get('read_only_midi_extensions')
    if not (type(value) is bool and isinstance(header, dict)
            and header.get('MIDICtrlBipolar') == ('1' if value else '0')
            and state.get('units', {}).get(key) == 'bool'
            and key not in state.get('choices', {})
            and key not in state.get('route_destinations', [])):
        raise ValueError('Inconsistent MIDI controller polarity')


def check_performance_time(state):
    key = 'performance.time'
    value = state.get('parameters', {}).get(key)
    header = state.get('read_only_performance')
    if not (type(value) in (int, float) and 0 <= value <= 1
            and isinstance(header, dict) and header.get('PerTime') == f'{value:.3f}'
            and float(header['PerTime']) == value
            and state.get('units', {}).get(key) == 'normalized'
            and key not in state.get('choices', {})):
        raise ValueError('Inconsistent performance time')


def check_playback_flags(data, report):
    """Compare each native playback flag within its own section occurrence."""
    layout = {
        'alchemypreset': ('LegSpGai', 'LegBtRed', 'LegPorta', 'LegClip', 'LegSpVol',
                          'LegArpSu', 'LegAdGai', 'LegGrFB', 'LegEfAmp'),
        'arp': ('LegArpKl', 'LegV1Arp'),
        'morph': ('LegLogN', 'LegXfad', 'LegMorph', 'LegPchMr'),
        'source': ('SMorph', 'SIntKSw', 'SPCorMd'),
        'lfo': ('LegLfoRG', 'LegLfRGS'),
    }
    owners = {key: section for section, keys in layout.items() for key in keys}
    fixed = {'LegLogN': ('0.000',), 'LegXfad': ('0.000',), 'SIntKSw': ('0.0000',)}
    sections = defaultdict(list)
    current = None
    for line in data.decode('utf-8').splitlines():
        if line.startswith('<'):
            current = line[1:-1] if line.endswith('>') else None
            if current in layout or current == 'modulators':
                sections[current].append({})
            continue
        key, sep, value = line.partition(' = ')
        if key not in owners and key != 'LfoNum':
            continue
        if not sep or current != owners.get(key, 'modulators') or key in sections[current][-1]:
            raise ValueError('Duplicate or misplaced playback row ' + key)
        if key in owners and value not in fixed.get(key, ('0', '1')):
            raise ValueError('Invalid playback flag ' + key)
        sections[current][-1][key] = value

    count = len(sections['lfo'])
    if not 1 <= count <= 64 or sections['modulators'] != [{'LfoNum': str(count)}]:
        raise ValueError('LFO count differs from native sections')
    expected = {}
    for section, keys in layout.items():
        rows = sections[section]
        if len(rows) != {'source': 4, 'lfo': count}.get(section, 1) or any(set(row) != set(keys) for row in rows):
            raise ValueError('Incomplete playback flags in ' + section)
        for key in keys:
            expected[key] = [row[key] for row in rows]
    if report != expected:
        raise ValueError('Playback flags differ from native export')


def compare_readback(data, state):
    """Check raw fields in their own sections, including repeated source rows."""
    if 'read_only_effect_settings' in state:
        check_effect_settings(data, state)
    if 'rack_filter_settings' in state:
        check_rack_filters(data, state)
    if 'read_only_saved_settings' in state:
        check_saved_settings(data, state['read_only_saved_settings'])
    check_source_timing(state.get('read_only_saved_settings', {}), state.get('parameters', {}))
    check_playback_flags(data, state.get('read_only_compatibility'))
    groups = {
        ('perform', 'read_only_performance'): ('PerCur', 'PerNum', 'PerOctav', 'PerTime', 'PerModWl'),
        ('extensions', 'read_only_midi_extensions'): (
            'MidiMonoMode', 'MidiMonoPitchbendRange', 'MIDICtrlA', 'MIDICtrlB',
            'MIDICtrlC', 'MIDICtrlD', 'MIDICtrlBipolar', 'HasMidiCC74AutoAssignment')
    }
    expected = {}
    for (section, report), keys in groups.items():
        for key in keys:
            value = state[report][key]
            expected[section, key] = (value,)
    for n, source in enumerate('abcd', 1):
        expected['extensions', f'S{n}LegacySpectralNoiseGain'] = (state['read_only_spectral_noise_gain'][source],)
    if any('midi.controller_bipolar' in state.get(group, {}) for group in ('parameters', 'units', 'choices', 'route_destinations')):
        check_controller_bipolar(state)
    if any('performance.time' in state.get(group, {}) for group in ('parameters', 'units', 'choices')):
        check_performance_time(state)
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
