# Alchemy legacy preset checks

[Factory index](alchemy-factory.md) · [Native recall and audio results](alchemy-reopened.md) · [Qualification guide](alchemy-qualification.md#reopened-presets)

Logic can change settings when it loads an older sound. Conductor checks those changes against the exact installed revision and the full sound fingerprint from Logic. A diagnostic read after a refused load does not count as a pass. We initialize the instrument again and repeat the workflow on the corrected build.

The tables list independent **Save A Copy As** exports used by the Swift tests on the Mac mini. Their filenames identify the test fixtures. The sound files are excluded from the repository. For audio results, see the [bounce criteria](alchemy-qualification.md#what-the-audio-checks-measure).

## Version 162

**Version 162 results.** All 17 presets retained their native state on reopening. Fourteen passed the audio comparison. Metallic Percussion, Liquid Chaos and Drifting Choir failed. See the [individual results](alchemy-reopened.md) for the solo, mixed and retested recordings.

**Metallic Percussion failed the level check.** Source A used granular playback. The two independent patch exports differed only in the copy name, a browser indexing flag and trailing whitespace. The same eight pitch-48 notes peaked at 680 Hz in both bounces. Overall RMS rose by 1.401 dB. Comparing corresponding one-second windows, the changes ranged from −1.36 to +3.90 dB. This rules out a uniform gain change. The cause is unresolved.

**Carrier Wave Goodbye.** The original load returned `factory_readback_mismatch`. A fresh read and a separate copy after reopening showed that Logic converted the legacy loop-crossfade values 66 and 213 in source A zones 5 and 6 to 1. All other flags retained their values. Conductor requires this exact installed revision, all nine expected flags and the complete migrated sound fingerprint. It never treats arbitrary nonzero flags as enabled. A fresh load on the corrected build passed native verification. The sound retained all 1,189 parameters and 38 routes after reopening. Both solo bounces matched the diagnostic PCM exactly.

**Arcadia.** The first load returned `factory_readback_mismatch`. Independent exports before and after reopening showed that Logic converted 13 legacy crossfade flags to 1 across sources B and D. Conductor checks all 26 installed flags in order, the exact revision and the complete sound fingerprint. A fresh load passed after the fix. Both bounces peaked at 520 Hz and differed by 0.101 dB RMS.

**Check the version 162 copies.** Set `CONDUCTOR_ALCHEMY_162` to the directory containing the following independent exports and run `swift test --filter legacy162RecallMatchesOnlySelectedRevision`. Each copy matched only its own revision among the 17 installed version 162 sounds. The checker rejected 352 substitutions and 22 changes to the output limiter. Switching off any one of Carrier Wave Goodbye’s three enabled crossfades also failed verification. Changing any single Arcadia flag failed on both copies (52 checks).

| Preset | Initial copy | Reopened copy |
| --- | --- | --- |
| Metallic Percussion | `metal126118.acp` | `metal126back118.acp` |
| Splashy Keys | `splash126118.acp` | `splash126back118.acp` |
| Carrier Wave Goodbye | `carrier126118.acp` | `carrier126back118.acp` |
| Arcadia | `arc127118.acp` | `arc127back118.acp` |
| Endless Didgeridoo 01 | `didgeone128118.acp` | `didgeone128back118.acp` |
| Endless Didgeridoo 03 | `didgethree128118.acp` | `didgethree128back118.acp` |
| Amanda Ee-Aa Morph | `amanda128118.acp` | `amanda128back118.acp` |
| Drifting Choir | `choir128118.acp` | `choir128back118.acp` |
| Guitar Machine Chaos | `chaos127118.acp` | `chaos127back118.acp` |
| Molecular Vibration | `molecule127118.acp` | `molecule127back118.acp` |
| Endless Didgeridoo 04 | `didgefour128118.acp` | `didgefour128back118.acp` |

## Version 163

**Rain on Windscreen.** Only this factory file had a pattern position between the 16 supported steps. Logic changed the global position from 0.0450 to 0.0667 and retained all four source positions at 0. The initial load failed verification. The test process exited during the reopened read. A new connection recovered the sound before any further edit. Both independent copies matched. The verifier now requires the original five positions, the exact revision and the measured sound fingerprint. It compares native values without rounding. A separate fresh load on the corrected build retained 1,134 parameters and 35 routes across reopening and reconnecting. The eight-note solos had identical PCM at −24.939 dBFS RMS.

**Knocking Percussion and Positronic Consciousness.** Both initial loads returned `factory_readback_mismatch`. We read each patch before sending another edit and exported independent copies before and after reopening. Logic converted seven legacy crossfade flags to 1 in Knocking Percussion (source C zones 2, 4, 5, 6 and 8, plus D zones 6 and 7). In Positronic Consciousness it converted five (source C zones 2, 4, 5, 6 and 7).

Conductor checks all 17 and 10 installed values in zone order. Only the measured input values on the identified revisions are converted. Changing any one flag in either copy failed verification, for a total of 54 checks.

On a fresh run with these checks enabled, both presets loaded with verified readback. After saving, reopening and reconnecting, Knocking Percussion retained 1,346 parameters and 39 routes. Positronic Consciousness retained 1,214 parameters and 38 routes. Both passed the [isolated audio comparison](alchemy-reopened.md).

**Staccato Arps.** Logic converted 19 of 120 crossfade flags to 1. The other 101 stayed at 0. Both exports agreed, and a fresh load passed native verification before and after reopening. Changing any single flag in either export failed the playback comparison. The [audio results](alchemy-reopened.md#arpeggiated) cover the fresh load.

**Check installed flags.** Run `python3 Scripts/check-alchemy-coverage.py --installed` on the Mac mini. For each measured conversion the script checks the complete installed file and the ordered `ZnLoopXE` rows. Conductor converts values above 1 only for those exact revisions and rows. It compares the exported values as Logic wrote them.

**Additional version 163 conversions.** Each initial load returned a mismatch. We read the instrument again without repeating the write. The corrected build then passed a fresh load, save, reopen and reconnect for each preset below. Both copies agreed on the morph values and performance header. The table shows how many zones had a flag converted to 1 and the saved `PerModWl` value. These values do not establish an editing range.

| Preset | Zones changed | `PerModWl` |
| --- | ---: | ---: |
| Quicksilver Multi SFX | 31 of 89 | 2 |
| Seaweed Glitch Kit | 85 of 124 | 6 |
| Hybrid Guitar Piano | 12 of 24 | 2 |
| Mirror Guitar | 33 of 70 | 2 |
| Melodious Vowel Piano-Duo | 7 of 15 | 3 |
| Bell Vox | 21 of 36 | 17 |

**Quicksilver Multi SFX.** Logic also removed a leading space from the Ring Mod Freq caption on the second XY pad. Restoring that space in either native export failed verification. Conductor expects the change only on this installed revision.

**Bell Vox.** In the C3 and C6 mallet samples Logic extended the loop end to the final marker. The warp and slice tables agree at 4.23630381 and 4.50442171 seconds respectively. The comparison rejects the original loop ends and even the next lower representable values in either export. Other samples keep the existing frame checks.

**Melodious Vowel Piano-Duo.** The [reopened solo](alchemy-reopened.md#synth) differed by 1.130 dB, exceeding the 1 dB limit. Three consecutive renders without reopening measured −34.408, −34.714 and −33.560 dBFS RMS. All peaked at 130 Hz. Each render reacquired the same lead track and verified the eight notes. The sound fingerprint, parameters, routes and source digests matched before and after all three renders. The 1.154 dB spread shows variation within one session. Its cause remains unresolved and the reopened audio comparison still fails.

**Check version 163 copies.** Set `CONDUCTOR_ALCHEMY_163` to the directory containing these independent Logic exports and run `swift test --filter legacy163RecallMatchesOnlySelectedRevision`. Each export matched only its own preset among all 31 installed version 163 revisions. The verifier rejected 1380 substitutions, 46 altered limiter settings and both attempts to restore Cloud Chamber’s original gain flag. Changes to each of the five Rain on Windscreen pattern positions also failed on both copies.

| Preset | Initial copy | Reopened copy |
| --- | --- | --- |
| Cloud Chamber | `cloud129118.acp` | `cloud129back118.acp` |
| Knocking Percussion | `knock130118.acp` | `knock130back118.acp` |
| Positronic Consciousness | `posit130118.acp` | `posit130back118.acp` |
| Rain on Windscreen | `rain129118.acp` | `rain129back118.acp` |
| Secret Light | `uninterrupted129118.acp` | `uninterrupted129back118.acp` |
| Staccato Arps | `stacc131118.acp` | `stacc131back118.acp` |
| Quicksilver Multi SFX | `quick132118.acp` | `quick132back118.acp` |
| Seaweed Glitch Kit | `seaweed132118.acp` | `seaweed132back118.acp` |
| Hybrid Guitar Piano | `hybrid132118.acp` | `hybrid132back118.acp` |
| Mirror Guitar | `mirror132118.acp` | `mirror132back118.acp` |
| Melodious Vowel Piano-Duo | `melodious132118.acp` | `melodious132back118.acp` |
| Bell Vox | `vox132118.acp` | `vox132back118.acp` |
| Gliding Through Space | `glide133118.acp` | `glide133back118.acp` |
| Broken Pawnshop Guitar | `broken133118.acp` | `broken133back118.acp` |
| War Of The Drums | `war133118.acp` | `war133back118.acp` |
| Old Dreams | `dream133118.acp` | `dream133back118.acp` |
| River Spray | `river133118.acp` | `river133back118.acp` |
| Oceanic Gliss Pad | `gliss133118.acp` | `gliss133back118.acp` |
| Orbital Engines | `orbit133118.acp` | `orbit133back118.acp` |
| Piranha Echo Lead | `piranha133118.acp` | `piranha133back118.acp` |
| Rainy Day Requiem | `rainy133118.acp` | `rainy133back118.acp` |
| Water Helicopter | `heli133118.acp` | `heli133back118.acp` |
| Thunder Line | `thunderraw118.acp` | `thunderrawback118.acp` |
