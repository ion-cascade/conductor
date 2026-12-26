"""Reconcile the 42 occurrence-dependent rows in the factory inventory.

Use paired independent ACP copies and matching MCP responses. No filenames
from the native sample map are opened. The CLI requires unrelocated factory copies. Counts describe readback, not edits.
"""
import argparse
from collections import Counter, defaultdict
import csv
import json
from pathlib import Path
import re
import runpy

HERE = Path(__file__).parent
pair = runpy.run_path(str(HERE / 'check-alchemy-factory-pair.py'))
review = runpy.run_path(str(HERE / 'check-alchemy-review.py'))
require = pair['require']
SEQ = dict(SeqAttck='attack', SeqDur='duration', SeqQuant='quantize', SeqRelse='release',
           SeqShuff='shuffle', SeqSustn='sustain', SeqTrig='trigger',
           Swing='steps.swing', Tie='steps.ties', Value='steps.values')
GROUP = dict(GpName='name', GpFadTim='fade_seconds', GpPoly='polyphony', GpTrig='trigger')
ZONE = dict(ZnFadMod='fade_mode', ZnFadeB='fade_top', ZnFadeT='fade_bottom', ZnFadeL='fade_left',
            ZnFadeR='fade_right', ZnGroup='group_index', ZnHiKey='high_key', ZnLoKey='low_key',
            ZnKey='key', ZnHiVel='high_velocity', ZnLoVel='low_velocity', ZnLoopMd='loop_mode',
            ZnLoopXE='loop_crossfade', ZnLoopXF='loop_crossfade_seconds', ZnPan='pan',
            ZnTunCrs='tune_coarse', ZnTunFin='tune_fine', ZnVolume='volume')
KEYS = dict(seq=set(SEQ), zone=set(ZONE), effects={f'Slt{i}On' for i in range(1, 6)} | {'FilType'},
            source=set(GROUP) | {f'S{x}EfxRot' for x in 'ABCD'})


def inventory():
    with (HERE.parent / 'docs/conductor/alchemy-section-coverage.csv').open(newline='') as f:
        rows = [(r['Section'], r['Native key']) for r in csv.DictReader(f)
                if r['Binding review'] == 'Varies by occurrence']
    base = sorted((s, k) for s in KEYS for k in KEYS[s])
    require(sorted(rows + [('effects', 'Slt5On'), ('effects', 'FilType')]) == base, 'Inventory drift')
    with (HERE.parent / 'docs/conductor/alchemy-factory-bindings.csv').open(newline='') as f:
        rows = [(r['Section'], r['Native key']) for r in csv.DictReader(f)
                if int(r['Factory direct']) and int(r['Factory other'])]
    require(sorted(rows) == base, 'Factory inventory drift')
    return len(rows)


def one(section, key):
    values = section.get(key, [])
    require(len(values) == 1, 'Missing or repeated ' + key)
    return values[0]


def toggle(text):
    require(text in ('0', '1'), 'Non-Boolean toggle')
    return text == '1'


def equivalent(a, b):
    if isinstance(a, list):
        return isinstance(b, list) and len(a) == len(b) and all(equivalent(x, y) for x, y in zip(a, b))
    if isinstance(a, float):
        return type(b) in (float, int) and a == b
    return type(a) is type(b) and a == b


def inspect(data, state):
    rows, markers, _, _ = pair['native_copy_bytes'](data, allow_empty_tags=True)
    require(state['verified'] is True and state['state'] == 'A' and
            state['verify_source'] == 'native_alchemy_save_copy', 'Unverified read')
    sections = defaultdict(list)
    banks = []
    observed = Counter()
    for start, stop in zip(markers, markers[1:] + [len(rows)]):
        kind = rows[start][1:-1]
        part = defaultdict(list)
        sections[kind].append(part)
        if kind == 'source':
            banks.append((part, []))
        if kind == 'zone':
            require(banks, 'Orphan zone')
            banks[-1][1].append(part)
        for line in rows[start+1:stop]:
            key, sep, value = line.partition(' = ')
            if sep:
                part[key].append(value)
                if key in KEYS.get(kind, ()):
                    observed[kind, key] += 1

    require(len(banks) == 4 and len(sections['effects']) == len(sections['modulators']) == 1,
            'Unexpected section counts')
    counts, seen = Counter(), Counter()
    params = state['parameters']
    readonly = state.get('read_only_zone_values', {})
    expected = set()

    def check(kind, key, name, value, role='direct'):
        seen[kind, key] += 1
        counts[kind + '.' + role] += 1
        if role == 'mirror':
            return
        expected.add(name)
        if role == 'direct':
            require(name in params and name not in readonly and equivalent(value, params[name]), 'Mismatch ' + name)
        elif role == 'preserved':
            require(name not in params and equivalent(value, readonly.get(name)), 'Missing preserved ' + name)
        else:
            require(name not in params and name not in readonly, 'Unexpected binding ' + name)

    fx = sections['effects'][0]
    slots = list(zip(map(int, fx['EffectRack']), map(int, fx['EffectSlot']), strict=True))
    require(len(set(slots)) == len(slots) == int(one(fx, 'NumEffects'))
            and all(0 <= rack < 5 and 0 <= slot < 16 for rack, slot in slots), 'Invalid effect slots')
    for i in range(5):
        key = f'Slt{i+1}On'
        require(len(fx[key]) == 5, 'Missing rack switch')
        for rack, raw in enumerate(fx[key]):
            check('effects', key, f'effects.{rack+1}.{i+1}.enabled', toggle(raw),
                  'direct' if (rack, i) in slots else 'empty')

    filters = review['rack_filter_rows'](data)
    if filters or state.get('rack_filter_settings'):
        review['check_rack_filters'](data, state)
    for prefix, settings in filters.items():
        name = prefix + '.FilType'
        check('effects', 'FilType', name, int(settings['FilType']),
              'direct' if name in params else 'versioned')

    active = int(one(sections['modulators'][0], 'SeqNum'))
    require(1 <= active <= 16 and len(sections['seq']) == active+1 and
            one(sections['seq'][-1], 'SeqNStep') == '7', 'Unexpected sequencer tail')
    for i, seq in enumerate(sections['seq'], 1):
        for key, suffix in SEQ.items():
            raw = one(seq, key)
            if suffix.startswith('steps.'):
                value = list(map(toggle if key == 'Tie' else float, raw.split()))
                require(len(value) == int(one(seq, 'SeqNStep')), 'Step count mismatch')
            else:
                value = float(raw)
            check('seq', key, f'sequencer.{i}.{suffix}', value, 'direct' if i <= active else 'tail')

    for letter, (src, zones) in zip('abcd', banks):
        root = f'source.{letter}.'
        key = f'S{letter.upper()}EfxRot'
        dest = int(one(src, key))
        for peer, _ in banks:
            require(one(peer, key) == str(dest), 'Divergent send ' + key)
            check('source', key, root+'send_destination', dest, 'direct' if peer is src else 'mirror')
        groups = int(one(src, 'GpNum'))
        require(int(one(src, 'ZnNum')) == len(zones) and 1 <= len(zones) <= 256 and groups > 0,
                'Invalid source counts')
        occupied = [bool(one(z, 'ZnFile')) for z in zones]
        require(all(occupied) or not any(occupied), 'Mixed zone occupancy')
        if any(occupied):
            require(all(0 <= int(one(z, 'ZnGroup')) < groups for z in zones), 'Invalid group owner')
            require(groups <= 4 and src['StNum'] == ['1']*groups and src['StLgcOp'] == ['0']*groups and
                    (src['StType'] == ['0']*groups and not src['StRRPos'] or
                     src['StType'] == ['1']*groups and sorted(map(int, src['StRRPos'])) == list(range(1, groups+1))),
                    'Unclassified group rules')
        for key, suffix in GROUP.items():
            require(len(src[key]) == groups, 'Invalid group rows')
            for i, raw in enumerate(src[key], 1):
                check('source', key, root+f'group.{i}.{suffix}', raw if key == 'GpName' else float(raw),
                      'direct' if any(occupied) else 'empty')
        for i, zone in enumerate(zones, 1):
            for key, suffix in ZONE.items():
                raw = one(zone, key)
                role = 'direct' if occupied[i-1] else 'empty'
                value = float(raw)
                if role == 'direct':
                    if key in ('ZnKey', 'ZnHiKey') and not 0 <= value <= 127:
                        role = 'preserved'
                    if key == 'ZnLoopXE':
                        if raw in ('0', '1'):
                            value = toggle(raw)
                        else:
                            role = 'preserved'
                    if key == 'ZnLoopXF' and one(zone, 'ZnLoopXE') not in ('0', '1'):
                        role = 'legacy'
                check('zone', key, root+f'zone.{i}.{suffix}', value, role)
    require(seen == observed, 'Unaccounted occurrence')
    for name in set(params) | set(readonly):
        if re.fullmatch(r'effects\.\d+\.\d+\.type_5\.FilType|sequencer\.\d+\..+|effects\.\d+\.[1-5]\.enabled|source\.[a-d]\.(send_destination|(?:group|zone)\.\d+\..+)', name):
            if not name.endswith(('.loop_points_seconds', '.steps.lengths')):
                require(name in expected, 'Unaccounted binding ' + name)
    return counts


def unique(items):
    require(len(dict(items)) == len(items), 'Repeated JSON key')
    return dict(items)


def audit(first, second):
    copies, states = [], []
    for name in (first, second):
        copies.append(name.read_bytes())
        states.append(json.loads(name.with_suffix('.json').read_text(), object_pairs_hook=unique))
        _, _, sound, title = pair['native_copy_bytes'](copies[-1], allow_empty_tags=True)
        require(title == name.stem and sound == states[-1]['sound_fingerprint'], 'Wrong export or sound')
    require(not first.samefile(second), 'Reused native export')
    pair['check_native_bytes'](*copies)
    for key in ('project_ref', 'target_ref', 'instrument_ref'):
        require(all(isinstance(s[key], str) and s[key] for s in states)
                and states[0][key] != states[1][key], 'Reused ' + key)
    for key in ('parameters', 'routes', 'read_only_zone_values'):
        require(pair['same_json'](states[0].get(key), states[1].get(key)), 'Changed ' + key)
    a, b = (inspect(data, state) for data, state in zip(copies, states))
    require(a == b, 'Changed conditional row counts')
    return a


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('copies', type=Path, nargs=2, help='Independent ACP files with same-stem JSON readbacks')
    args = parser.parse_args()
    print(json.dumps(dict(keys=inventory(), occurrences=audit(*args.copies)), sort_keys=True))
