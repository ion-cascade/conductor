"""Compare independent Swampy Lead exports and bounces for each rack filter edit.

Supply a JSON object keyed by base, type and reset. Each value contains two
arrays (before and after reopening), each listing state JSON, ACP copy,
render JSONL and WAV paths in that order. For the historical Fat experiment,
use --negative and replace the type key with fat. Paths are relative to cwd.
"""
import argparse
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name("check-alchemy-factory-pair.py")))
require = pair["require"]
PREFIX = "effects.1.2.type_5."
TYPE = {"base": (4, False), "type": (21, False), "reset": (4, False)}
FAT = {"base": (4, False), "fat": (4, True), "reset": (4, False)}


def check_pcm(reports, negative):
    original = reports["base"][0]["pcm"]
    for name, renders in reports.items():
        require(renders[0]["pcm"] == renders[1]["pcm"], "Different PCM on reopen")
        require((renders[0]["pcm"] == original) == (negative or name != "type"),
                "Unexpected change or ineffective filter type")


def check_slot(lines, number, fat):
    racks = [i for i, row in enumerate(lines) if row.startswith("EffectRack = ")]
    slots = [lines[i:j] for i, j in zip(racks, racks[1:] + [len(lines)])]
    blocks = [s for s in slots if s[:2] == ["EffectRack = 0", "EffectSlot = 1"]]
    require(len(blocks) == 1 and blocks[0][2:6] == [
        "EffectType = 5", "ExtraData = n/a", "AutomatableParams = 4", "NonAutomatableParams = 3"
    ], "Wrong rack or slot")
    keys = ("FilType =", "FilVer =", "FilFat =")
    fields = [s for s in blocks[0] if s.startswith(keys)]
    require(fields == [s for s in lines if s.startswith(keys)], "Expected one rack filter")
    require(fields == [f"FilType = {number}", "FilVer = 0.000", f"FilFat = {int(fat)}.000"],
            "Native filter setup differs")


def check(manifest, negative=False):
    plan = FAT if negative else TYPE
    require(set(manifest) == set(plan), "Incomplete comparison")
    identities = set()
    runs = set()
    reports = {}
    baseline = None
    for name, (number, fat) in plan.items():
        require(len(manifest[name]) == 2, "Expected before and after reopening")
        audio = []
        for reopened, paths in enumerate(manifest[name]):
            result, native, log, wav = map(Path, paths)
            for path in (result, native, log, wav):
                stat = path.stat()
                identity = (stat.st_dev, stat.st_ino)
                require(identity not in identities, "Reused artifact")
                identities.add(identity)
            state = json.loads(result.read_text())
            write = not reopened and (negative or name != "base")
            operation = "edit_alchemy_patch" if write else "get_alchemy_state"
            require(state["operation"] == "plugin." + operation and state["state"] == "A"
                    and state["success"] is True and state["verified"] is True
                    and state["write_attempted"] is write, "Unexpected readback")
            fingerprint = pair["native_copy"](native)[2]
            require(fingerprint == state["sound_fingerprint"], "Wrong native copy")
            lines = native.read_text().splitlines()
            check_slot(lines, number, fat)
            stable = [s for s in lines if s.strip() and not s.startswith(
                ("Name = ", "Attribs = ", "FilType = ", "FilFat = "))]
            if baseline is None:
                reference = stable
            require(stable == reference, "Unrelated native rows changed")
            params = state["parameters"]
            if baseline is None:
                baseline = state
                require(params["effects.1.2.enabled"] is True and params[PREFIX + "FilMix"] == 1,
                        "Filter bypassed")
                require([params[PREFIX + key] for key in ("FilCut", "FilRes", "FilDrive")]
                        == [.45, .95, .4], "Unexpected filter configuration")
                expected = {f"source.{s}.enabled": s == "c" for s in "abcd"}
                expected.update({f"effects.1.{i}.enabled": False for i in (1, 3, 5)})
                expected.update({"source.c.oscillator.enabled": True, "source.c.additive.enabled": False})
                require(all(params[k] is v for k, v in expected.items())
                        and params["source.c.oscillator.phase"] == 0, "Expected fixed-phase C only")
                require((PREFIX + "FilFat" in params) == negative, "Unexpected Fat availability")
            expected = {**baseline["parameters"], PREFIX + "FilType": number}
            if negative:
                expected[PREFIX + "FilFat"] = fat
            require(pair["same_json"](params, expected), "Unexpected parameter change")
            for key in ("routes", "sample_digest", "source_digests", "read_only_saved_settings"):
                require(pair["same_json"](baseline[key], state[key]), "Changed " + key)
            if reopened:
                require(before["sound_fingerprint"] == fingerprint, "Changed sound on reopen")
                for key in ("project_ref", "instrument_ref", "target_ref"):
                    require(before[key] != state[key], "Stale " + key)
            else:
                before = state
            if name == "reset":
                require(fingerprint == baseline["sound_fingerprint"], "Reset did not restore the sound")
            rows = [json.loads(line) for line in log.read_text().splitlines()]
            _, run, _ = pair["check_render"](state, rows, wav)
            require(run not in runs, "Repeated bounce")
            runs.add(run)
            audio.append(pair["audio"](wav))
        require(not pair["differences"](*audio), "Bounce changed on reopen for " + name)
        reports[name] = audio
    check_pcm(reports, negative)
    return reports


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--negative", action="store_true")
    args = parser.parse_args()
    print(json.dumps(check(json.loads(args.manifest.read_text()), args.negative), indent=2))
