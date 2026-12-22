"""Render factory qualification from installed names, pinned revisions and native evidence."""
import argparse
import hashlib
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'Sources/LogicProMCP/Instruments'
DOCS = ROOT / 'docs/conductor'
PAGE = DOCS / 'alchemy-factory.md'
QUAL = 'alchemy-qualification.md'
RESULTS = 'alchemy-reopened.md'
ISSUE = 'https://github.com/ion-cascade/conductor/issues/'
MORPH = QUAL + '#morph-preset-markers'
CROSSFADE = QUAL + '#factory-loop-crossfades'
REFUSED = {
    'Arp Psychedelic Chord': ('alchemy-controls-recall.md#arp-psychedelic-chord', 'Not rendered'),
    'Endless Strummer': ('alchemy-controls-recall.md#endless-strummer', 'Not rendered'),
    'Old Vinyl Piano Mallet': (MORPH, 'Exact'),
    'Organic Android': (CROSSFADE, 'Failed'),
    'Pebble Snare': (CROSSFADE, 'Solo'),
    'Rock Kicks': (CROSSFADE, 'Solo'),
    'Sequential Acoustic Morphs': (MORPH, 'Exact'),
    'Sequential Acoustics': (CROSSFADE, 'Exact'),
    'Space Pan Flute': (CROSSFADE, 'Solo'),
    'Streaming Strummer': (CROSSFADE, 'Exact'),
    'Ta Ta Arps': (CROSSFADE, 'Exact'),
    'The Sad Choir': ('alchemy-controls-recall.md#the-sad-choir', 'Not rendered'),
    'Those Insects': (CROSSFADE, 'Solo'),
    'Vocal Percussion': (CROSSFADE, 'Failed'),
}


def conversion_rows():
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    aliases = dict(re.findall(r'static let (\w+) = "([0-9a-f]{64})"', source))
    block = source.split('static let legacyCrossfadeRows: [String: String] = [', 1)[1].split('    ]', 1)[0]
    entries = {}
    for row in block.strip().splitlines():
        match = re.fullmatch(r'\s*(\w+): "([0-9a-f]{64})",', row)
        if not match or match[1] not in aliases or aliases[match[1]] in entries:
            raise ValueError('Invalid crossfade conversion table')
        entries[aliases[match[1]]] = match[2]
    return entries


def check_crossfades(data, expected):
    rows = [line for line in data.splitlines() if line.startswith(b'ZnLoopXE = ')]
    if not rows or hashlib.sha256(b'\n'.join(rows)).hexdigest() != expected:
        raise ValueError('Changed crossfade rows')
    if not all(re.fullmatch(rb'ZnLoopXE = [0-9]{1,3}', line) for line in rows):
        raise ValueError('Invalid legacy crossfade values')
    values = [int(line.split(b' = ')[1]) for line in rows]
    if not all(0 <= v <= 255 for v in values) or max(values) <= 1:
        raise ValueError('Invalid legacy crossfade values')


def installed():
    conversions = conversion_rows()
    for category, bundle in [('Factory', Path.home() / 'Music/Logic Pro Library.bundle'),
                             ('Bundled', Path('/Applications/Logic Pro.app/Contents/Resources/Library.bundle'))]:
        folder = bundle / 'Plug-In Settings/Alchemy'
        for path in sorted(folder.rglob('*.acp')):
            if path.resolve() != path or not path.is_file() or path.stat().st_size > 8 * 1024 * 1024:
                raise ValueError('Unexpected library path')
            data = path.read_bytes()
            version = re.findall(rb'^Version = (\d+)\s*$', data, re.M)
            mode = re.findall(rb'^MorAll = (\d+)\s*$', data, re.M)
            if len(mode) != 1 or len(version) != 1:
                raise ValueError('Ambiguous preset header')
            group = path.parent.name if category == 'Factory' else category
            if path.relative_to(folder).as_posix() != relative(group, path.stem):
                raise ValueError('Unexpected factory folder')
            digest = hashlib.sha256(data).hexdigest()
            if digest in conversions:
                check_crossfades(data, conversions.pop(digest))
            yield group, path.stem, version[0].decode(), mode[0].decode(), digest
    if conversions:
        raise ValueError('Missing installed crossfade revision')


def relative(group, name):
    return ('' if group == 'Bundled' else 'z_Legacy/' + group + '/') + name + '.acp'


def from_page(page):
    group = None
    for line in page.splitlines():
        if line.startswith('## '):
            group = line[3:]
        if line.startswith('| `'):
            label, _ = line[2:-2].split(' | ')
            name, version, mode = re.fullmatch(r'`(.+)` · v(\d+) · M([0-5])', label).groups()
            yield group, name, version, mode, None


def evidence(text):
    if text.count('<!-- results -->') != 1:
        raise ValueError('Expected one recall table collection')
    section = text.split('<!-- results -->', 1)[1]
    current = None
    headings = set()
    matches = {}
    for line in section.splitlines():
        if line.startswith('## '):
            current = line[3:]
            if current in headings:
                raise ValueError('Duplicate bank: ' + current)
            headings.add(current)
        if not line.startswith('| **'):
            continue
        row = re.fullmatch(
            r'\| \*\*(.+?)\*\* · (.+?), v(\d+) — (.+) <!-- audio ([^|]+) --> \|', line)
        if not row:
            raise ValueError('Malformed result: ' + line)
        label, bank, version, detail, audio = row.groups()
        if bank != current:
            raise ValueError('Wrong result section: ' + bank)
        name = re.sub(r'^\[(.+)\]\(alchemy-qualification\.md#[^)]+\)$', r'\1', label)
        legacy = re.fullmatch(r'\[(.+)\]\(alchemy-legacy-recall\.md#version-(162|163)\)', label)
        if legacy:
            name, linked_version = legacy.groups()
            if linked_version != version:
                raise ValueError('Wrong legacy version link: ' + name)
        if name in matches or name in REFUSED:
            raise ValueError('Duplicate or refused match: ' + name)
        if audio not in {'Solo passed', 'Mix passed', 'Retest passed', 'Failed'}:
            raise ValueError('Record the audio outcome for ' + name)
        if audio == 'Failed' and 'failed' not in detail.lower():
            raise ValueError('Describe the failed comparison for ' + name)
        matches[name] = (bank, version, audio)
    if headings != {bank for bank, _, _ in matches.values()}:
        raise ValueError('Empty results category')
    return matches


def reference_tables():
    revisions = dict(re.findall(r'"([0-9a-f]{64})": "([0-9a-f]{64})"',
                                 (SOURCE / 'AlchemyInstalledRevisions.swift').read_text()))
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    pin_source = source.split('static let measuredSounds:', 1)[1].split('    ]', 1)[0]
    for alias, value in re.findall(r'static let (\w+) = "([0-9a-f]{64})"', source):
        pin_source = pin_source.replace('        ' + alias + ':', f'        "{value}":')
    sounds = dict(re.findall(r'"([0-9a-f]{64})":\s*"([0-9a-f]{64})"', pin_source))
    return revisions, sounds


def crossfade_losses():
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    block = source.split('static let crossfadeLoss = [', 1)[1].split('    ]', 1)[0]
    pairs = re.findall(r'"([0-9a-f]{64})":\s*"([0-9a-f]{64})"', block)
    if len(pairs) != len(dict(pairs)) or len(pairs) != len(set(dict(pairs).values())):
        raise ValueError('Ambiguous crossfade evidence')
    return dict(pairs)


def controls_recall_sounds():
    source = (SOURCE / 'AlchemyInstalledPreset.swift').read_text()
    block = source.split('static func controlsRecallSound(revision:', 1)[1].split('return crossfadeLoss[revision]', 1)[0]
    revisions = re.findall(r'"([0-9a-f]{64})"', block)
    losses = crossfade_losses()
    if not revisions or len(revisions) != len(set(revisions)) or not set(revisions) <= losses.keys():
        raise ValueError('Unknown Controls recall revision')
    return {key: losses[key] for key in revisions}


def require_factory_complete(total, pending, failed_audio, changed_without_recall):
    if total != 458 or pending or failed_audio or changed_without_recall:
        raise ValueError(f'Factory qualification incomplete. {total} of 458 revisions indexed, '
                         f'{pending} pending, {failed_audio} failed audio comparisons, '
                         f'{changed_without_recall} changed without verified recall.')


def render(rows, results, *, require_complete=False):
    revisions, sounds = reference_tables()
    pins = set(sounds)
    losses = set(crossfade_losses())
    controls = controls_recall_sounds()
    guide = (DOCS / 'alchemy-controls-recall.md').read_text()
    recorded = re.findall(r'^\| `([^`]+)` \| (\d+) \| `([a-f0-9]{16})` \| (?:Exact|Within limits) \|$', guide, re.M)
    evidence_by_name = {name: sound for name, count, sound in recorded if int(count) > 0}
    if len(evidence_by_name) != len(recorded) or len(recorded) != len(controls):
        raise ValueError('Missing or duplicate Controls evidence')
    if not conversion_rows().keys() <= (pins - losses) | controls.keys():
        raise ValueError('Crossfade conversion without a verified sound')
    matches = evidence(results)
    groups, seen, names, measured = {}, set(), set(), set()
    failures = 0
    for group, name, version, mode, digest in rows:
        origin = 'bundled' if group == 'Bundled' else 'factory'
        location = origin + '/' + relative(group, name)
        key = hashlib.sha256(location.encode()).hexdigest()
        if key in seen or key not in revisions or name in names or (digest and revisions[key] != digest):
            raise ValueError('Unknown, duplicate or changed preset: ' + location)
        if not re.fullmatch(r'\d+', version) or not re.fullmatch('[0-5]', mode):
            raise ValueError('Invalid version or morph mode')
        seen.add(key)
        names.add(name)
        state, audio = 'Pending', 'Pending'
        if name in matches:
            bank, expected, audio = matches[name]
            if bank != group or expected != version:
                raise ValueError('Wrong bank or version: ' + name)
            if revisions[key] in pins:
                measured.add(revisions[key])
                state = 'Match'
            elif name == 'Analog Glide Lead':
                state = 'Snapshot'
            else:
                raise ValueError('No native fingerprint: ' + name)
            if audio == 'Failed':
                failures += 1
                audio = f'[Failed]({RESULTS}#{group.lower()})'
        elif name in REFUSED:
            if revisions[key] not in losses:
                raise ValueError('No crossfade evidence for ' + name)
            losses.remove(revisions[key])
            link, audio = REFUSED[name]
            state = f'[Changed]({link})'
            if audio == 'Failed':
                audio = f'[Failed]({link})'
            if revisions[key] in controls:
                if evidence_by_name.pop(name, None) != controls[revisions[key]][:16]:
                    raise ValueError('Wrong Controls evidence for ' + name)
                audio += ' · [Controls passed](alchemy-controls-recall.md)'
        audio = audio.removesuffix(' passed')
        result = 'Pending' if state == 'Pending' else f'{state} · {audio}'
        groups.setdefault(group, []).append((name, f'| `{name}` · v{version} · M{mode} | {result} |'))
    if evidence_by_name or losses or not seen or seen != set(revisions) or pins != measured or (set(matches) | set(REFUSED)) - names:
        raise ValueError('Missing revision, fingerprint or native result')
    order = sorted(groups, key=lambda g: (g == 'Bundled', g))
    links = ' · '.join(f'[{g}](#{g.lower()})' for g in order)
    editor_passed = len(matches) - failures
    pending = len(seen) - len(matches) - len(REFUSED)
    if require_complete:
        require_factory_complete(len(seen), pending, failures, len(REFUSED) - len(controls))
    lines = [
        '# Alchemy factory presets', '',
        f'**{editor_passed + len(controls)} of {len(seen)} presets passed both native and audio checks.** '
        f'Each preset counts once, even when we tested both views.', '',
        f'- **{editor_passed}** passed both checks in Editor.',
        f'- **{len(controls)}** passed both checks only in [Controls view](alchemy-controls-recall.md).',
        f'- **{failures}** kept the saved patch in Editor but failed the audio comparison.',
        f'- **{len(REFUSED) - len(controls)}** changed in Editor with no passing Controls result.',
        f'- **{pending}** still need individual tests.', '',
        'Use Find to look up a preset, or choose a category. The Mac mini ran Logic Pro 13.0.1. '
        'The labels v and M give the installed file version and morph mode.', '', links, '',
        f'**Reopen** shows [native state]({RESULTS}). Changed and its audio result refer to the original Editor test. '
        f'Controls passed marks a separate successful run with the instance kept in Controls. '
        f'Match means the sound fingerprint was preserved. Analog Glide Lead uses a snapshot. '
        f'Pending means only the [library checks]({QUAL}#factory-readback) are recorded here. '
        f'[Factory coverage]({ISSUE}73) remains open.', '',
        f'**Audio** covers the factory sound. Solo, Mix and Retest indicate passing comparisons. '
        f'A mix can include other tracks. Exact means identical samples. '
        f'See the [comparison rules]({QUAL}#what-the-audio-checks-measure), '
        f'[edit failures]({QUAL}#master-pan-and-modulation) and [open release checks]({ISSUE}78). '
        f'When Logic changed a [loop crossfade]({CROSSFADE}) on reopening, Conductor blocks Editor recall. Use Controls only where the row says Controls passed.', ''
    ]
    for group in order:
        lines.extend(['## ' + group, '', '| Preset | Reopen · Audio |',
                      '| --- | --- |'])
        lines.extend(row for _, row in sorted(groups[group], key=lambda x: x[0].casefold()))
        lines.append('')
    lines.append('On the qualification Mac, run `python3 Scripts/check-alchemy-coverage.py --installed` '
                 'to compare the index with the installed library. Add `--render` to print the updated page.')
    return '\n'.join(lines) + '\n'


def summaries(results, qualification, compatibility):
    """Refresh only the two published recaps after checking the source records."""
    records = evidence(results)
    total = len(records)
    if 'Analog Glide Lead' not in records:
        raise ValueError('Missing snapshot-only result')
    failed = sorted(name for name, (_, _, outcome) in records.items() if outcome == 'Failed')
    failures = ', '.join(failed[:-1]) + ' and ' + failed[-1] if len(failed) > 1 else ''.join(failed)
    sentence = failures + ' failed the audio comparison.' if failed else 'All matched presets passed the audio comparison.'

    def replace(text, pattern, value):
        updated, count = re.subn(pattern, lambda _: value, text)
        if count != 1:
            raise ValueError('Missing or ambiguous factory summary')
        return updated

    qualification = replace(qualification,
        r'covers \d+ presets opened, saved, reopened and rendered in Logic\. For \d+ of them',
        f'covers {total} presets opened, saved, reopened and rendered in Logic. For {total-1} of them')
    compatibility = replace(compatibility,
        r'We reopened and rendered \d+ presets with matching native state\. Conductor checks \d+ of those',
        f'We reopened and rendered {total} presets with matching native state. Conductor checks {total-1} of those')
    compatibility = replace(compatibility,
        r'(?<=Analog Glide Lead against its original snapshot\. )'
        r'(?:[^.\n]+ failed the audio comparison|All matched presets passed the audio comparison)\.',
        sentence)
    compatibility = replace(compatibility, r'Of those \d+ presets,', f'Of those {len(REFUSED)} presets,')
    return qualification, compatibility


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--installed', action='store_true', help='Read the qualification library on the Mac')
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument('--render', action='store_true', help='Print the index to standard output')
    actions.add_argument('--update', action='store_true', help='Refresh the index and derived guide summaries')
    actions.add_argument('--require-complete', action='store_true',
                         help='Fail if any of the 458 revisions lack passing native and audio evidence')
    args = parser.parse_args()
    results = (DOCS / RESULTS).read_text()
    try:
        index = render(installed() if args.installed else from_page(PAGE.read_text()), results,
                       require_complete=args.require_complete)
    except ValueError as error:
        sys.exit(str(error))
    if args.render:
        print(index, end='')
    else:
        guides = [DOCS / QUAL, DOCS / 'compatibility.md']
        pages = [PAGE, *guides]
        contents = [index, *summaries(results, *(p.read_text() for p in guides))]
        for page, text in zip(pages, contents):
            if page.read_text() != text:
                if not args.update:
                    sys.exit(f'{page.name} has changed. Review the evidence and run with --update.')
                page.write_text(text)
