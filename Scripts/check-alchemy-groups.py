"""Verify the attack and release groups in the 120 BPM two-zone fixture."""
import argparse
import json
import runpy
import wave
from pathlib import Path

pcm = runpy.run_path(str(Path(__file__).with_name("check-alchemy-zone-mix.py")))["pcm"]


def compare(original, merged, native, split, reopened, muted, undo):
    if original != merged or original != undo:
        raise ValueError("Merging did not restore the original sound")
    if split != reopened or split != native:
        raise ValueError("Split differs from the reference or reopened audio")
    if not split or len(split) % 6 or len(split) != len(muted) or len(original) != len(split):
        raise ValueError("Expected equal stereo PCM24 bounces")
    result = []
    # The first held note ends at 4 s. Allow one millisecond for timing
    # around note-off. No other note should trigger the second sample.
    for ch in (0, 1):
        def samples(data):
            return [int.from_bytes(data[i:i+3], 'little', signed=True)
                    for i in range(3 * ch, len(data), 6)]
        base, attack, full = map(samples, (original, muted, split))
        for channel in (base, attack, full):
            if (max(channel) >= 8388607 or min(channel) <= -8388608 or
                    max(map(abs, channel[:4*48000])) < 840):
                raise ValueError("Clipped or missing attack")
        delta = [x - y for x, y in zip(full, attack)]
        changed = [i for i, value in enumerate(delta) if value]
        if not changed or max(map(abs, delta)) < 840:
            raise ValueError("No audible-level release difference")
        if not (191952 <= changed[0] <= 192048 and 192048 < changed[-1] < 216000):
            raise ValueError("Unexpected release timing or later note difference")
        result.append(dict(channel=ch+1, first_frame=changed[0], last_frame=changed[-1],
                           peak_difference=max(map(abs, delta)) / 8388608))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for label in ("original", "merged", "native", "split", "reopened", "muted", "undo"):
        parser.add_argument(label, type=Path)
    try:
        print(json.dumps(compare(**{k: pcm(p) for k, p in vars(parser.parse_args()).items()})))
    except (EOFError, OSError, ValueError, wave.Error) as error:
        parser.exit(1, f"{error}\n")
