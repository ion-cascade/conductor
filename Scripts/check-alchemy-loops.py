"""Verify paired Logic renders of the two-zone sampler used for loop checks."""
import argparse
import cmath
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


def early_frequency(data, channel):
    """Estimate drift around the fixture's 220 Hz sine before its first loop."""
    length = RATE // 10
    basis = [cmath.exp(-2j * math.pi * 220 * j / RATE) for j in range(length)]
    phases = []
    for window in range(1, 10):
        start = window * length * STRIDE + channel * 3
        vector = sum(weight * int.from_bytes(data[i:i+3], 'little', signed=True)
                     for i, weight in zip(range(start, start + length * STRIDE, STRIDE), basis))
        if abs(vector) * 2 / (length * 8388608) < 0.01:
            raise ValueError('Missing 220 Hz tone before loop')
        phases.append(vector)
    steps = [cmath.phase(b / a) for a, b in zip(phases, phases[1:])]
    if max(steps) - min(steps) > 0.002:
        raise ValueError('Unstable tone before loop')
    return 220 + sum(steps) / (2 * math.pi * 0.8)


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


def point_difference(base, moved):
    """Measure the loop edit and report any residual after the next note starts."""
    result = []
    for channel in (0, 1):
        offset = channel * 3
        first = next((i // STRIDE for i in range(offset, SECOND_ZONE, STRIDE)
                      if base[i:i+3] != moved[i:i+3]), None)
        if first is None or not 1110 * 48 <= first < 1140 * 48:
            raise ValueError(f'Unexpected first loop change on channel {channel + 1}')
        last, peak = None, 0
        for i in range(SECOND_ZONE + offset, len(base), STRIDE):
            if base[i:i+3] != moved[i:i+3]:
                last = i // STRIDE
                delta = int.from_bytes(base[i:i+3], 'little', signed=True) - int.from_bytes(
                    moved[i:i+3], 'little', signed=True)
                peak = max(peak, abs(delta))
        result.append(dict(first_frame=first, last_overlap_frame=last, peak_overlap_counts=peak))
    return result


def measure_sum(mix, tail, peer):
    """Measure residuals across the entire print, including audio before note-on."""
    result = []
    for channel in (0, 1):
        first, last, count, peak = None, None, 0, 0
        peer_start, tail_end = None, None
        for i in range(channel * 3, len(mix), STRIDE):
            a, b, c = (int.from_bytes(x[i:i+3], 'little', signed=True) for x in (mix, tail, peer))
            if c and peer_start is None:
                peer_start = i // STRIDE
            if b:
                tail_end = i // STRIDE
            error = abs(a - b - c)
            if error:
                if first is None:
                    first = i // STRIDE
                last = i // STRIDE
                peak = max(peak, error)
                count += 1
        result.append(dict(first_frame=first, last_frame=last, frames=count, peak_counts=peak,
                           peer_start_frame=peer_start, tail_end_frame=tail_end))
    return result


def check_separate(read):
    base, moved = read('ptbase'), read('ptmove')
    tail, edited = read('tailbase'), read('tailmove')
    peer = read('peerbase')
    if peer != read('peeredit') or peer != read('peeredit-back'):
        raise ValueError('Isolated second zone changed')
    if base != read('sepreset'):
        raise ValueError('Isolation reset mismatch')
    for channel in (0, 1):
        for start in (4600, 6100):
            if rms(peer, start, start + 600, channel) < 0.001:
                raise ValueError(f'Missing second-zone note in channel {channel + 1}')
    if any(peer[:4*RATE*STRIDE]) or any(tail[5*RATE*STRIDE:]) or any(edited[5*RATE*STRIDE:]):
        raise ValueError('Unexpected audio from an excluded note')
    return dict(peer_sha256=hashlib.sha256(peer).hexdigest(),
                original_sum_residual=measure_sum(base, tail, peer),
                edited_sum_residual=measure_sum(moved, edited, peer),
                isolated_tail_changes=point_difference(tail, edited),
                mixed_changes=point_difference(base, moved))


def check(folder, crossfades=False, points=False, separate=False):
    seen = set()

    def read(name):
        path = folder / (name + '.wav')
        stat = path.stat()
        identity = (stat.st_dev, stat.st_ino)
        if identity in seen:
            raise ValueError(f'{path}: reused bounce file')
        seen.add(identity)
        return load(path)

    if separate:
        return check_separate(read)
    if points:
        baseline, moved = read('ptbase'), read('ptmove')
        if moved != read('ptmove-back') or baseline != read('ptreset'):
            raise ValueError('Loop point recall or reset mismatch')
        reference, short = read('ptreference'), read('ptshort')
        if short[SECOND_ZONE:] != reference[SECOND_ZONE:]:
            raise ValueError('Second zone changed with short release')
        faded = read('ptfade')
        if faded in (baseline, moved) or faded != read('ptfade-back'):
            raise ValueError('Loop crossfade edit or recall mismatch')
        return dict(original_release=point_difference(baseline, moved),
                    short_release=point_difference(reference, short),
                    original_isolation_passed=baseline[SECOND_ZONE:] == moved[SECOND_ZONE:],
                    fade_isolation_passed=baseline[SECOND_ZONE:] == faded[SECOND_ZONE:])
    if crossfades:
        baseline = read('xfbase')
        short, long = read('xfshort'), read('xflong')
        result = {name: compare(name, baseline, data, read(name + '-back'))
                  for name, data in [('xfshort', short), ('xflong', long)]}
        result['first_changed_frame'] = compare_crossfades(baseline, short, long, read('xfreset'))
        result['early_hz'] = {name: [round(early_frequency(audio, ch), 6) for ch in (0, 1)]
                              for name, audio in [('off', baseline), ('short', short), ('long', long)]}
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
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument('--separate', action='store_true', help='Check independently isolated zones and their sum')
    modes.add_argument('--points', action='store_true', help='Measure the eight loop point bounces')
    modes.add_argument('--crossfades', action='store_true', help='Check the six loop crossfade bounces')
    args = parser.parse_args()
    try:
        result = check(args.folder, args.crossfades, args.points, args.separate)
        print(json.dumps(result, indent=2))
        if args.separate and any(channel['frames'] for key in ('original_sum_residual', 'edited_sum_residual')
                                 for channel in result[key]):
            parser.exit(1, 'Isolated zones do not sum exactly to both mixes\n')
        if args.points and not (result['original_isolation_passed'] and result['fade_isolation_passed']):
            parser.exit(1, 'Loop point audio differs after the second zone starts\n')
    except (ValueError, OSError, EOFError, wave.Error) as error:
        parser.error(str(error))
