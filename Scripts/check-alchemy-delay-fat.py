"""Check the 120 BPM fixed-phase Slapback filter switch experiment."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import runpy
import wave

pcm = runpy.run_path(str(Path(__file__).with_name("check-alchemy-zone-mix.py")))["pcm"]
NAMES = ("original", "first", "both", "reopened", "cutoff", "restored")


def difference(left, right):
    sums = [0, 0]
    for i in range(0, len(left), 3):
        delta = (int.from_bytes(left[i:i+3], "little", signed=True)
                 - int.from_bytes(right[i:i+3], "little", signed=True))
        sums[(i // 3) % 2] += delta * delta
    return [round(10 * math.log10(max(total, 1) / (len(left) // 6) / 2**46), 4) for total in sums]


def require_headroom(name, data):
    for channel in range(2):
        peak = max(abs(int.from_bytes(data[i:i+3], "little", signed=True))
                   for i in range(channel * 3, len(data), 6))
        if peak >= 2**23 - 1:
            raise ValueError(f"{name} reaches the PCM24 ceiling on channel {channel + 1}")
        if peak == 0:
            raise ValueError(f"{name} is silent on channel {channel + 1}")


def verify(data):
    for name, samples in data.items():
        require_headroom(name, samples)
    if data["original"] != data["restored"]:
        raise ValueError("Restoring the switches and cutoff changed the original PCM")
    if data["both"] != data["reopened"]:
        raise ValueError("Reopening changed the edited PCM")
    report = {}
    for a, b in (("original", "first"), ("first", "both"), ("both", "cutoff")):
        change = difference(data[a], data[b])
        if min(change) < -90:
            raise ValueError(f"No clear change in both channels between {a} and {b}")
        report[b] = change
    return {"difference_rms_dbfs": report, "reopened_pcm_sha256": hashlib.sha256(data["both"]).hexdigest()}


def check(files):
    if len({(p.stat().st_dev, p.stat().st_ino) for p in files.values()}) != len(NAMES):
        raise ValueError("Supply six independent WAV files")
    return verify({key: pcm(path) for key, path in files.items()})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in NAMES:
        parser.add_argument(name, type=Path)
    try:
        print(json.dumps(check(vars(parser.parse_args())), indent=2))
    except (OSError, EOFError, wave.Error, ValueError) as error:
        parser.error(str(error))
