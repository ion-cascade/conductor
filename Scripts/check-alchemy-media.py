"""Compare factory file bytes with the audited Logic library without opening Logic."""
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


def measure(data, samples, cache):
    ordered = []
    for row in data.decode().splitlines():
        if not row.startswith(('SFile = ', 'ZnFile = ')):
            continue
        value = row.split(' = ', 1)[1]
        if not value or (value.startswith(MAP) and value.endswith('.exs') and row.startswith('SFile')):
            continue
        prefix = next((p for p in PREFIXES if value.startswith(p)), None)
        if prefix is None:
            raise ValueError('unknown media root')
        name = value[len(prefix):]
        if any(not part or part.startswith('.') or ':' in part or '\\' in part for part in name.split('/')):
            raise ValueError('invalid media path')
        path = samples / name
        if path not in cache:
            cache[path] = digest(contents(path, 40 * 1024 * 1024))
        ordered.append(cache[path])
    return digest('\n'.join(ordered).encode()), len(ordered)


def audit(bundle, bundled, revisions, media):
    samples = bundle / 'Samples/Alchemy Samples'
    cache, errors = {}, {}
    seen = set()
    references = 0
    for origin, folder in [('factory', bundle), ('bundled', bundled)]:
        root = folder / 'Plug-In Settings/Alchemy'
        for preset in sorted(root.rglob('*.acp')):
            relative = origin + '/' + preset.relative_to(root).as_posix()
            location = digest(relative.encode())
            seen.add(location)
            try:
                data = contents(preset, 8 * 1024 * 1024)
                revision = digest(data)
                if revision != revisions.get(location):
                    raise ValueError('unrecognized preset revision')
                actual, count = measure(data, samples, cache)
                if media.get(revision) != actual:
                    raise ValueError('media mismatch')
                references += count
            except (OSError, ValueError) as error:
                errors[relative] = 'unreadable file' if isinstance(error, OSError) else str(error)
    if not revisions or set(revisions.values()) != set(media):
        errors['inventory'] = 'missing or inconsistent tables'
    if set(revisions) - seen:
        errors['missing_presets'] = len(set(revisions) - seen)
    return dict(presets=len(seen), verified_references=references, files=len(cache),
                types=Counter(p.suffix.lower() for p in cache), errors=errors)


if __name__ == '__main__':
    source = Path(__file__).resolve().parents[1] / 'Sources/LogicProMCP/Instruments'

    def table(name):
        return dict(re.findall(r'"([a-f0-9]{64})": "([a-f0-9]{64})"', (source / name).read_text()))

    report = audit(Path.home() / 'Music/Logic Pro Library.bundle',
                   Path('/Applications/Logic Pro.app/Contents/Resources/Library.bundle'),
                   table('AlchemyInstalledRevisions.swift'), table('AlchemyInstalledMedia.swift'))
    print(json.dumps(report, sort_keys=True))
    sys.exit(1 if report['errors'] else 0)
