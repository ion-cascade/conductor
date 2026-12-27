"""Compare factory file bytes with the audited Logic library without opening Logic."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import sys

PREFIXES = ('LOGIC_CONTENT/Samples/Alchemy Samples/',
            '/Library/Application Support/com.apple.musicapps.content/Samples/Alchemy Samples/')
MAP = '/Library/Application Support/Logic/Alchemy Samples/'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def contents(path, limit):
    if path.resolve() != path or not path.is_file() or path.stat().st_size > limit:
        raise ValueError('missing, indirect or oversized file')
    return path.read_bytes()


def relative_name(value):
    prefix = next((p for p in PREFIXES if value.startswith(p)), None)
    if prefix is None:
        raise ValueError('unknown media root')
    name = value[len(prefix):]
    if any(not part or part.startswith('.') or ':' in part or '\\' in part for part in name.split('/')):
        raise ValueError('invalid media path')
    return name


def layout_digest(data):
    """Bind each factory source and zone to its full name, including empty slots and EXS labels."""
    sources = []
    section = None
    for row in data.decode().splitlines():
        if row.startswith('<') and row.endswith('>'):
            previous, section = section, row[1:-1]
            if section == 'source':
                sources.append(({}, []))
            elif section == 'zone':
                if not sources or previous not in ('source', 'zone'):
                    raise ValueError('zone without source')
                sources[-1][1].append({})
            continue
        key, sep, value = row.partition(' = ')
        raw, equal, _ = row.partition('=')
        if not equal or raw.strip().lower() not in ('sfile', 'znnum', 'znfile'):
            continue
        if not sep or key not in ('SFile', 'ZnNum', 'ZnFile'):
            raise ValueError('malformed map field')
        if section != ('zone' if key == 'ZnFile' else 'source'):
            raise ValueError('misplaced map field')
        fields = sources[-1][1][-1] if section == 'zone' else sources[-1][0]
        if key in fields:
            raise ValueError('duplicate map field')
        if key != 'ZnNum' and value:
            if key == 'SFile' and value.startswith(MAP) and value.endswith('.exs'):
                value = ['map', relative_name(PREFIXES[0] + value[len(MAP):])]
            else:
                value = ['sample', relative_name(value)]
        fields[key] = value
    if len(sources) != 4 or any(
            len(zones) > 256 or 'SFile' not in header or header.get('ZnNum') != str(len(zones))
            or any('ZnFile' not in zone for zone in zones) for header, zones in sources):
        raise ValueError('incomplete source or zone map')
    return digest(json.dumps(sources, sort_keys=True, separators=(',', ':')).encode())


def measure(data, samples, cache):
    ordered = []
    for row in data.decode().splitlines():
        if not row.startswith(('SFile = ', 'ZnFile = ')):
            continue
        value = row.split(' = ', 1)[1]
        if not value or (value.startswith(MAP) and value.endswith('.exs') and row.startswith('SFile')):
            continue
        name = relative_name(value)
        path = samples / name
        if path not in cache:
            cache[path] = digest(contents(path, 40 * 1024 * 1024))
        ordered.append(cache[path])
    return digest('\n'.join(ordered).encode()), len(ordered)


def audit(bundle, bundled, revisions, media, *, include_layouts=False, target_revision=None):
    """A targeted preflight reads only the selected revision and its media, never a prior cache."""
    if target_revision is not None:
        matches = [key for key, value in revisions.items() if value == target_revision]
        if (not re.fullmatch(r"[a-f0-9]{64}", target_revision) or len(matches) != 1
                or target_revision not in media):
            return dict(errors={"target": "unknown or ambiguous factory revision"})
        revisions = {matches[0]: target_revision}
        media = {target_revision: media[target_revision]}
    samples = bundle / 'Samples/Alchemy Samples'
    cache, errors, layouts = {}, {}, {}
    seen = set()
    references = 0
    for origin, folder in [('factory', bundle), ('bundled', bundled)]:
        root = folder / 'Plug-In Settings/Alchemy'
        for preset in sorted(root.rglob('*.acp')):
            relative = origin + '/' + preset.relative_to(root).as_posix()
            location = digest(relative.encode())
            if target_revision is not None and location not in revisions:
                continue
            seen.add(location)
            try:
                data = contents(preset, 8 * 1024 * 1024)
                revision = digest(data)
                if revision != revisions.get(location):
                    raise ValueError('unrecognized preset revision')
                actual, count = measure(data, samples, cache)
                if media.get(revision) != actual:
                    raise ValueError('media mismatch')
                if include_layouts:
                    layouts[revision] = layout_digest(data)
                references += count
            except (OSError, ValueError) as error:
                errors[relative] = 'unreadable file' if isinstance(error, OSError) else str(error)
    if not revisions or set(revisions.values()) != set(media):
        errors['inventory'] = 'missing or inconsistent tables'
    if set(revisions) - seen:
        errors['missing_presets'] = len(set(revisions) - seen)
    report = dict(presets=len(seen), verified_references=references, files=len(cache),
                types=Counter(p.suffix.lower() for p in cache), errors=errors)
    if target_revision is not None:
        report['scope'] = 'single_revision'
        if not errors:
            report['verified_revision'] = target_revision
            report['verified_media'] = media[target_revision]
    if include_layouts and not errors:
        report['layouts'] = layouts
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--layouts', action='store_true', help='Include source and zone layout hashes by revision')
    parser.add_argument('--revision', help='Preflight one exact installed revision before a diagnostic bounce')
    options = parser.parse_args()
    source = Path(__file__).resolve().parents[1] / 'Sources/LogicProMCP/Instruments'

    def table(name):
        return dict(re.findall(r'"([a-f0-9]{64})": "([a-f0-9]{64})"', (source / name).read_text()))

    report = audit(Path.home() / 'Music/Logic Pro Library.bundle',
                   Path('/Applications/Logic Pro.app/Contents/Resources/Library.bundle'),
                   table('AlchemyInstalledRevisions.swift'), table('AlchemyInstalledMedia.swift'), include_layouts=options.layouts,
                   target_revision=options.revision)
    print(json.dumps(report, sort_keys=True))
    sys.exit(1 if report['errors'] else 0)
