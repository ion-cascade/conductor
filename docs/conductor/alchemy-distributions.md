# Four variable Alchemy presets

## Protocol fixed before collection

Only Disjointed, Raufarholshellir Crystals, Kaleidoscope Skies and
Nitrogen Port are eligible. Keep the other 454 passes and all four failed
series. The earlier independent single renders sometimes fell outside
the short calibration envelope, and Kaleidoscope Skies varied substantially
even before reopening. The endpoint here is stability of the **distribution**
of repeated performances. It cannot promise deterministic playback.

Collect the first four fresh loads in order, each with five consecutive
eight-second stereo bounces before saving and reopening and five after.
Use the existing eight-note, three-note or sustained seven-second MIDI
fixture assigned to the revision. This gives 320 seconds per preset across
separate triggers, not one continuous take. Time-box each preset to 30
minutes. No selected runs, seed searches, discarded outliers or gain changes.

Keep native verification for every load and reopen with fresh bindings,
two independent patch copies per cycle, matching source and sample
identity, modulation and routing. For Nitrogen Port require uninterrupted
Controls view and source A zone 17 crossfade. Preserve all 45 pair
comparisons per cycle. Reject clipping, silence, missing or repeated
exports, stale references and mismatched media as before.

## Decision rule

The first two cycles form the calibration set. Keep cycles three and
four independent of limit setting. Form four groups of ten by crossing
calibration or independent with before or after reopen. Compare all six
group pairs. For each comparison require the absolute mean RMS difference
in dB, absolute mean log-centroid difference and total variation of mean
octave powers to stay within the following limits. Use the existing PCM
measurements and octave boundaries.

Estimate three standard errors for a difference of two ten-render means
from the first 20 observations using the sample standard deviation times
3 × sqrt(2/10). For octave powers use half the sum of these per-band
estimates. Clamp to the original floors (1 dB, log 1.15, 0.15) and
ceilings (3 dB, log 1.5, 0.40). These are engineering limits.

Also compare the full empirical distributions using the energy statistic
(twice the average cross-group distance minus both average within-group
distances, including diagonal zeros). Use Euclidean distance on RMS,
log centroid and ten octave powers scaled by the respective hard ceilings.
Reject if the observed statistic exceeds all 999 balanced random
permutations for any comparison. Use Python Random(120) with a fresh
generator per comparison. This screen assumes exchangeable observations
and does not establish equivalence by itself.

For each preset require rejection of every substitution of the final
group by the first ten archived renders of each of the other three
presets, plus a 6 dB attenuation and silence. These diagnostic inputs
cannot earn credit. Separately challenge the native checker with an
incorrect sound, changed modulation, missing media and changed routing.
All positive and negative checks must pass. Retain failed measurements
and require installed checks before publication.

## Mac mini results

All four passed on Logic Pro 13.0.1, build 7801.111.1, on 27 December
2026. We fixed the [protocol](https://github.com/ion-cascade/conductor/commit/734f3d0e)
and [checker](https://github.com/ion-cascade/conductor/commit/da057bb2) before
collection. Each row covers four loads, 40 renders, eight native copies
and 48 media checks. Elapsed time includes staging and cleanup.

| Preset | View | Time | RMS limit (dB) | Log-centroid limit | Octave limit | Wrong groups rejected |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Disjointed | Editor | 21m 17s | 1.3942 | 0.3016 | 0.15 | 3/3 |
| Raufarholshellir Crystals | Editor | 22m 12s | 1.0000 | 0.1398 | 0.15 | 3/3 |
| Kaleidoscope Skies | Editor | 20m 55s | 3.0000 | 0.4055 | 0.40 | 3/3 |
| Nitrogen Port | Controls | 24m 18s | 1.0000 | 0.1398 | 0.15 | 3/3 |

All six comparisons per preset passed. Each incorrect group failed the
level check in at least one comparison. The Crystals substitution for
Kaleidoscope Skies also failed the centroid check. Every 6 dB reduction
failed. For each of the 16 reopenings, the checker refused separately
altered copies of the sound fingerprint, modulation depth, sample list,
route destination, project reference and silence measurement. These are
tests of the verifier using copies of the receipts. The wrong-preset
tests use measured audio features. They do not establish recognition of
arbitrary sounds at matched loudness.

Replay with `python3 Scripts/check-alchemy-coverage.py --require-complete`.
The [repeat records](alchemy-factory-repeats.jsonl) store the first cycle
and the next three in order under `distribution`. The
[final cycle](alchemy-factory-rechecks.jsonl) must match the fourth load.
The checker recomputes the limits at full precision, verifies every group
and challenges each result with the [archived failures](alchemy-variation-failures.jsonl).
On the Mac mini add `--installed` to check the files as well.
