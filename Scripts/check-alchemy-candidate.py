"""Check which macOS executable a disposable Alchemy bridge is running before a live test."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import subprocess
import sys


def command(*args):
    return subprocess.check_output(args, text=True, timeout=10)


def process(pid_file, executable, run):
    bridge = int(pid_file.read_text().strip())
    if bridge <= 1:
        raise ValueError('Invalid bridge process')
    children = run('/usr/bin/pgrep', '-P', str(bridge)).split()
    if len(children) != 1 or not children[0].isdigit() or int(children[0]) <= 1:
        raise ValueError('Expected one live server child')
    child = children[0]
    # The first text record is the program. Later text records can be
    # libraries. A matching filename alone misses an atomically replaced file.
    lines = run('/usr/sbin/lsof', '-a', '-p', child, '-d', 'txt', '-F', 'piDn').splitlines()
    if lines[:2] != ['p' + child, 'ftxt']:
        raise ValueError('Missing executable mapping')
    fields = {}
    for line in lines[2:]:
        if line.startswith(('f', 'p')):
            break
        if not line or line[0] in fields:
            raise ValueError('Ambiguous executable mapping')
        fields[line[0]] = line[1:]
    info = executable.stat()
    if (set(fields) != set('Din') or int(fields['D'], 0) != info.st_dev
            or int(fields['i']) != info.st_ino or not Path(fields['n']).samefile(executable)):
        raise ValueError('Running server differs from the staged executable')
    return bridge, int(child), info.st_dev, info.st_ino, info.st_mtime_ns, info.st_size


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as file:
        for block in iter(lambda: file.read(1024 * 1024), b''):
            result.update(block)
    return result.hexdigest()


def verify(pid_file, executable, candidate=None, run=command, *, archived_sha256=None):
    """Supply either a separate build or its previously verified off-host digest."""
    if (candidate is None) == (archived_sha256 is None):
        raise ValueError('Supply exactly one independent candidate reference')
    if archived_sha256 is not None and not re.fullmatch('[0-9a-f]{64}', archived_sha256):
        raise ValueError('Invalid archived SHA-256')
    identity = process(pid_file, executable, run)
    if candidate is not None and candidate.samefile(executable):
        raise ValueError('Expected an independent candidate build')
    expected = digest(candidate) if candidate is not None else archived_sha256
    if digest(executable) != expected:
        raise ValueError('Running server differs from the candidate build')
    if identity != process(pid_file, executable, run):
        raise ValueError('Server changed during verification')
    return dict(bridge_pid=identity[0], server_pid=identity[1], sha256=expected)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pid_file', type=Path)
    parser.add_argument('executable', type=Path)
    reference = parser.add_mutually_exclusive_group(required=True)
    reference.add_argument('candidate', type=Path, nargs='?')
    reference.add_argument('--archived-sha256', help='Verified off-host build digest recorded before Mac cleanup')
    args = parser.parse_args()
    try:
        print(json.dumps(verify(**vars(args))))
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
