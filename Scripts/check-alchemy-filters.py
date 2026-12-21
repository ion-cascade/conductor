"""Compare one or two filter controls on a deterministic Alchemy patch."""
import argparse
import hashlib
import math
import wave

FRAMES = 8 * 48000


def load(path):
    with wave.open(str(path), 'rb') as stream:
        if stream.getparams()[:5] != (2, 3, 48000, FRAMES, 'NONE'):
            raise ValueError(f'{path} needs eight seconds of 48 kHz stereo PCM24')
        data = stream.readframes(FRAMES)
        if len(data) != FRAMES * 6:
            raise ValueError(f'{path} contains truncated PCM')
        return data


def channels(data):
    for offset in (0, 3):
        yield [int.from_bytes(data[i:i + 3], 'little', signed=True)
               for i in range(offset, len(data), 6)]


def deviation(values):
    mean = sum(values) / len(values)
    return math.sqrt(sum((x - mean)**2 for x in values) / len(values)) / 8388608


def compare(base, main, both, reopened, source, reset):
    if both != reopened or base != reset:
        raise ValueError('Reopen or reset changed the audio')
    check_differences([base, main, both, source],
                      [(0, 1, 'Main'), (0, 3, 'Source'), (1, 2, 'Source'), (3, 2, 'Main')])


def compare_single(base, edited, reopened, reset):
    if edited != reopened or base != reset:
        raise ValueError('Reopen or reset changed the audio')
    check_differences([base, edited], [(0, 1, 'Edited')])


def check_differences(cases, pairs):
    base = cases[0]
    if not base or len(base) % 6 or any(len(d) != len(base) for d in cases):
        raise ValueError('Expected equal, nonempty stereo recordings')
    for side, signals in enumerate(zip(*(channels(d) for d in cases)), 1):
        for signal in signals:
            if max(signal) >= 8388607 or min(signal) <= -8388608 or deviation(signal) <= 1e-5:
                raise ValueError(f'Clipped or missing signal on channel {side}')
        for a, b, control in pairs:
            if deviation([x - y for x, y in zip(signals[a], signals[b])]) <= 1e-5:
                raise ValueError(f'{control} control failed the difference check on channel {side}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--single', action='store_true', help='test one control with four bounces')
    parser.add_argument('files', nargs='+', help='base, main, both, reopened, source and reset WAVs, '
                        'or base, edited, reopened and reset with --single')
    args = parser.parse_args()
    labels = (('base', 'edited', 'reopened', 'reset') if args.single else
              ('base', 'main', 'both', 'reopened', 'source', 'reset'))
    if len(args.files) != len(labels):
        parser.error('Expected these WAV files in order — ' + ', '.join(labels))
    try:
        recordings = {k: load(v) for k, v in zip(labels, args.files)}
        for name, pcm in recordings.items():
            print(name, hashlib.sha256(pcm).hexdigest(), flush=True)
        checker = compare_single if args.single else compare
        checker(**recordings)
    except (EOFError, OSError, ValueError, wave.Error) as error:
        parser.exit(1, f'{error}\n')
