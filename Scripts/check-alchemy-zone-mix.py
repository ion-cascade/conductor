"""Check the 120 BPM two-zone sampler and two-note Alchemy control fixture."""
import argparse
import hashlib
import json
import math
import wave
from pathlib import Path

RATE = 48_000
FRAMES = 8 * RATE
STRIDE = 6


def pcm(path):
    with wave.open(str(path), 'rb') as stream:
        if stream.getparams()[:5] != (2, 3, RATE, FRAMES, 'NONE'):
            raise ValueError(f'{path}: expected eight seconds of 48 kHz stereo PCM24')
        data = stream.readframes(FRAMES)
        if len(data) != STRIDE * FRAMES:
            raise ValueError(f'{path}: truncated PCM')
        return data


def window(data, channel, start_ms):
    start = start_ms * 48 * STRIDE + channel * 3
    return [int.from_bytes(data[i:i + 3], 'little', signed=True) / 8388608
            for i in range(start, start + 150 * 48 * STRIDE, STRIDE)]


def require_tone(values, hz, minimum_fraction):
    # Goertzel power compared with all energy in this channel and window.
    coeff = 2 * math.cos(2 * math.pi * hz / RATE)
    a = b = 0.0
    for v in values:
        a, b = v + coeff * a - b, a
    power = sum(v * v for v in values) / len(values)
    tone = 2 * (a*a + b*b - coeff*a*b) / len(values)**2
    if power < 1e-5 or tone < power * minimum_fraction:
        raise ValueError(f'Missing {hz:.2f} Hz component')


def check(solo, baseline, repeat, reopened):
    paths = [Path(p).resolve(strict=True) for p in (solo, baseline, repeat, reopened)]
    if len({(p.stat().st_dev, p.stat().st_ino) for p in paths}) != 4:
        raise ValueError('Supply four distinct bounce files')
    lead, mix, second, recall = map(pcm, paths)
    if mix != second:
        raise ValueError('Repeated mix differs from baseline')
    if mix != recall:
        raise ValueError('Reopened mix differs from baseline')
    # After the control release the full mix must be exactly the sampler.
    tail = RATE * STRIDE * 3 // 2
    if mix[tail:] != lead[tail:]:
        raise ValueError('Mix changed outside the control interval')
    for channel in (0, 1):
        for start, hz in [(50, 220), (550, 220), (1500, 220), (4600, 330 * 2**(-3/12)), (6100, 330)]:
            require_tone(window(lead, channel, start), hz, 0.95)
        for start, note in [(50, 60), (550, 67)]:
            full = window(mix, channel, start)
            require_tone(full, 220, 0.25)
            residual = [x-y for x, y in zip(full, window(lead, channel, start))]
            require_tone(residual, 440 * 2**((note-69)/12), 0.35)
    return {'frames': FRAMES, 'mix_pcm_sha256': hashlib.sha256(mix).hexdigest(),
            'solo_pcm_sha256': hashlib.sha256(lead).hexdigest()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('solo', 'baseline', 'repeat', 'reopened'):
        parser.add_argument(name, type=Path)
    try:
        print(json.dumps(check(**vars(parser.parse_args())), indent=2))
    except (OSError, ValueError, EOFError, wave.Error) as error:
        parser.error(str(error))
