# Alchemy effects and filter checks

These [1.18 development checks](alchemy-qualification.md#what-has-been-checked) used Logic Pro 13.0.1 on the Mac mini. The tables distinguish settings that survived reopening from edits that changed the audio. [Issue #74](https://github.com/ion-cascade/conductor/issues/74) tracks the remaining controls.

For editing instructions, see [Change a rack filter](alchemy.md#change-a-rack-filter).

## Filter routing and rack mix

Use [filter routing](alchemy.md#route-a-filter-to-an-effects-rack) to feed the Main effects rack directly or through A, B, C or D. All 458 installed revisions used the same defaults. Both filters selected Main and the four rack mixes were 1. We used a disposable oscillator patch to test other values on Logic 13.0.1.

**Native readback.** A user patch retained destinations 1 and 4 and four different rack mix values after reopening. The bridge refused destination 5, an edit to a disabled filter and a rack mix of 1.5 before writing. Fresh native reads confirmed unchanged sound. We then inserted Extreme compression on Main, set filter 1 to Main and compared the output with rack A. Each solo used the same eight MIDI notes and an eight-second stereo bounce. Levels are in dBFS RMS.

| Path | First | After reopen |
| --- | --- | --- |
| A without compressor | −26.739 | −26.732 |
| Main with compressor | −18.176 | |
| A with mix 0 | −26.731 | |
| A with mix 1 | −18.184 | −18.185 |
| B with mix 0, reduced master volume | −32.756 | |
| C with mix 1, reduced master volume | −23.741 | |
| D with mix 0, reduced master volume | −32.751 | −32.756 |
| Main restored, reduced master volume | −23.621 | −23.655 |

The first group used master volume 0.63. For the second group we used 0.5, enabled filter 2 and moved source A from filter 1 to filter 2 for C and D. Both filter destinations and the rack mixes 0.125, 0.375, 0.625 and 0 survived reopening on D. Empty cells indicate an immediate comparison only. The A pair isolates the rack mix. The other paths check routing in combination.

**Recall.** The A, D and restored Main patches each retained all 940 parameters, four routes and their sound fingerprint after saving, reopening and reconnecting. All four paired renders passed the level, peak frequency and spectral centroid checks. None was sample-identical. The largest paired level change was 0.034 dB.

**Repeat the comparison.** Set `CONDUCTOR_ALCHEMY_RACK_COPIES` to the directory of the twelve independent Logic exports named in `rackRoutingMatchesIndependentExports`. Run `swift test --filter rackRoutingMatchesIndependentExports` with the installed Extreme compressor preset. This compares the complete expected sound at each step. The [factory check](alchemy-qualification.md#factory-readback) also rejects substitutions of any of the six routing values.

## Rack filter types

**Test sound.** We isolated source C’s fixed-phase oscillator in Swampy Lead and bypassed the other rack effects. Rack 1, slot 2 had cutoff 0.45, resonance 0.95, drive 0.4 and mix 1. We changed only the version 0 filter type. For each setting, we played eight notes on key 48 at velocity 80, reopened the project and reconnected before repeating the bounce.

**Results.** All 1,092 parameters and 49 routes matched on reopening. Each pair contained identical stereo PCM at 48 kHz and 24 bits over four bars. The eight new types and six earlier results shared the same starting fingerprint and PCM. Each reset restored both. All 14 types produced distinct audio. The table gives the RMS level in dBFS and the strongest frequency band in Hz. The last column shows the first eight characters of the PCM SHA-256.

| Type | dBFS | Hz | PCM |
| --- | ---: | ---: | --- |
| 0 | -25.084 | 70 | `1056b0f9` |
| 1 | -18.299 | 330 | `0c6bfa06` |
| 4 | -27.661 | 70 | `1009bb50` |
| 10 | -16.451 | 330 | `c36619b4` |
| 12 | -21.262 | 370 | `88adcd97` |
| 13 | -25.278 | 390 | `964fb2ba` |
| 15 | -16.778 | 330 | `a13e5ccc` |
| 17 | -27.879 | 390 | `1e297688` |
| 21 | -30.429 | 390 | `f761178b` |
| 28 | -26.128 | 200 | `858104ae` |
| 29 | -28.007 | 1110 | `f3f9dc05` |
| 33 | -8.636 | 70 | `bca42c5b` |
| 34 | -36.442 | 70 | `fcb3575c` |
| 36 | -37.896 | 70 | `c75388e8` |
| Reset | -27.661 | 70 | `1009bb50` |

**Coverage.** These 14 types cover all 91 version 0 rack filter instances in 456 installed factory files. The five version 1 instances retain their original type. A separate Swift test edited and reversed 60 saved copies from 30 presets byte for byte. Six version 1 copies refused the edit without changing the file. These file tests do not establish playback for each preset.

**Fat switch.** In a separate six-render test, switching Fat on and back off changed native state but left every sample unchanged. Conductor preserves that field.

**Check all 14 types together.** From the repository root, supply the four earlier additions, the original type 21 reference and the eight remaining types in that order.

```sh
python3 Scripts/check-alchemy-rack-filter.py \
  extra.json --extended \
  --reference original.json \
  --remaining remaining.json
```

The [checker](../../Scripts/check-alchemy-rack-filter.py) requires matching baseline fingerprints and PCM across all three comparisons. Each manifest pairs the MCP state, independent Logic export, render log and WAV before and after reopening. The saved MIDI settings must match the native copies. To check one manifest, use `original.json` alone, `extra.json --extended` or `fat.json --negative` for Fat.

## Waveshaper

We tested [three-point edits](alchemy.md#edit-a-three-point-waveshaper) on a fixed-phase oscillator with the type 22 compressor in Main slot 1 and the type 23 Waveshaper in Main slot 2. The Waveshaper mix was fully wet. Each comparison used the same eight notes and changed only the listed setting from the reference sound. The table shows RMS level in dBFS and the dominant frequency band.

| Change | RMS level and frequency |
| --- | --- |
| Reference | −46.366 dBFS · 1,050 Hz |
| Middle level to 0.75 | −44.607 dBFS · 130 Hz |
| Middle position to 0.25 | −52.271 dBFS · 1,050 Hz |
| First curve value to 0.875 | −52.884 dBFS · 130 Hz |
| Pre-filter shape to 0.75 | −49.820 dBFS · 1,050 Hz |
| Post-filter shape to 0.25 | −52.458 dBFS · 130 Hz |
| Bipolar off | −54.150 dBFS · 1,050 Hz |
| Experimental `CoPBasMd` on | −46.366 dBFS · 1,050 Hz |
| Reset | −46.366 dBFS · 1,050 Hz |

All nine pairs had identical samples before and after reopening and reconnecting. The six Waveshaper changes produced distinct audio. Reset restored the original sound fingerprint and samples. For the middle-level edit, the test client expected a sample digest on a patch with no sample media. We kept the verified write and read the patch through a fresh connection before the first bounce.

**Combined edit.** The final candidate applied all six Waveshaper changes in one request. All 957 parameters and four routes matched after reopening and reconnecting. Both bounces measured −54.311 dBFS RMS and had identical samples. Reset recovered the original fingerprint and audio. A request with a duplicate endpoint and a request mixing a valid edit with the read-only compressor setting both failed before writing. Fresh native reads confirmed the original sound after each refusal.

**Compressor limitation.** Logic saved `CoPBasMd` as `1.000` in both independent exports, but its audio matched the reference exactly. Conductor reports the saved value in `read_only_effect_settings`. The [comparison script](../../Scripts/check-alchemy-waveshaper.py) reports unchanged controls separately and exits with a failure for the experimental compressor comparison. The test does not establish a purpose for this setting.

## Phat switches

Across 458 installed presets, Conductor found 98 legacy compressors (type 7) and 23 Bass Enhancers (type 8). Seven instances of each had Phat enabled. Both layouts have two automatable parameters and a separate Boolean switch. They differ from the type 22 compressor.

Thunder Line loaded directly on the Mac mini with both switches off. The two independent Logic exports retained all 1,048 parameters, 49 modulation routes and the full sound fingerprint across reopening and reconnecting. The baseline solo bounces passed at 130 Hz.

Enabling Bass Enhancer Phat in slot 1 changed only that switch. The solo levels before and after reopening were −30.117 and −30.239 dBFS RMS. With that switch still on, enabling compressor Phat in slot 3 changed only the compressor switch. The solos measured −30.719 and −30.912 dBFS RMS. All four peaked at 130 Hz. Each pair passed. The samples varied between plays.

Turning both switches off recovered the original fingerprint. The reset solos passed at −30.164 and −30.334 dBFS RMS, both at 130 Hz. The independent native copies matched the predicted edits and reset. To repeat the check, set `CONDUCTOR_ALCHEMY_PHAT` to the folder containing the five exports and run `swift test --filter reopenedSwitchesMatchIndependentLogicCopies`.

| Thunder Line state | Native copy |
| --- | --- |
| Original and reopened | `thunderraw118.acp` and `thunderrawback118.acp` |
| Bass Enhancer Phat on | `thunderbassback118.acp` |
| Both on | `thundercompback118.acp` |
| Both off again | `thunderresetback118.acp` |

**Isolating each switch.** A separate fixed-phase saw patch used the two effect blocks from Thunder Line in slots 1 and 2. We left Bass Enhancer amount at 0.295 and tune at 0.77, and compressor amount at 0.41 and release at 0.31. Each eight-second, 48 kHz, 24-bit stereo bounce used eight repetitions of MIDI note 48 at velocity 80, spaced 960 ticks apart and lasting 480 ticks each.

| State | Stereo RMS | Sample comparison |
| --- | --- | --- |
| Both off | −26.153 dBFS | Baseline |
| Bass Enhancer Phat only | −26.153 dBFS | Identical to baseline |
| Both on | −26.388 dBFS | Difference from preceding bounce measured −57.622 dBFS RMS in each channel |
| Both on after reopen and reconnect | −26.388 dBFS | Identical to both on. All 935 parameters and four routes matched |
| Compressor Phat only | −26.388 dBFS | Identical to both on |
| Both off again | −26.153 dBFS | Identical to baseline |

**Bass Enhancer control test.** We lowered source A by an octave and set its level to 1, master volume to 0.4, Bass Enhancer amount to 1 and tune to 0.45. The compressor was bypassed. Phat off and on gave identical samples at −35.661 dBFS RMS. Bypassing the Bass Enhancer itself changed the level to −39.831 dBFS RMS. Reset restored the original audio exactly. This confirms the effect was active. The audible effect of its Phat switch remains unverified under [#74](https://github.com/ion-cascade/conductor/issues/74).

## Acoustic Reverb

Of the 456 installed factory presets, 351 contained an Acoustic Reverb. Each used effect type 11 with 17 automatable parameters followed by three fixed settings. All 1,053 fixed values decoded and re-encoded to their original text. The factory comparison now includes all three in file order.

We placed the Acoustic Reverb block from Aquatic Resonator in rack 1, slot 1 of a fixed-phase test sound. We kept the mix at 0.485 and played the same three MIDI notes before each eight-second stereo bounce. Each edit changed one of the 899 parameters and preserved the four routes.

We applied the edits in order. For each step we subtracted the previous bounce at its original level and measured the RMS difference in each channel.

- **Quality** went from 1 to 0.355. The difference measured −38.179 dBFS on the left and −36.687 on the right.
- **Variation** went from 0.775 to 0.045. The difference measured −37.723 dBFS on the left and −37.497 on the right.
- **Size** went from 1 to 0.235. The difference measured −37.728 dBFS on the left and −36.160 on the right.

After saving, reopening and reconnecting, all 899 settings and four routes matched. Independent Logic exports confirmed the three values. The edited and reopened bounces matched sample for sample at 48 kHz and 24 bits. The PCM SHA-256 began with `97266b40bb21`. Resetting all three settings recovered the original PCM exactly (`8792d59ec20b`).

**Reproduce the checks.** Set `CONDUCTOR_ALCHEMY_ACOUSTIC` to the directory holding the fixed-phase input `roomfixture118.acp` and Logic exports `roomedit118.acp` and `roomback118.acp`. Set `CONDUCTOR_ALCHEMY_FACTORY_STEPS` for the Aquatic Resonator and Kaleidoscope Skies exports (`resonator118.acp` and `skies118.acp`). Run `swift test --filter acousticSetup`. The factory test changes each setting separately and checks that the altered patch fails even without a complete sound fingerprint.

## Delay setup

The Mac mini inventory found 329 delay instances in 327 of 456 installed browser presets. All eight setup values per instance decoded and encoded back to their original text. The factory comparison also checks both filter versions. This inventory covers the installed files. The original Slapback and Dimension Vortex checks used the first six bindings. The two Fat switches were checked separately.

Tools Of Construction reported six additional setup values for its delay. Its original 1,834 parameters and sound fingerprint stayed unchanged. The earlier factory audio discrepancy remains open.

For the [Slapback example](alchemy.md#edit-a-stereo-delay), we initialized Alchemy, set source A oscillator phase to 0 and inserted Slapback into the first slot of rack 1. The edit changed only the five requested settings. Filter 2 retained type 0. All 884 parameters, routes and the edited sound fingerprint matched after reopening and reconnecting. The original bounce measured −28.731 dBFS RMS. The edited and reopened bounces both measured −31.228 dBFS RMS and matched across all 384,000 stereo frames. Resetting the five controls recovered the original sound fingerprint and PCM.

**Dimension Vortex.** We changed only `effects.1.4.type_1.DelF2Typ` from 21 to 4. The other 3,372 parameters, all 40 routes and the source digests stayed unchanged. The difference between original and edited audio measured −56.267 dBFS RMS on the left and −56.500 on the right. Original and edited bounces each matched their reopened PCM exactly. Restoring 21 recovered the original sound fingerprint and PCM.

**Scope.** All five bundled delay subsettings used filter version 1. Tools Of Construction and Dimension Vortex used version 0. The tests check the two tables separately and refuse an index from the wrong table. The Slapback check covers a combined edit. Individual switch contributions and every possible index have not been tested live.

To repeat the Swift checks, put independent exports of Initialize, Tools Of Construction and the reopened Slapback edit in one folder as `Canonical118.acp`, `toolstest118.acp` and `delaychange118.acp`. Set `CONDUCTOR_ALCHEMY_DELAY` to that folder. Save the original and reopened edited Dimension Vortex exports as `delaylegacy118.acp` and `delaysecond118.acp`. Set `CONDUCTOR_ALCHEMY_DELAY_FILTER` to their folder and run `swift test --filter delaySetup`.

## Delay filter Fat switches

The [Delay example](alchemy.md#change-the-delay-filter-sound) uses Slapback in rack 1, slot 1. For the comparison, initialize Alchemy and set `source.a.oscillator.phase` to 0. Play eight half-second notes at pitch 48, velocity 80 on channel 1, one per second at 120 BPM. Solo the instrument and bounce eight seconds at 48 kHz, 24-bit stereo. The Mac mini checked the MIDI notes before every bounce.

**Independent edits.** Both filters were enabled and both Fat switches started off. Enabling only `DelF1Fat` changed the left and right audio by −42.079 and −42.752 dBFS RMS. Enabling `DelF2Fat` with the first switch still on changed them by −49.870 and −50.158 dBFS RMS. These numbers measure the difference between renders. Each native read changed exactly one parameter.

**Reopen.** After saving, reopening and connecting through a new relay, all 949 parameters, four routes and the sound fingerprint matched. Both switches remained on. All 384,000 stereo frames matched the edited PCM. A numeric value for the first switch submitted with a valid change to the second failed before writing. A fresh read confirmed neither had changed.

**Cutoff and reset.** With both switches on, changing only `DelF1Cut` from 0.65 to 0.42 produced differences of −51.914 and −51.842 dBFS RMS. Returning the cutoff to 0.65 and switching both Fat controls off restored the original PCM exactly. The checker rejects silent channels and samples at the 24-bit ceiling. It requires changes above −90 dBFS RMS on both channels for each isolated edit, identical PCM after reopening and an exact return to the original audio after reset.

```sh
python3 Scripts/check-alchemy-delay-fat.py \
  original.wav first.wav both.wav \
  reopened.wav cutoff.wav restored.wav
```

**Dirty Quantum Water Jug.** Rack 1, slot 3 uses two type 21 filters with Fat enabled. The factory sound and the edit with both switches off each retained all 1,131 parameters, 120 routes, both sample digests and their respective sound fingerprints after reopening and reconnecting. At the factory volume, the two edited bounces reached the PCM24 ceiling on 154 and 118 samples across both channels. Neither counts as clean audio evidence. Restoring both switches recovered the original sound fingerprint and a level of −21.855 dBFS RMS.

**Repeat at lower volume.** With both Fat switches off and `master.volume` at 0.6, 26 and 17 samples still reached full scale. At 0.2 the edit and reopen passed the [audio comparison](alchemy-qualification.md#what-the-audio-checks-measure). They measured −15.532 and −16.174 dBFS RMS and both peaked in the 660 Hz band. Sample peaks reached −0.024 and −0.087 dBFS. That leaves very little headroom. These renders varied between plays, so use the fixed-phase Slapback test above to isolate each switch.

To reproduce the factory comparison, save independent copies from Logic after reopening the original and the edit as `dfjugback118.acp` and `dfjugoffback118.acp`. Set `CONDUCTOR_ALCHEMY_DELAY_FAT` to their directory on the Mac and run `swift test --filter delaySetupLegacyFatMatchesIndependentCopies`. The test checks the installed preset against the original and rejects either switch changed independently.

**Filter tables.** Each Delay instance has separate version and type rows for each filter. An unknown version or type keeps that filter’s Fat switch unavailable. The version rows remain read-only. The installed library had three instances with Fat enabled on filter 1 and three on filter 2, across four presets. The focused Swift checks cover both versions, separate racks, unsupported types, malformed flags and round trips on all five bundled Delay settings.

## Additive effect slots

**Repeatable starting point.** We [enabled additive synthesis](alchemy.md#shape-an-additive-sound) on initialized source A with the oscillator off and level 0.55. We set amplitude, pitch and pan to 0.78, 0.67 and 0.81. The three shapes were Fundamental, Harmonic and Unison. Logic exported `NewAdditiveEffects = 1`. Each eight-second solo bounce used MIDI notes 48, 52 and 55 at velocity 80.

**Stored selectors.** We changed amplitude shape to OddEven, pan shape to OddEven and pitch shape to Dbl-Odds in separate edits. The two baseline bounces, three edited bounces, reopened bounce and reset bounce all had byte-identical PCM. Logic retained the edits. This test established no audible effect from those selectors on this patch.

**Effect slots.** Starting from the reset patch, we used the parameter IDs returned by `additive_effect_slots.a` and kept each edit for the next step.

| Edit | Result |
| --- | --- |
| Amplitude · slot 1, type 2 · first parameter 0.33 | Level fell from −34.674 to −36.023 dBFS RMS. Spectral centroid fell from 2,354 to 2,107 Hz. |
| Pan · enable slot 3, type 15 · 0.86, 0.47, 0.30, 0.38 | The channels had been identical. Left and right now measured −32.32 and −42.32 dBFS RMS. |
| Pitch · enable slot 2, type 9 · first two parameters 0.68, 0.35 | The fundamental stayed at 130.67 Hz. The strongest overtone moved from 392.33 to 486.67 Hz. |

We measured the partials with a three-second Hann window starting 100 ms into the held first note, averaging channel magnitudes. These results apply to the tested types and settings.

**Recall.** After saving, reopening and reconnecting, all 864 parameters, routes and sample identities matched. The final two bounces had identical PCM at −34.925 dBFS RMS. We cleared solo, closed the fixture, stopped the private bridge and verified the original project's 11 files were unchanged.

For independent export comparison, set `CONDUCTOR_ALCHEMY_PARTIALS` to a directory containing `Canonical118.acp` (initialized), `partialpitch118.acp` (three selector edits) and `fxpitch118.acp` (selectors reset and all three slot edits). Run `swift test --filter AlchemyAdditiveEffectsTests`.

## Spectral effect slots

All 1,824 source records from the 456 installed presets had both spectral effects switched off and both type indices at zero. We used [two separate edits](alchemy.md#edit-two-spectral-effects) to exercise the slots on Octave Strums. Only source A was active. It used six spectral zones and no additive engine.

The Mac mini played three verified notes for each eight-second stereo bounce. We compared 1,174 parameters, 29 routes, sample identities and the two slots on every source. Independent Logic exports confirmed each switch, type and set of four values. After reopening the two-slot edit and reconnecting, the full sound fingerprint matched.

- **Factory sound.** Both bounces had identical PCM at −35.905 dBFS RMS. The dominant peak was 390 Hz.
- **First slot.** Type 1 with the first four settings measured −25.755 dBFS RMS at 260 Hz.
- **Both slots.** With the second slot also set to type 1, the first and reopened bounces measured −13.325 and −13.236 dBFS RMS. The peak moved from 240 to 250 Hz. The centroid moved from 1,690.518 to 1,658.624 Hz. The comparison passed with different PCM.

**Bypass and restore.** Slot 2 alone measured −34.231 dBFS RMS at 260 Hz. Bypassing both recovered the exact factory PCM while retaining both sets of parameters. Re-enabling both restored the edited fingerprint and passed the comparison at −13.232 dBFS RMS and 250 Hz.

**Limits.** These checks establish the effect of the two groups of controls. The menu checks below identify type 1 as Smear. The two-slot test does not isolate the sound of each parameter. Earlier on Mystic Stringed Pluck, the edit survived export but its audio difference was close to the variation between unchanged renders. Muting its additive layer gave a peak of −68.751 dBFS. Conductor flagged that bounce as near-silent and it remains excluded from passing audio evidence.

**Reproduce the checks.** Set `CONDUCTOR_ALCHEMY_STRUMS` to the folder with `strumbase118.acp` and `strumdry118.acp` from the original and reopened preset. Set `CONDUCTOR_ALCHEMY_STRUM_SLOTS` to the same folder with `strumone118.acp`, `strumboth118.acp`, `strumback118.acp` and `strumtwo118.acp`. Set `CONDUCTOR_ALCHEMY_VARIABLE` to the folder with `stringed118.acp`. Run `swift test --filter AlchemySpectralEffectsTests`. Changing any of the 48 slot values on the factory export must fail the standalone control comparison.

### Named spectral effects

**Menu mapping.** With Octave Strums on source A, we chose the same item in both native menus, then exported the patch from Logic. We repeated this for all 11 effects and None. Both slots returned the same type and defaults for every selection. The menu order differs from the numeric IDs. Choosing None turned the slot off and reset its values to 0.8, 0, 0 and 0. Selecting Smear again required enabling the slot first in Logic.

**Editor limits.** This test used the Advanced view at 100% on the Mac mini. A notification covered part of the editor during setup. We moved the editor, checked the target again and restored the original frame. The test used native menu items in a disposable project. Conductor edits the patch directly. The menu check does not establish automatic recognition of all three tabs or multi-display support.

**Recall method.** Each row pairs two different selections. We compared the edit with the independent menu exports, saved the project and bounced the same three notes. After reopening and reconnecting, we read the patch again under fresh references and repeated the bounce. The audio check requires less than 1 dB RMS difference, at most 10 Hz peak movement and less than 15% change in spectral centroid. We measured level over eight seconds and spectrum over the first four.

All six reopened patches matched the edited sound fingerprints, 1,174 parameters, 29 routes and sample identities. All 12 bounces passed signal checks. The pairs differed in PCM. These comparisons test recall of the paired edits, without isolating the contribution of each effect.

| Slot 1 and slot 2 | RMS change | Peak shift | Centroid change | Audio check |
| --- | ---: | ---: | ---: | --- |
| Bloom + Blur | 0.626 dB | 10 Hz | 1.53% | Pass |
| Cloud + Freq Shift | 0.227 dB | 10 Hz | 2.05% | Pass |
| Freq Stretch + Gate | 0.036 dB | 0 Hz | 1.11% | Pass |
| Glide + Metallize | 0.008 dB | 0 Hz | 0.39% | Pass |
| Shimmer + Shuffle | 0.070 dB | 0 Hz | 0.31% | Pass |
| Smear + None | 0.231 dB | 10 Hz | 1.57% | Pass |

**Repeat the menu comparison.** Keep the initial two-slot export as `strumback118.acp`. Save the 12 exports as `fxname118x1.acp` through `fxname118x12.acp`, in this order — Bloom, Blur, Cloud, Freq Shift, Freq Stretch, Gate, Glide, Metallize, Shimmer, Shuffle, None and Smear. Point `CONDUCTOR_ALCHEMY_SPECTRAL_MENU` at their folder and run `swift test --filter AlchemySpectralMenuTests`. The comparison checks each complete sound fingerprint. It does not play audio.

## Partial shape checks

**Source isolation.** We loaded Mystic Stringed Pluck in a disposable project and muted source B to hear A alone. The [four shape edits](alchemy.md#select-additive-and-spectral-shapes) survived saving, reopening and reconnecting. The independent export differed from the original in those four settings and the source B switch. All 1,102 parameters, routes, sample identities and the paired EQ value matched the expected state.

**Recall.** With identical MIDI the immediate and reopened solos measured −47.194 and −47.176 dBFS RMS. Both peaked at 450 Hz. The original two-source comparison remains open. A successful solo comparison does not establish an audible effect from each selector.

**Choices.** With source B muted, Logic returned all seven additive amplitude choices, five pan choices, six pitch choices and four spectral amplitude choices across seven combinations on A. Only the four selector rows varied. The legacy pan value `Doubles.csv` and legacy amplitude text `Fmt htness` are outside the writable list.

**Clearing shapes.** Choosing `Default` for the three additive selectors and `Off` for spectral left three empty additive rows and one literal `Off` in the reopened export. Solo levels measured −46.903 and −46.823 dBFS RMS, both at 450 Hz. Restoring the original shapes recovered the isolated fingerprint. Its immediate and reopened solos measured −47.188 and −47.193 dBFS RMS.

**Spectral amplitude alone.** Switching only `source.a.spectral.amplitude_shape` from `Fmt 1` to `Fmt 3` shifted energy higher. The first four seconds measured 1,146.7 and 1,144.1 Hz spectral centroid before the edit, then 1,332.9 and 1,334.2 Hz with `Fmt 3`. Each pair includes a reopened bounce. Restoring `Fmt 1` recovered the original isolated fingerprint. Two further renders measured 1,143.3 and 1,143.1 Hz. All six peaked at 450 Hz.

**Repeat the readback check.** Export the original preset as `stringed118.acp` and mute B. Export the example as `shape1118.acp`, the cleared choices as `defaults118.acp` and the restored shapes as `restored118.acp`. Change only spectral amplitude to `Fmt 3` and export `fmt3118.acp`. Set `CONDUCTOR_ALCHEMY_SHAPES` to the folder and run `swift test --filter AlchemyPartialShapeTests`.

## Factory filter cutoff

All 458 installed revisions had 14 cutoff rows each. The comparison rejected 42 individual cutoff changes across three independent exports. When Logic loaded 20 factory presets, it appended a modulation route to 44 of the 280 cutoff rows. The original cutoff values matched. For example, one source in Arp Voyage kept its cutoff at 0.5000 while the route count rose from one to two.

Conductor compares both main cutoffs and all three cutoffs for each of sources A–D in file order. It treats a scalar as a value with zero offset. For modulated values it compares the value and offset separately from the route count. A two-value row such as the second main cutoff in Ashes Of Time must still match both numbers in that specific format. Changing the global arpeggiator level in eight exports left this control comparison unchanged. The full fingerprint rejected all eight. This comparison cannot establish that every route matches. Where a complete sound fingerprint is available, it remains mandatory.

To reproduce the substitution check on the reference Mac, put the three independent exports in `CONDUCTOR_ALCHEMY_FIXTURES` as `Arp.acp`, `Another.acp` and `Coal.acp`. Run `swift test --filter factoryCutoff`. The test changes one of the 14 values at a time in each export, including inactive filters. Run `swift test --filter installedAlchemySelectionAndIndependentReadback` with the same folder and installed media to check all 458 revisions.

## Filter drive checks

In the 456 installed files, 25 of 53 enabled version 0 main filters of type 1 stored nonzero drive. The only enabled source filter with nonzero drive used version 0, type 11 in Scrapyard Bass. We tested those types on a fixed-phase oscillator in a disposable project. The two Fat switches stayed off.

| Drive settings | RMS (dBFS) | PCM hash¹ |
| --- | --- | --- |
| Both zero | −25.2307 | `0e5f5224` |
| Main 0.44 | −24.2491 | `181cdc34` |
| Both set | −19.8324 | `0f20b2e4` |
| Reopened | −19.8324 | `0f20b2e4` |
| Source 0.765 | −18.7485 | `6799e8cb` |
| Both zero | −25.2307 | `0e5f5224` |

¹ First eight digits of the stereo PCM SHA-256. RMS was equal in both channels.

The same three notes were read back before each eight-second bounce. After reopening and reconnecting, all 878 parameters, four routes, source identities and sound fingerprint matched. Logic’s independent export stored main drive 0.4400 and source A drive 0.7650. Each drive changed both channels with the other control at zero and at its test value. Recall and reset were sample-exact. The [six-render checker](../../Scripts/check-alchemy-filters.py) passed. The [type 4 comparison](#filter-fat-checks) below still showed no difference.

Set `CONDUCTOR_ALCHEMY_DRIVE_PAIR` to the directory containing the independent exports `legacyboth118.acp` and `pairboth118.acp`. Run `swift test --filter filterDriveReopenedPair` to compare the two filter types, drives and versions with the reopened sound. The test also resets both drives and checks the original bytes.

## Filter Fat checks

**Stored settings verified. Audio effect unconfirmed.** The Mac mini loaded two copies of the same fixed-phase sound with different filter versions. The initialized patch refused Fat on type 0 before writing, including an unrelated pan edit in the same request. For the positive checks, both main filter 1 and source A filter 1 were active. Cutoff and resonance were 0.61 and 0.54 on the main filter and 0.68 and 0.39 on the source.

For each pair we bounced the same eight seconds of MIDI with neither switch, main only and both. We saved, reopened and reconnected with both switches on. All 878 parameters, four routes, source identities and the sound fingerprint matched. Independent ACP exports retained both flags. We bounced again, then switched off the main filter’s Fat setting and finally the source’s. Both drives were zero.

| Version / type | RMS (dBFS) | PCM hash¹ |
| --- | --- | --- |
| 1 / 2 | −29.3739 | `81317cc6` |
| 0 / 4 | −20.8371 | `a04275b6` |

¹ The first eight digits of the stereo PCM SHA-256 identify each set. RMS was equal in both channels.

Each render contained 384,000 stereo frames at 48 kHz and 24 bits. The signal changed between filter configurations. Within each configuration the switch comparisons failed the audio difference check.

**Drive and cutoff control.** With version 0, type 4, we set main drive to 0.156 and source drive to 0.765. Neither the drive edit nor enabling both Fat switches changed a sample. We reset both drives and switches, confirmed the original fingerprint and PCM, then changed only main cutoff from 0.61 to 0.21. Both channels fell to −35.5699 dBFS RMS. The bounce captured the cutoff change. This result does not establish why the other settings had no measurable effect.

**Source type 11 with drive.** Scrapyard Bass stores source C filter 2 with version 0, type 11, drive 0.765 and Fat on. We tested that combination on source A filter 1 of the fixed-phase sound from the drive check. We kept main drive at zero. Changing only Fat produced the same audio as the source-only drive bounce. After reopening and reconnecting, all 14 reported filter versions, 878 parameters and four routes matched. The independent ACP retained the flag. The reopened bounce again matched the source-only result exactly. This test did not load Scrapyard Bass or reproduce its modulation.

To repeat the audio comparison on this deterministic patch, pass the six WAVs to the [filter checker](../../Scripts/check-alchemy-filters.py) in bounce order.

```bash
python3 Scripts/check-alchemy-filters.py base.wav main.wav both.wav reopened.wav source.wav reset.wav
python3 Scripts/check-alchemy-filters.py --single base.wav edited.wav reopened.wav reset.wav
```

The checker requires exact recall and reset. For each switch, the standard deviation of the difference must exceed 0.00001 of full scale on each channel with the other switch both on and off. A pass establishes a measurable difference. The two sets above both failed.

The 456 factory files contained 6,384 main and source flags, 104 set. The version 0 type lists cover 4, 13 and 21 on the main filters and 4, 11, 13 and 21 on sources. For version 1 we tested type 2. These lists constrain writes and do not establish audible effects for every type. The factory comparison rejected 36 substitutions of flags and version numbers, including six delay filter flags, across three independent exports.

To repeat the Swift checks, set `CONDUCTOR_ALCHEMY_FIXTURES` to the local fixture directory containing the reference presets and `fatboth118.acp`. Set `CONDUCTOR_ALCHEMY_FAT_EXPORT` and `CONDUCTOR_ALCHEMY_FAT_LEGACY` to the reopened version 1 and version 0 exports respectively. Run `swift test --filter filterFat`. The slot tests exercise all 14 positions in memory. The live edits cover the two positions above.
