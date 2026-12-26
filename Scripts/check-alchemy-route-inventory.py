"""Compare routed controls and ordered nested modulation with each independent Logic copy."""
import argparse
from collections import Counter
import csv
import hashlib
import json
from pathlib import Path
import re
import runpy

inventory = runpy.run_path(str(Path(__file__).with_name('check-alchemy-field-inventory.py')))
coverage, review, pair = [inventory[k] for k in ('coverage', 'review', 'pair')]
require = pair['require']
BANKS = ['global', 'a', 'b', 'c', 'd']
FIELDS = {
    'master': dict(Amp='amplitude', Pan='pan', Porto='portamento', TuneCrs='tune_coarse',
                   TuneFine='tune_fine', Volume='volume'),
    'morph': dict(MorAddX='additive.x', MorAllX='x', MorAllY='y', MorSpecX='spectral.x'),
    'ahdsr': dict(AhdAttck='attack', AhdDecay='decay', AhdHold='hold', AhdRelse='release', AhdSustn='sustain'),
    'seq': dict(SeqAttck='attack', SeqRelse='release', SeqShuff='shuffle', SeqSustn='sustain'),
    'lfo': dict(LfoAttck='attack', LfoPhase='phase', LfoRate='rate'),
    'arp': dict(ArpAmp='level', ArpPan='pan', ArpSrc='source_mix', ArpTCrs='tune_coarse'),
    'filters': dict(FSerMix='series_mix'),
    'source': dict(
        SAdAmp='additive.amplitude', SAdNOsc='additive.partials', SAdPVar='additive.pitch_variation',
        SAdPan='additive.pan', SAdPtch='additive.pitch', SAdSym='additive.symmetry', SAdVol='additive.level',
        SAmp='level', SFilMix='filter_mix', SGrDens='granular.density', SGrRPan='granular.random_pan',
        SGrRTim='granular.random_time', SGrSize='granular.size', SGrVol='granular.level',
        SNsHp='noise.high_pass', SNsLp='noise.low_pass', SNsVol='noise.level',
        SPCorAm='pitch_correction.amount', SPan='pan', SPos='position', SSampVl='sampler.level',
        SSpAmp='spectral.amplitude', SSpHp='spectral.high_pass', SSpLp='spectral.low_pass',
        SSpVol='spectral.level', SStrtch='stretch', STunCrs='tune_coarse', STunFin='tune_fine',
        SVANOsc='oscillator.voices', SVASym='oscillator.symmetry', SVAVol='oscillator.level'),
}
ARP = dict(ArpCur='pattern', ArpKVel='velocity', ArpLatch='latch', ArpMode='mode',
           ArpOct='octaves', ArpShuff='swing', ArpSustn='sustain')
for i in range(1, 13):
    slot, param = divmod(i-1, 4)
    FIELDS['source'][f'SAdEP{i}'] = f'additive.effect.{slot+1}.parameter.{param+1}'
for i in (1, 2, 3):
    for tail, field in [('Cut', 'cutoff'), ('Res', 'resonance'), ('Drive', 'drive'), ('FxMix', 'mix')]:
        if i < 3:
            FIELDS['filters'][f'F{i}{tail}'] = f'{i}.{field}'
        if tail in ('Cut', 'Res'):
            FIELDS['source'][f'SF{i}{tail}'] = f'filter.{i}.{field}'


def destination(section, ordinal, key, occurrence, effect):
    if section == 'effects':
        require(len(effect) == 3, 'Missing rack, slot or effect type')
        rack, slot, kind = effect
        require(0 <= rack < 5 and 0 <= slot < 16 and kind >= 0, 'Invalid effect slot')
        return f'effects.{rack+1}.{slot+1}.type_{kind}.{key}'
    if section == 'arp' and key in ARP:
        require(1 <= occurrence <= 5, 'Invalid arpeggiator bank')
        return f'arp.{BANKS[occurrence-1]}.{ARP[key]}'
    prefix = {'ahdsr': 'envelope', 'seq': 'sequencer', 'filters': 'filter'}.get(section, section)
    if section in ('ahdsr', 'seq', 'lfo'):
        prefix += f'.{ordinal}'
    if section == 'source':
        require(1 <= ordinal <= 4, 'Invalid source')
        prefix += '.' + BANKS[ordinal]
    require(key in FIELDS.get(section, {}), 'Unmapped routed key ' + section + '.' + key)
    return prefix + '.' + FIELDS[section][key]


def inspect(data, state):
    sections, counts, keys = Counter(), Counter(), Counter()
    section, effect, occurrences = '', [], Counter()
    lines = data.decode().splitlines()
    expected, targets = [], set()
    i = 0
    while i < len(lines):
        line = lines[i]
        i += 1
        if line.startswith('<') and line.endswith('>'):
            section = line[1:-1]
            sections[section] += 1
            effect, occurrences = [], Counter()
            continue
        key, sep, value = line.partition(' = ')
        if not sep:
            require(not (key.startswith(' ') and key.strip()), 'Unexpected continuation')
            continue
        require(section and not key.startswith(' '), 'Orphan modulation')
        keys[section, key] += 1
        occurrences[key] += 1
        if section == 'effects' and key in ('EffectRack', 'EffectSlot', 'EffectType'):
            if key == 'EffectRack':
                effect = []
            require(len(effect) == ['EffectRack', 'EffectSlot', 'EffectType'].index(key), 'Effect order')
            effect.append(int(value))
        end = i
        while end < len(lines) and lines[end].startswith(' ') and not lines[end].isspace():
            end += 1
        if i == end:
            require(not re.fullmatch(r'[01][.]\d{4} -?\d+[.]\d{4} [1-9]\d?', value), 'Missing route group')
            continue
        dest = destination(section, sections[section], key, occurrences[key], effect)
        require(dest not in targets, 'Duplicate routed destination')
        targets.add(dest)
        base, group = review['filter_value'](lines[i-1:end], key, state['route_sources'])
        require(group and pair['same_json'](state['parameters'].get(dest), base), 'Base differs for ' + dest)
        for route in group:
            route['destination'] = dest
            expected.append(route)
        counts[section, key] += len(group)
        i = end
    sources = state['route_sources']
    require(isinstance(sources, list) and len(sources) == len(set(sources)), 'Invalid source list')
    for name, tag in [('lfo', 'lfo'), ('envelope', 'ahdsr')]:
        names = {f'{name}.{i+1}' for i in range(sections[tag])}
        require(names == {s for s in sources if s.startswith(name+'.')}, 'Source modules disagree')
    expected.sort(key=lambda r: r['destination'])
    nested = sum(line.lstrip().startswith('Type = ') for line in lines if line.startswith('    '))
    actual = state['routes']
    require(isinstance(actual, list), 'Invalid route report')
    changed = {route['destination'] for route in expected + actual
               if route['destination'] not in targets}
    if not pair['same_json'](expected, actual):
        for dest in targets:
            if not pair['same_json']([r for r in expected if r['destination'] == dest],
                                     [r for r in actual if r['destination'] == dest]):
                changed.add(dest)
        if not changed:
            changed.add('route_order')
    return keys, counts, nested, sorted(changed)


def audit(index, records):
    paths = json.loads(index.read_text(), object_pairs_hook=coverage['unique_fields'])
    totals, routed, counts = Counter(), Counter(), Counter()
    unmatched, used = {}, set()
    for record in records.values():
        before = None
        require(len(record['native_exports']) == 2, 'Expected two independent copies')
        for digest in record['native_exports']:
            require(digest not in used, 'Reused export')
            used.add(digest)
            acp, response = paths[digest]
            data = (index.parent / acp).read_bytes()
            state = json.loads((index.parent / response).read_text(), object_pairs_hook=coverage['unique_fields'])
            require(hashlib.sha256(data).hexdigest() == digest and state['verified'] is True
                    and state['sound_fingerprint'] == record['sound'], 'Mismatched export or readback')
            current = inspect(data, state)
            if before is None:
                require(state['loaded_preset']['sha256'] == record['revision'], 'Changed revision')
                before, original, routes = current, data, state['routes']
            else:
                pair['check_native_bytes'](original, data)
                require(pair['same_json'](routes, state['routes']), 'Route tree changed on reopening')
                require(current == before, 'Inventory or readback outcome changed on reopening')
        keys, destinations, nested, changed = before
        if changed:
            unmatched[record['preset']] = changed
        totals.update(keys)
        routed.update(destinations)
        counts.update(pairs=1, parents=sum(destinations.values()), nested=nested)
    with (coverage['DOCS'] / 'alchemy-section-coverage.csv').open(newline='') as f:
        baseline = {(r['Section'], r['Native key']) for r in csv.DictReader(f)}
    additional = set(totals) - baseline
    known = {('effects', k) for k in inventory['NAMES'] | {
        'FilType', 'FilFat', 'FilCut', 'FilDrive', 'FilVer', 'FilMix', 'FilRes'}}
    known.add(('source', 'StRRPos'))
    require(additional <= known, 'Unclassified native field')
    return dict(counts, ordered_route_mismatches=unmatched, native_keys=len(totals),
                routed_keys=len(routed), baseline_missing=len(baseline-set(totals)),
                additional_rows={s+'.'+k: totals[s, k] for s, k in sorted(additional)},
                by_section={s: dict(native_keys=sum(sec == s for sec, _ in totals),
                                    routed_keys=sum(sec == s for sec, _ in routed),
                                    parents=sum(v for (sec, _), v in routed.items() if sec == s))
                            for s in sorted({sec for sec, _ in totals})})


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('index', type=Path, help='Same private export index as check-alchemy-field-inventory.py')
    parser.add_argument('--historical-diagnostics', action='store_true')
    args = parser.parse_args()
    records = (inventory['historical_diagnostics']() if args.historical_diagnostics
               else coverage['load_records'](coverage['RECORDS'].read_text()))
    report = audit(args.index, records)
    print(json.dumps(report, indent=2))
    raise SystemExit(int(bool(report['ordered_route_mismatches'])))
