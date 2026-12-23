"""Compare independent Swampy Lead exports and bounces for each rack filter edit.

Supply a JSON object keyed by base, type and reset. Each value contains two
arrays (before and after reopening), each listing state JSON, ACP copy,
render JSONL and WAV paths in that order. For the historical Fat experiment,
use --negative and replace the type key with fat. For --extended, replace type
with type36, type29, type28 and type34. To check all six types together,
add --reference with the original type 21 manifest. To include the eight
remaining version 0 types, also supply --remaining with a third manifest.
Paths are relative to cwd.
"""
import argparse
import json
from pathlib import Path
import runpy

pair = runpy.run_path(str(Path(__file__).with_name("check-alchemy-factory-pair.py")))
review = runpy.run_path(str(Path(__file__).with_name("check-alchemy-review.py")))
require = pair["require"]
PREFIX = "effects.1.2.type_5."
TYPE = {"base": (4, False), "type": (21, False), "reset": (4, False)}
EXTENDED = {"base": (4, False), **{f"type{n}": (n, False) for n in (36, 29, 28, 34)},
            "reset": (4, False)}
REMAINING = {"base": (4, False), **{f"type{n}": (n, False) for n in (0, 1, 10, 12, 13, 15, 17, 33)},
             "reset": (4, False)}
FAT = {"base": (4, False), "fat": (4, True), "reset": (4, False)}


def check_pcm(reports, negative):
    original = reports["base"][0]["pcm"]
    used = {original}
    for name, renders in reports.items():
        require(renders[0]["pcm"] == renders[1]["pcm"], "Different PCM on reopen")
        value = renders[0]["pcm"]
        if negative or name in ("base", "reset"):
            require(value == original, "Baseline not restored or unexpected Fat effect")
        else:
            require(value not in used, "Indistinguishable rack filter types")
            used.add(value)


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


def check_receipt(project, expected, peak, metrics):
    require(project == expected, "Different project path")
    require(abs(metrics["peak_dbfs"] - peak) <= .001, "Bounce peak differs from receipt")


def compare_types(reference, current, reference_sound, current_sound):
    require(reference_sound == current_sound, "Different baseline sound")
    require(reference["base"][0]["pcm"] == current["base"][0]["pcm"], "Different baseline PCM")
    require(set(reference) & set(current) == {"base", "reset"}, "Overlapping type comparisons")
    combined = {**reference, **current}
    check_pcm(combined, False)
    return combined


def check(manifest, negative=False, *, extended=False, reference_manifest=None, remaining_manifest=None):
    require(remaining_manifest is None or (extended and reference_manifest is not None),
            "Remaining types require both earlier comparisons")
    require(reference_manifest is None or extended, "Reference requires the extended comparison")
    require(not (extended and negative), "Conflicting comparisons")
    plan = EXTENDED if extended else FAT if negative else TYPE
    require(set(manifest) == set(plan), "Incomplete comparison")
    reports, baseline = check_plan(manifest, plan, negative)
    if reference_manifest is not None:
        require(isinstance(reference_manifest, dict) and set(reference_manifest) == set(TYPE),
                "Incomplete type 21 reference")
        reference, original = check_plan(reference_manifest, TYPE, False)
        combined = compare_types(reference, reports, original, baseline)
        if remaining_manifest is not None:
            require(isinstance(remaining_manifest, dict) and set(remaining_manifest) == set(REMAINING),
                    "Incomplete remaining type comparison")
            other, sound = check_plan(remaining_manifest, REMAINING, False)
            return compare_types(combined, other, baseline, sound)
    return reports


def check_plan(manifest, plan, negative):
    identities = set()
    runs = set()
    reports = {}
    baseline = None
    for name, (number, fat) in plan.items():
        require(len(manifest[name]) == 2, "Expected before and after reopening")
        audio = []
        states, copies = [], []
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
            states.append(state)
            copies.append(native)
            fingerprint = pair["native_copy"](native)[2]
            require(fingerprint == state["sound_fingerprint"], "Wrong native copy")
            review["compare_readback"](native.read_bytes(), state)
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
            for key in ("routes", "sample_digest", "source_digests", "read_only_saved_settings",
                        "read_only_midi_extensions"):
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
            project, run, peak = pair["check_render"](state, rows, wav)
            if not runs:
                original_project = project
            require(run not in runs, "Repeated bounce")
            runs.add(run)
            metrics = pair["audio"](wav)
            check_receipt(project, original_project, peak, metrics)
            audio.append(metrics)
        pair["check_midi_copies"](states, copies)
        require(not pair["differences"](*audio), "Bounce changed on reopen for " + name)
        reports[name] = audio
    check_pcm(reports, negative)
    return reports, baseline["sound_fingerprint"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--negative", action="store_true")
    mode.add_argument("--extended", action="store_true")
    parser.add_argument("--reference", type=Path, help="Original type 21 manifest for --extended")
    parser.add_argument("--remaining", type=Path, help="Eight additional types for --extended with --reference")
    args = parser.parse_args()
    remaining = None
    if args.remaining:
        if not args.reference:
            parser.error("--remaining requires --reference and --extended")
        remaining = json.loads(args.remaining.read_text())
        require(isinstance(remaining, dict), "Invalid remaining type comparison")
    reference = None
    if args.reference:
        if not args.extended:
            parser.error("--reference requires --extended")
        reference = json.loads(args.reference.read_text())
        require(isinstance(reference, dict), "Invalid type 21 reference")
    print(json.dumps(check(json.loads(args.manifest.read_text()), args.negative, extended=args.extended,
                           reference_manifest=reference, remaining_manifest=remaining), indent=2))
