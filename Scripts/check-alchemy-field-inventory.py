"""Check engine and morph modes, additional effect and round-robin rows against paired private exports.

The input index maps each native SHA-256 to [ACP path, MCP response path].
Paths are relative to the index. No sample paths or names enter the summary.
"""
import argparse
import hashlib
import json
import math
import re
import runpy
from collections import Counter
from pathlib import Path

SCRIPTS = Path(__file__).parent
review = runpy.run_path(str(SCRIPTS / 'check-alchemy-review.py'))
pair = runpy.run_path(str(SCRIPTS / 'check-alchemy-factory-pair.py'))
coverage = review['coverage']
media = runpy.run_path(str(SCRIPTS / 'check-alchemy-media.py'))
LAYOUTS = {
    2: 'RevSize RevMix RevDamp RevDelay RevLoCut RevHiCut',
    6: 'BpfLoCut BpfHiCut BpfLoRes BpfHiRes',
    7: 'ComAmnt ComRelse ComPhat',
    8: 'BEnhAmnt BEnhTune BEnhPhat',
    10: 'AmpAmp',
    13: 'BpfBRMix',
}
NAMES = set(' '.join(LAYOUTS.values()).split())


def curves(data, state):
    """Check all three vectors directly against each ordered native section."""
    counts = Counter()
    ids = set()
    sections = re.split(r'(?m)^<([^>\r\n]+)>\r?$', data.decode())
    ordinals = Counter()
    for kind, body in zip(sections[1::2], sections[2::2]):
        if kind not in ('mseg', 'modmap'):
            continue
        ordinals[kind] += 1
        envelope = kind == 'mseg'
        key = 'MsegEnv' if envelope else 'MmpMap'
        prefix = ('mseg' if envelope else 'modulation_map') + '.' + str(ordinals[kind])
        lines = body.splitlines()
        headers = [i for i, line in enumerate(lines) if line.startswith(key + ' = ')]
        if not headers:
            continue
        start = headers[0]
        match = re.fullmatch(key + r' = ([1-9][0-9]{0,3}) 2', lines[start])
        if len(headers) != 1 or not match or int(match[1]) > 4096 or start + 3 >= len(lines):
            raise ValueError('Unexpected curve header')
        size = int(match[1])
        for axis, suffix in enumerate(('times' if envelope else 'positions', 'levels', 'curves')):
            name = prefix + '.' + suffix
            ids.add(name)
            tokens = lines[start + 1 + axis].split('\t')
            if len(tokens) != size + 1 or tokens[-1]:
                raise ValueError('Curve length mismatch')
            points = [float(t) for t in tokens[:-1]]
            if not all(map(math.isfinite, points)) or (axis == 0 and (points[0] < 0 or points != sorted(points))):
                raise ValueError('Invalid native curve')
            values = state['parameters'].get(name)
            unit = 'native_time_points' if suffix == 'times' else 'normalized_points'
            if (type(values) is not list or any(type(x) not in (float, int) for x in values)
                    or values != points or state['units'].get(name) != unit):
                raise ValueError('Curve mismatch for ' + name)
            counts[kind + '_vectors'] += 1
            counts[kind + '_points'] += size
    for table in ('parameters', 'units'):
        if {k for k in state[table] if re.fullmatch(r'(mseg|modulation_map)\.[0-9]+\.(times|positions|levels|curves)', k)} != ids:
            raise ValueError('Unexpected curve vector')
    return counts


def effects(data, state):
    counts = Counter()
    controls = {}
    filters = review['rack_filter_rows'](data, controls)
    if controls and 'rack_filter_settings' not in state:
        review['check_filter_values'](controls, state)
    if 'rack_filter_settings' in state:
        review['check_rack_filters'](data, state)
    for prefix in filters:
        counts['rack_filter'] += 1
        if 'rack_filter_settings' not in state:
            counts['prior_filter_schema'] += 1
        if prefix + '.FilType' in state['parameters']:
            counts['editable_filter_type'] += 1
    expected = set()
    routes = []
    sections = re.split(r'(?m)^<effects>\r?$', data.decode())
    body = re.split(r'(?m)^<', sections[1], maxsplit=1)[0] if len(sections) == 2 else ''
    for block in re.split(r'(?m)(?=^EffectRack = )', body)[1:]:
        groups = []
        for line in block.splitlines():
            if line.startswith(' '):
                groups[-1].append(line)
            elif line:
                groups.append([line])
        rows = [g[0] for g in groups]
        rack, slot, typ = (int(r.split(' = ')[1]) for r in rows[:3])
        keys = [r.partition(' = ')[0] for r in rows[6:]]
        if typ not in LAYOUTS:
            if NAMES.intersection(keys):
                raise ValueError('Effect control in unrelated slot')
            continue
        names = LAYOUTS[typ].split()
        switches = int(typ in (7, 8))
        if (keys[:len(names)] != names or NAMES.intersection(keys[len(names):])
                or rows[3:6] != ['ExtraData = n/a', f'AutomatableParams = {len(names)-switches}',
                                  f'NonAutomatableParams = {switches}']):
            raise ValueError('Effect control layout mismatch')
        for key, group in zip(names, groups[6:]):
            dest = f'effects.{rack+1}.{slot+1}.type_{typ}.{key}'
            expected.add(dest)
            value = state['parameters'].get(dest)
            unit = state['units'].get(dest)
            if key.endswith('Phat'):
                if type(value) is not bool or unit != 'bool' or group != [key + (' = 1.000' if value else ' = 0.000')]:
                    raise ValueError('Effect switch mismatch')
            else:
                native, nested = review['filter_value'](group, dest, state['route_sources'])
                if type(value) not in (float, int) or value != native or unit != 'normalized':
                    raise ValueError('Effect control mismatch')
                routes.extend(nested)
            counts[key] += 1
    def relevant(key):
        return key.startswith('effects.') and key.split('.')[-1] in NAMES
    for table in ('units', 'parameters'):
        if {k for k in state[table] if relevant(k)} != expected:
            raise ValueError('Unexpected control or slot')
    actual = [r for r in state['routes'] if relevant(r['destination'])]
    if not pair['same_json'](sorted(routes, key=lambda r: r['destination']), actual):
        raise ValueError('Effect route mismatch')
    return counts


def engine_sources(data, state):
    """Compare source switches and ordered media names. File hashes are checked separately."""
    switches = {'SOn': '', 'SAdOn': 'additive.', 'SSpOn': 'spectral.', 'SGrOn': 'granular.',
                'SVAOn': 'oscillator.', 'SNsOn': 'noise.'}
    section = None
    sources = []
    for line in data.decode().splitlines():
        if line.startswith('<') and line.endswith('>'):
            section = line[1:-1]
            if section == 'source':
                sources.append(({}, []))
            elif section == 'zone':
                if not sources:
                    raise ValueError('Zone before source')
                sources[-1][1].append({})
            continue
        key, sep, value = line.partition(' = ')
        if not sep or (key not in switches and key not in ('ZnNum', 'SFile', 'ZnFile')):
            continue
        if section != ('zone' if key == 'ZnFile' else 'source'):
            raise ValueError('Misplaced engine or file row')
        rows = sources[-1][1][-1] if section == 'zone' else sources[-1][0]
        if key in rows:
            raise ValueError('Repeated engine or file row')
        rows[key] = value
    if len(sources) != 4:
        raise ValueError('Expected four engine sources')

    counts, samples = Counter(), {}
    for name, (header, zones) in zip('abcd', sources):
        if (header.get('ZnNum') != str(len(zones)) or 'SFile' not in header
                or any('ZnFile' not in zone for zone in zones)):
            raise ValueError('Incomplete source or zone map')
        for key, suffix in switches.items():
            field = f'source.{name}.{suffix}enabled'
            flag = state['parameters'].get(field)
            if (type(flag) is not bool or state['units'].get(field) != 'bool'
                    or header.get(key) != str(int(flag))):
                raise ValueError('Engine switch mismatch for ' + field)
            counts[field + '=' + str(int(flag))] += 1
        paths = [header['SFile'], *(zone['ZnFile'] for zone in zones)]
        names = [p.rsplit('/', 1)[-1] for p in paths if p]
        if names:
            if not all(names):
                raise ValueError('Missing media name')
            samples[name] = names
            counts['sample_references'] += len(names)
            counts['sample_sources'] += 1
            if len(zones) > 1:
                counts['multi_zone_sources'] += 1
    if (samples != state['samples'] or not isinstance(state['source_digests'], dict)
            or set(samples) != set(state['source_digests'])):
        raise ValueError('Source media order or identity mismatch')
    return counts


def modes(data, state):
    """Bind mode strings to their own sections. Do not infer writability from a stored value."""
    sections = {'source': [], 'morph': []}
    current = None
    for line in data.decode().splitlines():
        if line.startswith('<') and line.endswith('>'):
            current = None
            if line[1:-1] in sections:
                current = []
                sections[line[1:-1]].append(current)
        elif current is not None:
            current.append(line)
    if len(sections['source']) != 4 or len(sections['morph']) != 1:
        raise ValueError('Unexpected engine or morph section count')
    counts = Counter()

    def check(lines, key, field, size):
        values = [s.partition(' = ')[2] for s in lines if s.startswith(key+' = ')]
        choices = [str(i) for i in range(size)]
        if (len(values) != 1 or values[0] not in choices
                or state['parameters'].get(field) != values[0]
                or state['units'].get(field) != 'native_mode'
                or state['choices'].get(field) != choices):
            raise ValueError('Mode value, type or choices mismatch for '+field)
        counts[field+'='+values[0]] += 1

    for name, lines in zip('abcd', sections['source']):
        check(lines, 'SGrMode', f'source.{name}.granular.mode', 2)
        check(lines, 'SAdMode', f'source.{name}.additive.mode', 2)
    check(sections['morph'][0], 'MorAll', 'morph.mode', 6)
    check(sections['morph'][0], 'MorLinMd', 'morph.linear_mode', 3)
    return counts


def rotations(data, state):
    counts = Counter()
    sources = re.split(r'(?m)^<source>\r?$', data.decode())[1:]
    if len(sources) != 4:
        raise ValueError('Expected four source sections')
    orders = state['round_robin_orders']
    if not isinstance(orders, dict) or set(orders) - set('abcd'):
        raise ValueError('Unexpected source')
    for name, block in zip('abcd', sources):
        header = re.split(r'(?m)^<', block, maxsplit=1)[0].splitlines()
        positions = [r.partition(' = ')[2] for r in header if r.startswith('StRRPos = ')]
        if not positions:
            if orders.get(name):
                raise ValueError('Unexpected rotation')
            continue
        size = len(positions)
        if (sorted(positions) != [str(i+1) for i in range(size)] or size > 4
                or [s for s in header if s.startswith('GpNum = ')] != [f'GpNum = {size}']):
            raise ValueError('Invalid rotation')
        zones = re.findall(r'(?m)^ZnFile = ([^\r\n]*)', block)
        if (header.count('StType = 1') != size or header.count('StNum = 1') != size
                or header.count('StLgcOp = 0') != size or header.count('GpTrig = 1') != size
                or [s for s in header if s.startswith('ZnNum = ')] != [f'ZnNum = {len(zones)}']):
            raise ValueError('Unrecognized rotation layout')
        if zones == [''] and size == 1 and 'SGrOn = 0' in header and name not in orders:
            counts['empty_zone'] += 1
            continue
        order = [positions.index(str(i+1))+1 for i in range(size)]
        if not zones or not all(zones) or not pair['same_json'](orders.get(name), order):
            raise ValueError('Source playback order mismatch')
        counts['populated_positions'] += size
    return counts


def review_rows(data, state):
    """Count complete review coverage separately from earlier response shapes."""
    # The archive spans five additions to the read-only schema. Only the full
    # report can verify all 52 keys. Never synthesize missing values from ACP.
    groups = ('compatibility', 'performance', 'spectral_noise_gain',
              'midi_extensions', 'saved_settings')
    present = [name for name in groups if 'read_only_' + name in state]
    if present != list(groups[:len(present)]):
        raise ValueError('Incomplete read-only response schema')
    complete = len(present) == len(groups)
    counts = Counter({'complete_review' if complete else 'partial_review_groups_' + str(len(present)): 1})
    flags = {}
    if complete:
        review['compare_readback'](data, state)
        flags['LegMorphLinXF'] = state['read_only_saved_settings']['LegMorphLinXF']
    elif 'spectral_noise_gain' not in present:
        return counts
    for i, source in enumerate('abcd', 1):
        flags[f'S{i}LegacySpectralNoiseGain'] = state['read_only_spectral_noise_gain'][source]
    if not complete:
        expected = {('extensions', key): (bit,) for key, bit in flags.items()}
        if review['fields'](data, expected) != expected:
            raise ValueError('Native spectral compatibility mismatch')
    for name, bit in flags.items():
        if bit not in ('0', '1'):
            raise ValueError('Unexpected compatibility flag ' + name)
        counts[name + '=' + bit] += 1
    return counts


def installed_layouts(report, revisions):
    layouts = report.get('layouts')
    if (report.get('errors') != {} or report.get('presets') != len(revisions)
            or not isinstance(layouts, dict) or not layouts or set(layouts) != set(revisions.values())
            or any(not isinstance(value, str) or not re.fullmatch('[0-9a-f]{64}', value)
                   for value in layouts.values())):
        raise ValueError('Expected a successful media audit covering every installed revision')
    return layouts


def historical_diagnostics():
    """Read only the seven pinned diagnostic pairs, separate from the release ledger."""
    raw = (coverage['DOCS'] / 'alchemy-historical-diagnostics.jsonl').read_bytes().replace(b'\r\n', b'\n')
    if hashlib.sha256(raw).hexdigest() != '14e2f9c51c4239ed02aad3f668b960b3a8bcd6233ddb99badb7fd461f1568560':
        raise ValueError('Changed historical diagnostics')
    originals = coverage['load_records'](coverage['HISTORICAL_AUDIO'].read_text())
    records = {}
    for line in raw.splitlines():
        row = json.loads(line, object_pairs_hook=coverage['unique_fields'])
        name = row['preset']
        old = originals.get(name)
        if (name in records or not old or row['factory_qualified'] is not False
                or any(row[k] != old[k] for k in ('revision', 'sound'))):
            raise ValueError('Unmatched historical diagnostic')
        records[name] = row
    if records.keys() != originals.keys():
        raise ValueError('Missing historical diagnostic')
    return records


def audit(path, media_report=None, *, historical=False):
    index = json.loads(path.read_text(), object_pairs_hook=coverage['unique_fields'])
    records = historical_diagnostics() if historical else coverage['load_records'](coverage['RECORDS'].read_text())
    revisions, pins = coverage['reference_tables']()
    controls = coverage['crossfade_losses']()
    layouts = None
    if media_report is not None:
        report = json.loads(media_report.read_text(), object_pairs_hook=coverage['unique_fields'])
        layouts = installed_layouts(report, revisions)
    result = Counter()
    for record in records.values():
        copies, observations, states = [], [], []
        for digest in record['native_exports']:
            acp, response = index[digest]
            data = (path.parent / acp).read_bytes()
            state = json.loads((path.parent / response).read_text(), object_pairs_hook=coverage['unique_fields'])
            if (hashlib.sha256(data).hexdigest() != digest or state['verified'] is not True
                    or state['sound_fingerprint'] != record['sound']):
                raise ValueError('Unmatched native evidence')
            if layouts is not None:
                if media['layout_digest'](data) != layouts.get(record['revision']):
                    raise ValueError('Native media layout differs from the installed revision')
                result['matched_media_exports'] += 1
            if historical and any(len(state[key]) != record[key] for key in ('parameters', 'routes')):
                raise ValueError('Changed diagnostic parameter or route count')
            states.append(state)
            copies.append(data)
            observations.append(effects(data, state) + rotations(data, state)
                                + modes(data, state) + review_rows(data, state)
                                + engine_sources(data, state) + curves(data, state))
        if states[0]['loaded_preset']['sha256'] != record['revision']:
            raise ValueError('Factory revision mismatch')
        alternate = states[0].get('recall_method') == 'factory_controls_view'
        pair['compare_state'](*states, revisions, controls if alternate else pins, controls_recall=alternate)
        pair['check_native_bytes'](*copies)
        if observations[0] != observations[1]:
            raise ValueError('Field coverage changed on reopening')
        result.update(observations[0])
        result['pairs'] += 1
    if historical:
        result['diagnostic_pairs'] = result.pop('pairs')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('index', type=Path)
    parser.add_argument('--media-report', type=Path, help='JSON from check-alchemy-media.py --layouts on the Mac')
    parser.add_argument('--historical-diagnostics', action='store_true',
                        help='Check the separate seven-preset diagnostic archive only')
    options = parser.parse_args()
    print(json.dumps(audit(options.index, options.media_report, historical=options.historical_diagnostics), sort_keys=True))
