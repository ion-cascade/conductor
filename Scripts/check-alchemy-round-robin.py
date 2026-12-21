"""Check stereo note order in the 120 BPM Alchemy sampler rotation fixture."""
import argparse
import hashlib
import json
import runpy
import wave
from pathlib import Path

audio = runpy.run_path(str(Path(__file__).with_name("check-alchemy-zone-mix.py")))
# All four samples use MIDI root 48. Three successive notes play at
# 0, 4.5 and 6 seconds. Analyse before the first sample changes timbre.
ROOTS = (220, 330, 440, 550)
NOTES = ((50, 48), (4550, 52), (6050, 55))


def verify(data, order, eight=False):
    if order not in ("both", "merged") and (
            len(order) not in (2, 3, 4) or sorted(order) != list("1234"[:len(order)])):
        raise ValueError("Expected a permutation of groups 1 to N, both or merged")
    if eight and order in ("both", "merged"):
        raise ValueError("Use a numbered order with the eight-note fixture")
    notes = [(50 + 1000 * i, 48) for i in range(8)] if eight else NOTES
    frequencies = []
    for i, (start, note) in enumerate(notes):
        if order == "both":
            roots = ROOTS[:2]
        elif order == "merged":
            # Restoring the original key ranges also restores zone 2's root to 55.
            roots = (220 if i == 0 else 330 * 2**(-7/12),)
        else:
            roots = (ROOTS[int(order[i % len(order)]) - 1],)
        expected = [root * 2**((note-48)/12) for root in roots]
        for side in (0, 1):
            values = audio["window"](data, side, start)
            for hz in expected:
                audio["require_tone"](values, hz, 0.44 if order == "both" else 0.95)
        frequencies.append([round(hz, 3) for hz in expected])
    return frequencies


def check(order, bounce, repeat=None, eight=False):
    data = audio["pcm"](bounce)
    frequencies = verify(data, order, eight)
    if repeat is not None:
        if bounce.samefile(repeat):
            raise ValueError("Supply two independent bounces")
        if data != audio["pcm"](repeat):
            raise ValueError("Repeated PCM differs")
    return {"order": order, "expected_hz": frequencies, "pcm_sha256": hashlib.sha256(data).hexdigest()}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--eight", action="store_true", help="eight repeated MIDI 48 notes, one per second")
    parser.add_argument("order", help="group order such as 21 or 231, both, or merged")
    parser.add_argument("bounce", type=Path)
    parser.add_argument("repeat", type=Path, nargs="?")
    try:
        print(json.dumps(check(**vars(parser.parse_args()))))
    except (OSError, EOFError, ValueError, wave.Error) as error:
        parser.exit(1, f"{error}\n")
