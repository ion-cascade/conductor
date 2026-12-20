"""Read-only comparison of Logic's Alchemy browser, factory files and Conductor revisions."""
import hashlib
import json
import re
import sqlite3
import sys
from collections import Counter
from contextlib import closing
from pathlib import Path


def audit(home, revisions):
    root = home / 'Music/Logic Pro Library.bundle/Plug-In Settings/Alchemy'
    database = home / 'Music/Audio Music Apps/Plug-In Settings/Alchemy/Alchemy_Preset_Ratings_And_Tags.db'
    known = dict(re.findall(r'"([a-f0-9]{64})": "([a-f0-9]{64})"', revisions))
    if not known or not root.is_dir() or root.is_symlink() or database.is_symlink():
        raise ValueError('Missing revisions or unexpected library layout')
    with closing(sqlite3.connect(database.as_uri() + '?mode=ro', uri=True)) as db:
        records = db.execute('SELECT item_name, storage_path, enabled FROM items').fetchall()
    paths, names, versions = Counter(), Counter(), Counter()
    errors = Counter()
    for name, path, enabled in records:
        if not isinstance(path, str) or not path.startswith(str(root) + '/'):
            errors['outside_factory_root'] += 1
            continue
        item = Path(path)
        if str(item) != path or item.resolve() != item or not item.is_file() or item.suffix != '.acp':
            errors['invalid_or_missing_file'] += 1
            continue
        if enabled != 1:
            errors['disabled'] += 1
        if item.stem != name:
            errors['title_mismatch'] += 1
        relative = item.relative_to(root).as_posix()
        paths[relative] += 1
        names[name] += 1
        if item.stat().st_size > 8 * 1024 * 1024:
            errors['oversized'] += 1
            continue
        data = item.read_bytes()
        location = hashlib.sha256(('factory/' + relative).encode()).hexdigest()
        if known.get(location) != hashlib.sha256(data).hexdigest():
            errors['unrecognized_revision'] += 1
        match = re.search(rb'^Version = ([0-9]+)\r?$', data, re.MULTILINE)
        if not match:
            errors['unknown_version'] += 1
        else:
            versions[match.group(1).decode()] += 1
    installed = {p.relative_to(root).as_posix() for p in root.rglob('*.acp')}
    if not paths:
        errors['empty_factory'] += 1
    if installed.difference(paths):
        errors['unindexed_files'] = len(installed.difference(paths))
    duplicates = sum(n - 1 for n in paths.values())
    if duplicates:
        errors['duplicate_paths'] = duplicates
    # Duplicate display names are distinct selections when paths differ.
    return dict(entries=len(records), files=len(installed), indexed_paths=len(paths),
                duplicate_titles=sum(n > 1 for n in names.values()), versions=versions, errors=errors)


if __name__ == '__main__':
    source = Path(__file__).resolve().parents[1] / 'Sources/LogicProMCP/Instruments/AlchemyInstalledRevisions.swift'
    report = audit(Path.home(), source.read_text())
    print(json.dumps(report, sort_keys=True))
    sys.exit(1 if report['errors'] else 0)
