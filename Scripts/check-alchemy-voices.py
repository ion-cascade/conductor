"""Check paired Alchemy voice renders, without Logic or NumPy."""
import argparse
import json
import math
import wave
from pathlib import Path


RATE = 48000
FRAMES = RATE * 3 // 5
# Two chords entered in different orders. Each source occupies its own octave.
CHORDS = ((57, 64, 60), (60, 53, 57))
OFFSETS = (-12, 0, 12, 24)


def expected_notes(chord, count, priorities):
    held = chord[:count]
    if priorities:
        return tuple(note + offset for note, offset in
                     zip((held[-1], held[0], min(held), max(held)), OFFSETS))
    return tuple(note + offset for offset in OFFSETS for note in held)


def tone_power(samples, note):
    """Goertzel power at the exact equal-tempered frequency, in mean-square units."""
    hz = 440 * 2 ** ((note - 69) / 12)
    coefficient = 2 * math.cos(2 * math.pi * hz / RATE)
    recent = previous = 0.0
    for value in samples:
        recent, previous = value + coefficient * recent - previous, recent
    return 2 * (recent ** 2 + previous ** 2 - coefficient * recent * previous) / len(samples) ** 2


def check_window(samples, notes):
    if len(samples) != FRAMES:
        raise ValueError('Incomplete audio window')
    power = sum(x * x for x in samples) / FRAMES
    if power < 1e-8 or any(abs(x) >= 0.99999 for x in samples):
        raise ValueError('Silent or clipped window')
    energy = [tone_power(samples, note) / power for note in notes]
    # Equal-level sine oscillators. Require every note and reject extra tones
    # even if the expected notes are also present.
    if min(energy) < 0.35 / len(notes) or sum(energy) < 0.95:
        raise ValueError(f'Expected MIDI pitches {notes}, tone power ratios '
                         f'{[round(part, 3) for part in energy]}')
    return round(sum(energy), 4)


def check_saw_window(samples, note):
    # Initialized Alchemy uses a random start phase. Compare spectral power
    # for the three strongest saw partials independently in each channel.
    if len(samples) != FRAMES:
        raise ValueError('Incomplete audio window')
    power = sum(x * x for x in samples) / FRAMES
    if power < 1e-8 or any(abs(x) >= 0.99999 for x in samples):
        raise ValueError('Silent or clipped window')
    ratios = [tone_power(samples, note + 12 * math.log2(k)) / power for k in (1, 2, 3)]
    # A saw has power proportional to 1/k². A sine alone, a second pitch
    # or a large contribution from the neighbouring chord must fail.
    if any(abs(part * k * k - 0.61) > 0.1 for k, part in enumerate(ratios, 1)):
        raise ValueError(f'Expected saw on note {note}, partial power ratios {ratios}')
    return round(sum(ratios), 4)


def windows(mode):
    if mode == 'control':
        for tenths, note in ((3, 48), (47, 52), (62, 55)):
            yield tenths * RATE // 10, (note,)
    elif mode in ('newest', 'oldest'):
        yield 38 * RATE // 10, tuple(range(48, 80))
        first = 49 if mode == 'newest' else 48
        yield 61 * RATE // 10, tuple(range(first, first + 32))
    elif mode in ('poly', 'priority'):
        for group, chord in enumerate(CHORDS):
            for index in range(3):
                start = RATE * (4 * group + index) + RATE * 3 // 10
                yield start, expected_notes(chord, index + 1, mode == 'priority')
    else:
        raise ValueError('Unknown Alchemy voice fixture')


def check(path, mode):
    scores = []
    with wave.open(str(path), 'rb') as wav:
        if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate(), wav.getnframes()) != (2, 3, RATE, RATE * 8):
            raise ValueError('Expected an eight-second stereo 48 kHz 24-bit PCM WAV')
        for start, notes in windows(mode):
            wav.setpos(start)
            data = wav.readframes(FRAMES)
            if len(data) != 6 * FRAMES:
                raise ValueError('Truncated stereo file')
            for channel in (0, 1):
                samples = [int.from_bytes(data[i:i + 3], 'little', signed=True) / 8388608
                           for i in range(3 * channel, len(data), 6)]
                try:
                    if mode == 'control':
                        scores.append(check_saw_window(samples, notes[0]))
                    else:
                        scores.append(check_window(samples, notes))
                except ValueError as error:
                    raise ValueError(f'{path}, {start / RATE}s, channel {channel + 1}, {error}') from error
        wav.setpos(RATE * 8 - 1)
        if len(wav.readframes(1)) != 6:
            raise ValueError('Missing final frame')
    return dict(windows=len(scores), minimum_tone_power_ratio=min(scores))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=('poly', 'priority', 'newest', 'oldest', 'control'))
    parser.add_argument('before', type=Path)
    parser.add_argument('reopened', type=Path)
    args = parser.parse_args()
    try:
        if args.before.samefile(args.reopened):
            raise ValueError('Supply separate before and reopened bounces')
        print(json.dumps({label: check(path, args.mode) for label, path in
                          [('before', args.before), ('reopened', args.reopened)]}))
    except (ValueError, OSError, EOFError, wave.Error) as error:
        parser.error(str(error))
