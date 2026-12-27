# Keep the loop crossfade in Controls

If a preset is marked **Controls passed** in the [factory index](alchemy-factory.md), leave that instance in **Controls**. Switching to **Editor** after reopening can clear a loop crossfade on source A. Use a project copy if you need the graphical editor.

1. Check `list_alchemy_presets` before initializing. Look for `load_policy` equal to `keep_controls_view_after_initialize`. A matching title alone is insufficient.
2. Initialize the destination, then pass `"keep_controls_view": true` with the [usual load arguments](alchemy.md#browse-save-and-recall). Conductor checks the installed revision and media, loads in Editor, then selects Controls. Loading Sequential Acoustics directly in Controls changed delay settings, macro labels and routes in the test project. If it changes the view, expect `ui_restored: false`.
3. Check for a verified result with `recall_method` equal to `factory_controls_view`. Save the project. You can close the plug-in window while in Controls.
4. After reopening and reconnecting, get fresh references and call `get_alchemy_state`. Compare the sound fingerprint, parameters, routes and samples. The snapshot can change. Use the latest snapshot for any further write.

The default load still refuses affected revisions. This option does not repair a lost flag or unlock renamed copies. See the [original Editor results](alchemy-qualification.md#factory-loop-crossfades).

## Mac mini checks

Logic Pro 13.0.1 saved and reopened each test project with Controls selected. The original tests compared two native exports and two solo bounces with the same MIDI. Exact means identical audio samples. For the original tests, Within limits means both renders passed the [level and frequency checks](alchemy-qualification.md#what-the-audio-checks-measure). The table abbreviates the sound fingerprint. Conductor compares the full value.

**1.20 rechecks.** Arp Psychedelic Chord, Contemporary Villain, The Sad Choir and Vocal Percussion passed in Controls under the [variation protocol](alchemy-variation.md). For these rows, Within limits means all ten calibration renders and both independent renders met the variation and signal requirements. Four native exports per sound preserved the affected crossfade. For Nitrogen Port, Within limits refers to the separate four-load test below. The original pair results below remain available for comparison.

| Factory sound | Parameters | Sound fingerprint | Audio |
| --- | ---: | --- | --- |
| `Arp Psychedelic Chord` | 2714 | `de5e34606704fa50` | Within limits |
| `Contemporary Villain` | 1710 | `601ab902056891df` | Within limits |
| `Endless Strummer` | 1047 | `1576a27107929dd8` | Within limits |
| `Girls Choir-Staccato-Da` | 2803 | `a7293a6e486e9652` | Exact |
| `Girls Choir-Staccato-Ee` | 2695 | `6aec548df41dea42` | Exact |
| `Girls Choir-Staccato-Pa` | 2857 | `7ad10e1214701fd8` | Exact |
| `Nitrogen Port` | 2364 | `86837aabe3c50612` | Within limits |
| `Old Vinyl Piano Mallet` | 1243 | `6736709552e7bfc9` | Exact |
| `Organic Android` | 1136 | `7150881519d7ed05` | Within limits |
| `Pebble Snare` | 1132 | `f52642cb816ced74` | Within limits |
| `Rock Kicks` | 1557 | `f7a2b162cde55738` | Within limits |
| `Scanners` | 2211 | `02047e75a86c0272` | Within limits |
| `Sequential Acoustic Morphs` | 1081 | `9c23b4d46ec492c8` | Exact |
| `Sequential Acoustics` | 1094 | `371137402b54050b` | Exact |
| `Space Pan Flute` | 1029 | `87aff37290349fd8` | Within limits |
| `Streaming Strummer` | 1045 | `19981770fb3e6247` | Exact |
| `Ta Ta Arps` | 1914 | `74070c748694db95` | Exact |
| `The Sad Choir` | 1073 | `2a934388889b49ae` | Within limits |
| `Those Insects` | 1077 | `5ed74d697d6ad1fb` | Within limits |
| `Traveller In Time` | 1335 | `a18ce40d26886d18` | Within limits |
| `Vocal Percussion` | 1122 | `3e651fbe1c559687` | Within limits |

Organic Android passed in Controls after an earlier failure in Editor. Both new renders peaked at 390 Hz. This pair does not establish why the earlier renders differed.

**Which zone changed in Editor?** Source A lost the flag on zone 58 for Arp Psychedelic Chord, zone 19 for Contemporary Villain and Girls Choir-Staccato-Pa, zone 15 for Girls Choir-Staccato-Ee and zone 17 for Girls Choir-Staccato-Da, Nitrogen Port and Ta Ta Arps. Space Pan Flute lost it on an empty first zone. That zone has no editable crossfade parameter, so the check reads the native file. The other thirteen presets lost the first source A flag.

**Factory conversions.** Old Vinyl Piano Mallet rounds the first 13 warp loops outwards to 44.1 kHz frames and leaves the last two unchanged. Logic maps 35 legacy values in Ta Ta Arps and two in Pebble Snare to an enabled crossfade. Vocal Percussion changes the master pan modulation source from ID 8 to ID 11. Each check requires the original file revision and the complete converted sound.

**Why the view matters.** On a separate copy of Streaming Strummer, reopening in Controls preserved all 1,045 parameters. Changing only the view to Editor at 100% turned off `source.a.zone.1.loop_crossfade`. No other exposed parameter changed. Matching audio alone would have missed the fault.

To audit a pair, use the [factory checker](../../Scripts/check-alchemy-factory-pair.py) with `--controls-recall --controls-exports first.acp reopened.acp` and the [six session logs](alchemy-qualification.md#what-the-audio-checks-measure). It requires explicit consent in the load request, distinct references after reconnecting, two distinctly named, independent exports in Controls with the affected flag enabled, matching sound and media, verified solo transitions and two separate renders.

### Nitrogen Port

**Controls passed in 1.20.** Eight fresh exports preserved the flag on zone 17. The [40-render test](alchemy-distributions.md) used a seven-second note at the original velocity. The following measurements describe the earlier failed pairs. [Editor lost the loop crossfade](alchemy-qualification.md#factory-loop-crossfades) on source A, zone 17. Controls preserved it across reopening and reconnecting. All 2,346 parameters, 103 routes and the sound fingerprint matched. Both renders failed the near-silence check, with peaks of −58.771 and −60.268 dBFS and RMS levels of −74.499 and −75.346 dBFS. The levels were within 1 dB of each other, but neither render was loud enough to qualify. Both load requests stopped before writing. Switching the reopened test instance to Editor then cleared only the zone 17 crossfade. An independent export matched the earlier Editor result.

**Seven-second note diagnostic.** On the same Mac mini, a private test build allowed this exact revision in Controls. We changed the MIDI from eight half-second notes to one seven-second note at the same pitch (48), velocity (80) and channel (1). Logic’s MIDI exports confirmed 6,720 ticks at 480 PPQ and 120 BPM before each eight-second solo bounce. Both notes on the neighbouring track stayed intact.

After saving, reopening and reconnecting, both independent exports retained all 2,346 settings, 103 routes, sample identities and the zone 17 crossfade. The sound fingerprint matched the earlier short-note test. The sustained renders measured −58.442 and −57.715 dBFS RMS, both peaking at 1,310 Hz. RMS rose from −73.47 to −55.61 dBFS between the first and sixth seconds of the first render. The second rose from −70.01 to −55.44 dBFS over the same intervals. This establishes output above the analyzer threshold with a longer note. It does not isolate a particular envelope or resolve the original near-silence result.

To reproduce the audit, add `--sustained-diagnostic` to the Controls audit above. The checker requires the sustained note in both native MIDI exports and keeps the same audio limits. It reports `factory_qualified: false` and exits with status 1 even when both renders compare successfully. The standard check still requires the original eight notes.

### Contemporary Villain

**Controls passed the 1.20 recheck.** The following measurements are from the original test. The [Editor test](alchemy-qualification.md#factory-loop-crossfades) passed the audio comparison but lost a loop crossfade. Keeping the instance in Controls preserved the flag on source A, zone 19. All 1,692 parameters, 92 routes and the sound fingerprint matched after reopening and reconnecting. Both renders peaked at 70 Hz, but the RMS level moved from −58.541 to −57.086 dBFS. The 1.455 dB difference exceeds the 1 dB limit.

### Vocal Percussion

**Controls passed the 1.20 recheck.** In the original test, all 1,103 parameters matched and the flag stayed enabled. The dominant frequency moved from 1,030 to 1,050 Hz, exceeding the 10 Hz limit. The original Editor run showed the same change. The Controls renders measured −36.767 and −36.371 dBFS RMS.

### The Sad Choir

**Controls passed the 1.20 recheck.** The following measurements are from the original test. Reopening in Editor cleared the loop crossfade on source A’s first zone. In a separate Controls test, the crossfade stayed on and both native exports matched across 1,055 parameters and 33 routes. The solo renders measured −43.659 and −42.328 dBFS RMS. Their 1.331 dB difference exceeded the 1 dB limit.

Logic converted resonance from 0 to 1 on source B’s first filter and source A’s second filter. The modulation depth on B’s first filter changed from 1 to 0.25. Its second filter kept the original depth of 1.

Switching the reopened instance from Controls to Editor at 100% cleared only the zone 1 crossfade. The resulting fingerprint matched the Editor reopen. The final build refused both load requests before writing. Fresh reads confirmed the previous sound stayed unchanged.

### Arp Psychedelic Chord

**Controls passed the 1.20 recheck.** The following measurements are from the original test. Logic converted the first filter’s resonance on source A from 0 to 1. After reopening in Editor, Logic cleared the loop crossfade on zone 58. All other exposed parameters matched. The native comparison failed before any Editor bounce.

In a separate Controls test, the crossfade stayed on and both native exports matched across 2,696 parameters and 26 routes after reopening and reconnecting. The solo bounces measured −29.069 and −29.410 dBFS RMS. The strongest band moved from 70 to 130 Hz, outside the 10 Hz limit.

Switching the reopened instance from Controls to Editor at 100% cleared only the zone 58 crossfade. The resulting sound fingerprint matched the earlier Editor failure. The final build refused both load requests before writing. Fresh reads confirmed that the sound stayed unchanged.

### Endless Strummer

The initial load stopped with `factory_readback_mismatch`. Logic converted filter 2 resonance from 0 to 1 for this revision (type 36, version 0). After reopening in Editor, source A lost its first zone’s loop crossfade. We did not render an Editor pair.

Conductor now refuses the default load before writing. With `keep_controls_view` enabled, both native exports matched across 1,047 parameters, 28 routes and all 21 checked read-only fields after reopening and reconnecting. Both bounces peaked at 30 Hz. Their levels were −28.670 and −28.513 dBFS RMS. The audio samples differed within the allowed limits.

## Checking consecutive bounces

**Vocal Percussion can cross the frequency limit without reopening.** The comparison identifies the strongest spectral band. It cannot establish whether tuning changed. In the longer control the same project and track references stayed valid. No document open request was sent. The first two bounces peaked at 1,050 and 1,030 Hz.

- **Standard export.** Two of three pairs failed. Peaks in order were 1,030, 1,050 and 1,050 Hz.
- **Three bounces with the document held open.** All three pairs passed. Peaks were 1,040, 1,040 and 1,030 Hz.
- **Eight bounces with the document held open.** Sixteen of 28 pairs failed. Peaks were 1,050, 1,030, 1,050, 1,030, 1,030, 1,030, 1,050 and 1,050 Hz.

Each series ran on a single connection. The Mac mini read the same eight notes before each bounce. Four native reads per series matched all 1,103 parameters, routing, samples and sound fingerprint. At the time of this test, standard export requested the project through Launch Services before verifying its path. The temporary diagnostic build instead required the already open test document, verified the same path and recorded `opened: false`. It did not change the audio checks. The cause of the variation remains open in [#73](https://github.com/ion-cascade/conductor/issues/73).

Use the [series checker](../../Scripts/check-alchemy-render-series.py) with the Conductor Echo fixture. Capture solo on and save in a separate connection. On one connection inspect the session, read Alchemy with `open_editor`, then read with `close_editor`. For each bounce inspect again, read the lead MIDI and run the [eight-second export](alchemy-qualification.md#what-the-audio-checks-measure). Repeat the opening inspection and two reads, then save. Capture solo off and save separately.

```sh
python3 Scripts/check-alchemy-render-series.py session.jsonl first.wav second.wav third.wav \
  --solo-logs solo-on.jsonl solo-off.jsonl
```

Supply two to eight WAVs in export order with their original evidence filenames. Use `--existing` when all exports report `opened: false` and the project, track and topology references stay fixed. The checker verifies the silent frame ratio as well as peak level against the native export receipt. The checker compares every pair and exits with status 1 if any comparison fails. Even a passing series does not prove recall after reopening.

Add `--compare-factory` with `--existing` to [compare the size of each change](alchemy-qualification.md#variation-without-reopening) with the original failed pair. This requires the same preset, sound fingerprint and view, along with a measured level, frequency or centroid failure.

## Repeated bounces in 1.18

For a single bounce with explicit `bounce_settings`, Conductor can reuse the focused, idle Logic 13 Arrange window. It checks the project path through Accessibility and AppleScript and verifies the same Logic process and focus again. If the second check fails, the run stops without opening a project or firing a bounce. A successful reuse reports `opened: false` and `identity_verified: true`. Read the MIDI target before each export. The bounce checks the requested range and the output file. Other projects and mixed artifact requests use the usual open route.

**Square Bell Patterns.** On the Mac mini with Logic Pro 13.0.1, all ten explicit stereo PCM bounces reused the active project. The deliberate close, reopen and reconnect between runs issued new project, track and instrument references. Both independent preset exports agreed. All 1,081 settings, 32 routes and sample identities matched. The two main bounces both peaked at 130 Hz, at −35.312 and −35.356 dBFS RMS.

| Four additional bounces on one connection | Dominant frequency in order | Pairs over 10 Hz apart | Pairs at least 70 Hz apart |
| --- | --- | ---: | ---: |
| Before closing | 70, 60, 130, 130 Hz | 4 of 6 | 2 of 6 |
| After reconnecting | 130, 130, 60, 60 Hz | 4 of 6 | 4 of 6 |

Each connection kept the same project and track references, project epoch and topology generation. Four native reads agreed within each series. The same eight MIDI notes preceded every bounce. The original 70 Hz difference can occur without reopening, so the latest passing pair does not resolve [the earlier failures](alchemy-qualification.md#square-bell-patterns).
