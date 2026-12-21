"""Verify paired Logic renders of the two-zone sampler used for loop checks."""
import argparse
import hashlib
import json
import math
import wave
from pathlib import Path

RATE = 48000
STRIDE = 6
FRAMES = 8 * RATE
SECOND_ZONE = RATE * 9 // 2 * STRIDE


def load(path):
    with wave.open(str(path), 'rb') as f:
        if f.getparams()[:5] != (2, 3, RATE, FRAMES, 'NONE'):
            raise ValueError(f'{path}: expected eight seconds of stereo PCM24 at 48 kHz')
        data = f.readframes(FRAMES)
        if len(data) != FRAMES * STRIDE:
            raise ValueError(f'{path}: truncated audio')
    return data


def rms(data, start_ms, end_ms, channel):
    first = start_ms * 48 * STRIDE + channel * 3
    end = end_ms * 48 * STRIDE
    samples = range(first, end, STRIDE)
    power = sum(int.from_bytes(data[i:i+3], 'little', signed=True)**2 for i in samples)
    return math.sqrt(power / len(samples)) / 8388608


def compare(mode, baseline, direct, reopened):
    if direct != reopened:
        raise ValueError(f'Mode {mode}: reopened audio changed')
    if direct[SECOND_ZONE:] != baseline[SECOND_ZONE:]:
        raise ValueError(f'Mode {mode}: second zone changed')
    if mode == 1 and direct != baseline:
        raise ValueError('Restoring mode 1 did not restore the original audio')
    for channel in (0, 1):
        for start in (100, 4600, 6100):
            if rms(direct, start, start + 600, channel) < 0.001:
                raise ValueError(f'Mode {mode}: missing note in channel {channel + 1}')
        held = rms(direct, 2500, 3500, channel)
        if mode == 0 and held > 1e-6:
            raise ValueError('Mode 0 kept playing after the sample ended')
        if mode == 1 and held < 0.001:
            raise ValueError('Mode 1 stopped during the held note')
    return hashlib.sha256(direct).hexdigest()


def check_relationships(hashes):
    # These equivalences are specific to the held note on this sample map.
    if hashes[1] != hashes[2] or len({hashes[i] for i in (4, 5, 6)}) != 1:
        raise ValueError('Expected matching groups 1/2 and 4/5/6')
    if len({hashes[i] for i in (0, 1, 3, 4)}) != 4:
        raise ValueError('Modes 0, 1, 3 and 4 must produce distinct audio')


def compare_crossfades(base, short, long, reset):
    if reset != base:
        raise ValueError('Disabling the crossfade did not restore the original audio')
    if base == short or base == long:
        raise ValueError('Crossfade did not change the audio')
    starts = []
    for channel in (0, 1):
        first = next((i // STRIDE for i in range(3 * channel, SECOND_ZONE, STRIDE)
                      if short[i:i+3] != long[i:i+3]), None)
        if first is None or not 1390 * 48 <= first < 1410 * 48:
            raise ValueError(f'Unexpected crossfade start on channel {channel + 1}')
        starts.append(first)
    return starts


def check(folder, crossfades=False):
    seen = set()

    def read(name):
        path = folder / (name + '.wav')
        stat = path.stat()
        identity = (stat.st_dev, stat.st_ino)
        if identity in seen:
            raise ValueError(f'{path}: reused bounce file')
        seen.add(identity)
        return load(path)

    if crossfades:
        baseline = read('xfbase')
        short, long = read('xfshort'), read('xflong')
        result = {name: compare(name, baseline, data, read(name + '-back'))
                  for name, data in [('xfshort', short), ('xflong', long)]}
        result['first_changed_frame'] = compare_crossfades(baseline, short, long, read('xfreset'))
        return result
    baseline = read('baseline')
    hashes = {
        mode: compare(mode, baseline, read(f'loop{mode}'), read(f'loop{mode}-back'))
        for mode in range(7)
    }
    check_relationships(hashes)
    return hashes


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('--crossfades', action='store_true', help='Check the six loop crossfade bounces')
    args = parser.parse_args()
    try:
        print(json.dumps(check(args.folder, args.crossfades), indent=2))
    except (ValueError, OSError, EOFError, wave.Error) as error:
        parser.error(str(error))
