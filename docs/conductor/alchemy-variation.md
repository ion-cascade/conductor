# Alchemy factory qualification for 1.20

This protocol supersedes the requirement that every individual pair pass the
same dominant-bin, level and centroid comparisons for the 61 restricted
revisions in #73 and #84–92. Preserve the original verdicts and all 397
qualified revisions. No other revision can use this protocol.

## Mac mini results

**458 of 458 passed on Logic Pro 13.0.1.** The [index](alchemy-factory.md)
includes 437 Editor passes and 21 Controls passes. We carried 397 passes
forward from 1.19. Of 61 new cases, 57 passed the twelve-render protocol.
The remaining four passed the [four-load test](alchemy-distributions.md).
The failed twelve-render series remain available below.

| Original reason for restriction | Tested | Passed | Still restricted |
| --- | ---: | ---: | --- |
| Level (#86) | 21 | 21 | None |
| Dominant frequency (#87) | 23 | 23 | None |
| Spectral centroid (#88) | 6 | 6 | None |
| Multiple differences (#89) | 7 | 7 | None |
| Near silence (#90) | 4 | 4 | None |

The five [Controls cases](alchemy-controls-recall.md) overlap these groups.
All five preserved their source A loop crossfade in Controls. Nitrogen Port
failed the earlier independent level check. The [original restrictions](alchemy-restrictions.md)
still apply to the published 1.19.0 build.

With the seven-second note, Drifting Choir peaked at −26.824 dBFS on
both independent renders, compared with −67.865 dBFS on the original
phrase. Emerging From Ice peaked at −37.528 and −37.854 dBFS.
Siren’s Call peaked at −23.883 and −22.710 dBFS. No gain change was made.

## Fixed inputs

Use the original MIDI except for the four revisions whose sole recorded
failure was near silence. Drifting Choir, Emerging From Ice, Nitrogen Port
and Siren's Call use one seven-second MIDI 48 at velocity 80 and 120 BPM
within the same eight-second range. Check the notes in Logic before each
export. Keep native preset parameters, modulation, media, tempo, routing
and gain unchanged. No normalization, freezing or sample replacement.

Verify native copies and session logs before and after saving, reopening
and reconnecting. Require fresh references. For the five Controls cases
also require continuous observed Controls view and the exact source A
crossfade in both independent copies. No Editor fallback. Audio cannot
override a native mismatch.

## Measuring natural variation

Take the first five consecutive exports on each side, including the
opening export. Keep all 45 original comparisons. Use two more exports
from an independent load and reopen as a held-out check. Reject missing
exports, reused runs, clipping, silent channels or any render failing the
existing silence rule. Never discard an outlier or select the best pair.

Compare RMS in dB, log spectral centroid and the distribution of power
across octave bands. Pool both stereo channels over the eight seconds
using non-overlapping 100 ms Hann windows. Band boundaries in Hz are
50, 100, 200, 400, 800, 1600, 3200, 6400 and 12800. Use total variation
distance for the normalized band powers. A change of dominant 10 Hz bin
alone is diagnostic because competing peaks can exchange rank.

For each measure, take the mean of the 20 within-session pair distances.
The allowed mean distance across all 25 cross-session pairs is twice that
baseline, with floors of 1 dB, log(1.15) and 0.15, and hard ceilings of
3 dB, log(1.5) and 0.40 respectively. Compare each held-out export to
all ten calibration renders using the same mean-distance limits. Also
reject any calibration or held-out render whose mean distance from the
other calibration renders exceeds 6 dB, log(2) or 0.65. These are
engineering limits for gross changes, not perceptual equivalence or a
statistical claim about future performances.

Keep failed runs and their inputs. A failed series needs a documented
cause and a changed condition before another attempt. Time-box each
investigation to 30 minutes. Publish only after installed verification
and the complete coverage gate pass.

## Failed series

[Nitrogen Port](alchemy-variation-failures.jsonl) passed the signal, spectral
and native checks with the seven-second note. Its independent reopened
render averaged 1.671 dB from the calibration set, above its 1.400 dB limit.
The ten calibration renders averaged 0.700 dB within sessions and 0.657 dB
across the reopen. The checker rejects reuse
of these four native exports and twelve render identifiers in later passes.

Disjointed also failed the independent reopened level check. Its mean
distance was 1.854 dB against a 1.497 dB limit. The calibration sessions
averaged 0.748 dB within sessions and 0.741 dB across the reopen.
The dominant frequency was 520 Hz in all twelve renders. Its native
exports and render identifiers are excluded from later passes.

Raufarholshellir Crystals failed on the first independent render.
Its mean level distance was 1.384 dB against a 1.280 dB limit.
Calibration distances averaged 0.640 dB within sessions and 0.626 dB
across the reopen. The reopened independent render passed at 0.422 dB.
Both results remain in the failed series.

Kaleidoscope Skies failed even with the original three notes and matching
native state. The mean octave-band distance was 0.568 within sessions and
0.536 across reopening, above the 0.400 ceiling in both comparisons.
Mean log-centroid distances were 0.434 within sessions and 0.453 across
reopening, against a 0.405 ceiling. Both independent renders exceeded the
spectral limits. Renders 3 and 11 also exceeded the outlier limits.
The variation already present within sessions prevents attributing these
differences to reopening alone.

## Save after a disconnect

Mountain Reeds completed the ten calibration renders and all required
state reads. Logic verified the transition out of solo before the connection
reset during cleanup. A separate connection inspected the same project
and selected track, obtained fresh references and verified the save.
The checker accepts this extra log with `--cleanup-save` only for a
variation series. Missing reads, missing solo transitions and unverified
saves still fail. No render was repeated.

## Interrupted Editor calibration

For Servo-Assisted the client stopped after the seventh calibration export.
For Analog Glide Lead it stopped after the tenth. Each recorded a final
inspection before disconnecting. Preserve both original logs and pass the
second connection separately with `--repeat-after-resume`. Verify the
chronological inspections, host build, project path, epoch, topology,
selected track, native state, fresh instrument read and final verified save.
A replacement bridge must issue fresh project and track references before
any further export. A final read on the original bridge must retain the
project and track references. Reject intervening commands, missing reads,
extra exports and duplicate runs. Keep all ten original calibration slots
in order and require the separate two-render check. A reconnect never
replaces a measurement.

Song of the Sea retained both closing reads after the tenth export but
lost the save receipt. Verify those reads as well as both reads and the
save on the replacement bridge. No further calibration export is allowed.

## Earlier 454-pass candidate on the Mac mini

The 61 series used an isolated qualification build to exercise restricted
revisions. Each of the 732 WAVs had a distinct run identifier. We verified
their hashes and those of the 244 native copies used for comparison.
An additional interrupted setup copy was retained separately.

The unmodified [candidate source](https://github.com/ion-cascade/conductor/commit/663ead543acab050c2f1ef444b1dbcd18292d81c)
was built separately and staged outside the production installation.
All 17 focused Swift library tests passed, including installed revision
checks and restrictions. The MCP listed 456 factory entries, with two
additional bundled revisions in the index. The four restricted requests
returned without attempting a write. Native readback after each refusal
matched the prior instrument. Drifting Choir in Editor and Arp Psychedelic
Chord in Controls both matched after saving, reopening and reconnecting.

The installed index matched all 458 revisions. Adding `--require-complete`
correctly returned failure for three Editor audio restrictions and one
unqualified Controls recall. Production was still on 1.19.0 at that point.
