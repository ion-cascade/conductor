# Alchemy coverage in the 1.18 development build

**Release pending.** Use the [1.17.0 guide](https://github.com/ion-cascade/conductor/blob/v1.17.0/docs/conductor/alchemy.md) for the published build. The [1.18 milestone](https://github.com/ion-cascade/conductor/milestone/23) tracks the remaining work.

## What has been checked

All native checks use a disposable project in English Logic Pro 13.0.1, build 7801.111.1, on macOS 27.2.1. The project contains two independently named Alchemy tracks. The test client reconnects to a separate Conductor process after the project reopens.

**[Factory library](https://github.com/ion-cascade/conductor/issues/73)** — Preflight found 456 installed files across 13 categories plus two bundled entries. All 458 had distinct control signatures. Only the presets listed below have individual reopen checks in this run.

**[Sound design](https://github.com/ion-cascade/conductor/issues/74)** — Reopened native exports retained edits to morph modes, sources, filters, envelopes, effects, performance and pattern data. Check the remaining automation controls and verify instance isolation.

**[Audio sources](https://github.com/ion-cascade/conductor/issues/75)** — Sampler playback, a two-zone map, granular controls and additive import produced stereo audio after reopening. Spectral analysis changed on disk. Combined analysis and independent custom recall remain under test.

**[Editor targeting](https://github.com/ion-cascade/conductor/issues/76)** — Measured 50%, 75%, 100% and 125% layouts. Verified an additive drop at 75%. Alternate views, multiple windows and constrained displays require separate checks.

**[MIDI placement](https://github.com/ion-cascade/conductor/issues/77)** — Pitches 60 and 67 survived reopening at ticks 0 and 480, both 432 ticks long, with velocities 72 and 76. The neighbouring track retained its notes. The source lane is intentionally retained after a copy. Check the destination before cleaning up that lane.

**[Delivery](https://github.com/ion-cascade/conductor/issues/78)** — The candidate passed the focused Swift checks and GitHub bridge checks. Installation, final artifact checks and release approval are pending.

## Factory readback

The table separates native reopen checks from the library preflight. A preset must match its revision, controls, routing and source media. Logic can add browser tags during indexing. Conductor checks sound identity separately and keeps the complete snapshot for write authorization.

<!-- results -->
| Preset | Reopen check |
| --- | --- |
| **Another Time-Lapse** · Arpeggiated, v166 | 785 parameters matched. Mix passed. |
| **Arp Voyage** · Arpeggiated, v166 | 687 parameters matched. Mix flagged at 260 → 390 Hz. |
| **Coal Scuttler** · Arpeggiated, v166 | 651 parameters matched. Mix passed. |
| **Light Glider** · Arpeggiated, v162 | 705 parameters matched. Mix flagged at 260 → 390 Hz. |
| **Percussion Hit Loops** · Arpeggiated, v163 | 709 parameters matched. Mix passed. |
| **Analog Glide Lead** · Bass, v166 | 718 parameters matched. Mix flagged at 260 → 390 Hz. |
| **Brass Section** · Brass, v162 | 729 parameters matched. Mix passed. |
| **Gesture Drums** · Drums, v166 | 699 parameters matched. Mix passed. |
| **80s Dream Guitar** · Guitars, v166 | 2262 parameters matched. Mix flagged at 260 → 390 Hz. |
| **Aquatic Mallets** · Keyboard, v166 | 773 parameters matched. Mix passed. |
| **Balinese Dawn** · Mallets, v166 | 934 parameters matched. Mix passed. |
| **90s Luscious Pad** · Pad, v166 | 727 parameters matched. Solo passed. |
| **Andromeda Probe** · Rhythmic, v166 | 783 parameters matched. Solo passed. |
| **Air and Water** · Soundscapes, v166 | 1230 parameters matched. Solo passed. |
| **Amphibian** · Synth, v166 | 793 parameters matched. Solo passed. |
| **Ah Breezes** · Vocals, v162 | 1071 parameters matched. Solo passed. |
| **Calliope Echoes** · Woodwinds, v166 | 763 parameters matched. Solo passed. |

## What the audio checks measure

Each pair contains two eight-second stereo WAV exports at 48 kHz and 24 bits. Both channels must contain audio and remain below clipping. The 1.17 comparison also checks a level difference under 1 dB, a dominant frequency difference of at most 10 Hz and a spectral centroid ratio within 15% of unity over the first four seconds.

A mixed bounce includes another instrument in the opening bar. The separate control bounce was silent from two seconds onwards. A lead-only interval helps diagnose a mixed comparison but does not override a failed check. Changes in generated audio require investigation even when every exported control matches.

## Native controls and analysis

Logic listed 564 automation entries. A patch contains only the modules it uses. For instance, [Apple documents 16 envelope followers](https://support.apple.com/en-euro/guide/logicpro/lgsid3b6fd41/mac), each with attack, release and scale. The inventory contains 48 corresponding entries. None of the 456 installed files exposed a separate follower section. Treat those controls as unverified.

[Apple’s import guide](https://support.apple.com/en-am/guide/logicpro/lgsi440c233a/mac) describes the import browser. A drop onto an individual synthesis engine cannot establish support for combined analysis. If Logic rewrites a spectral asset, keep the original. Read the new identity separately and compare audio before relying on the result.

[Return to the development guide](alchemy.md)
