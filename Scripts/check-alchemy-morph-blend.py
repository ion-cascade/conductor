"""Verify the two fixed-phase saw sources in the eight-note Alchemy blend project."""
import argparse
import hashlib
import json
import math
import runpy
import wave
from pathlib import Path

audio = runpy.run_path(str(Path(__file__).with_name("check-alchemy-zone-mix.py")))
NAMES = ("centre_on", "centre_off", "centre_reopened", "left", "quarter_off",
         "quarter_on", "quarter_reopened", "restored")


def level(reference, values):
    # Measure a level change, rejecting a different waveform at a similar RMS.
    power = sum(x*x for x in values)
    baseline = sum(x*x for x in reference)
    dot = sum(x*y for x, y in zip(reference, values))
    if min(power, baseline) <= 1e-7 * len(values) or dot < 0.9999 * math.sqrt(power * baseline):
        raise ValueError("Silent or changed tone")
    return 10 * math.log10(power / len(values))


def verify(data):
    for original, other in (("centre_off", "centre_reopened"), ("quarter_on", "quarter_reopened"),
                            ("centre_on", "restored")):
        if data[original] != data[other]:
            raise ValueError(f"{other} PCM differs from {original}")
    # At the centre, A and B each have a quarter weight. C and D are off.
    # On the upper edge X=0.25 weights A and B by 0.75 and 0.25.
    report = {}
    for n in range(8):
        start = 100 + n * 1000
        reference = audio["window"](data["left"], 0, start)
        if any(audio["window"](data["left"], 1, start)):
            raise ValueError(f"Right channel leaked at left endpoint on note {n+1}")
        audio["require_tone"](reference, 440 * 2**(-21/12), 0.35)
        full = level(reference, reference)
        for name in ("centre_on", "centre_off", "quarter_off", "quarter_on"):
            levels = [level(reference, audio["window"](data[name], channel, start)) for channel in (0, 1)]
            if n and any(abs(a-b) > 0.01 for a, b in zip(levels, report[name])):
                raise ValueError(f"{name} changed on note {n+1}")
            report[name] = levels
            weights = (0.25, 0.25) if name.startswith("centre") else (0.75, 0.25)
            for channel, weight in enumerate(weights):
                gain = math.sin(weight * math.pi / 2) if name.endswith("_on") else weight
                if abs(levels[channel] - full - 20 * math.log10(gain)) > 0.01:
                    raise ValueError(f"Wrong {name} gain in channel {channel+1} on note {n+1}")
    return {name: [round(v, 4) for v in row] for name, row in report.items()}


def check(paths):
    if len({(p.stat().st_dev, p.stat().st_ino) for p in paths}) != len(NAMES):
        raise ValueError("Supply eight independent files")
    data = {name: audio["pcm"](path) for name, path in zip(NAMES, paths)}
    return {"rms_dbfs": verify(data), "pcm_sha256": {k: hashlib.sha256(v).hexdigest() for k, v in data.items()}}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in NAMES:
        parser.add_argument(name, type=Path)
    try:
        print(json.dumps(check(list(vars(parser.parse_args()).values())), indent=2))
    except (OSError, EOFError, ValueError, wave.Error) as error:
        parser.error(str(error))
