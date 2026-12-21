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
ISSUE = 'https://github.com/ion-cascade/conductor/issues/'
MORPH = QUAL + '#morph-preset-markers'
CROSSFADE = QUAL + '#factory-loop-crossfades'
REFUSED = {
    'Old Vinyl Piano Mallet': (MORPH, 'Exact'),
    'Organic Android': (CROSSFADE, 'Failed'),
    'Pebble Snare': (CROSSFADE, 'Solo'),
    'Rock Kicks': (CROSSFADE, 'Solo'),
    'Sequential Acoustic Morphs': (MORPH, 'Exact'),
    'Sequential Acoustics': (CROSSFADE, 'Exact'),
    'Streaming Strummer': (CROSSFADE, 'Exact'),
    'Those Insects': (CROSSFADE, 'Solo'),
    'Vocal Percussion': (CROSSFADE, 'Failed'),
}


def installed():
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
            yield group, path.stem, version[0].decode(), mode[0].decode(), hashlib.sha256(data).hexdigest()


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
    section = text.split('<!-- results -->', 1)[1].split('\n##', 1)[0]
    matches = {}
    for line in section.splitlines():
        if not line.startswith('| **'):
            continue
        label, bank, version, detail, audio = re.fullmatch(
            r'\| \*\*(.+?)\*\* · (.+?), v(\d+) \| (.+) <!-- audio ([^|]+) --> \|', line).groups()
        name = re.sub(r'^\[(.+)\]\(#[^)]+\)$', r'\1', label)
        if name in matches or name in REFUSED:
            raise ValueError('Duplicate or refused match: ' + name)
        if audio not in {'Solo passed', 'Mix passed', 'Retest passed', 'Failed'}:
            raise ValueError('Record the audio outcome for ' + name)
        if audio == 'Failed' and 'failed' not in detail.lower():
            raise ValueError('Describe the failed comparison for ' + name)
        matches[name] = (bank, version, audio)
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


def render(rows, qualification):
    revisions, sounds = reference_tables()
    pins = set(sounds)
    losses = set(crossfade_losses())
    matches = evidence(qualification)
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
                audio = f'[Failed]({QUAL}#reopened-presets)'
        elif name in REFUSED:
            if revisions[key] not in losses:
                raise ValueError('No crossfade evidence for ' + name)
            losses.remove(revisions[key])
            link, audio = REFUSED[name]
            state = f'[Changed]({link})'
            if audio == 'Failed':
                audio = f'[Failed]({link})'
        audio = audio.removesuffix(' passed')
        result = 'Pending' if state == 'Pending' else f'{state} · {audio}'
        groups.setdefault(group, []).append((name, f'| `{name}` · v{version} · M{mode} | {result} |'))
    if losses or not seen or seen != set(revisions) or pins != measured or (set(matches) | set(REFUSED)) - names:
        raise ValueError('Missing revision, fingerprint or native result')
    order = sorted(groups, key=lambda g: (g == 'Bundled', g))
    links = ' · '.join(f'[{g}](#{g.lower()})' for g in order)
    lines = [
        '# Alchemy factory presets', '',
        f'**{len(matches)} of {len(seen)} presets matched after reopening.** '
        f'{failures} of those failed the audio comparison. '
        f'{len(REFUSED)} other presets lost a crossfade. {len(seen)-len(matches)-len(REFUSED)} await individual checks.', '',
        'Use Find to look up a preset, or choose a category. The Mac mini ran Logic Pro 13.0.1. '
        'The labels v and M give the installed file version and morph mode.', '', links, '',
        f'**Reopen** shows [native state]({QUAL}#reopened-presets). '
        f'Match means the sound fingerprint was preserved. Analog Glide Lead uses a snapshot. '
        f'Pending means only the [library checks]({QUAL}#factory-readback) are recorded here. '
        f'[Factory coverage]({ISSUE}73) remains open.', '',
        f'**Audio** covers the factory sound. Solo, Mix and Retest indicate passing comparisons. '
        f'A mix can include other tracks. Exact means identical samples. '
        f'See the [comparison rules]({QUAL}#what-the-audio-checks-measure), '
        f'[edit failures]({QUAL}#master-pan-and-modulation) and [open release checks]({ISSUE}78). '
        f'Conductor refuses revisions where Logic changed a [loop crossfade]({CROSSFADE}) on reopening, even when the audio matched.', ''
    ]
    for group in order:
        lines.extend(['## ' + group, '', '| Preset | Reopen · Audio |',
                      '| --- | --- |'])
        lines.extend(row for _, row in sorted(groups[group], key=lambda x: x[0].casefold()))
        lines.append('')
    lines.append('On the qualification Mac, run `python3 Scripts/check-alchemy-coverage.py --installed` '
                 'to compare the index with the installed library. Add `--render` to print the updated page.')
    return '\n'.join(lines) + '\n'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--installed', action='store_true', help='Read the qualification library on the Mac')
    parser.add_argument('--render', action='store_true', help='Print the page to standard output')
    args = parser.parse_args()
    result = render(installed() if args.installed else from_page(PAGE.read_text()), (DOCS / QUAL).read_text())
    if args.render:
        print(result, end='')
    elif result != PAGE.read_text():
        sys.exit('Alchemy factory coverage has changed. Check the native evidence before updating the index.')
