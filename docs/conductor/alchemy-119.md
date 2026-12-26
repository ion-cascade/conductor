# Alchemy checks for Conductor 1.19

[Factory coverage](alchemy-factory.md) · [61 restricted settings](alchemy-restrictions.md) · [Compatibility](compatibility.md#alchemy-in-119)

**Save a separate project copy before testing.** Logic Pro 13.0.1 has quit unexpectedly while opening a project or editor and while reading Controls. This has also happened when opening projects outside Conductor. The cause remains unresolved.

## If Logic quits

1. Reopen the saved copy in Logic. Check which project and track are active.
2. Reconnect and obtain fresh project, track and instrument references. Read the patch again.
3. Compare the sound and settings with the last saved state before deciding whether to repeat an edit. Conductor cannot recover unsaved changes.

**What the restart test proved.** After a controlled restart, the [same bridge](alchemy-qualification.md#two-track-restart-check) issued fresh references. Both instruments, 36 notes and the two solo bounces matched. A separate [Save panel crash](https://github.com/ion-cascade/conductor/issues/80#issuecomment-8093424945) occurred after 76 hours and 44 minutes of host uptime. Conductor returned `logic_host_exited` without replaying a write or claiming interface restoration. Recovery from that crash used a new test bridge. The risk during large Controls reads remains separate.

## Reading the Alchemy tab

Call `get_alchemy_state` and check `editor_layout.view`. For `editor`, read `editor_layout.tab`. For `controls`, there is no active graphical tab. An absent tab means the current selection is unverified. Never infer it from window size.

- **Browse** returns `browse` for GuiMode 0.
- **Simple** returns `simple` for GuiMode 1.
- **Advanced** returns `advanced` for GuiMode 2.

At 100% zoom, Browse and Advanced both measured 1154 × 884 points. Simple measured 1154 × 410.

On the Mac mini, we checked the highlighted tab against the native export before and after separately saving, closing, reopening and reconnecting in each view. Each pair retained its snapshot, 1,455 parameters and 22 routes. Switching tabs changed the snapshot even though those settings stayed the same. After switching tabs, read again before editing.

Only the disposable window check used a temporary capture helper. The server reads the native export without screen recording. The tab describes that export, so it cannot identify a later manual switch.

## When a read marks the project as modified

If Logic asks you to save after a read, check the project and any unsaved work first. Use a project copy when you need to preserve the original file.

- `write_attempted: false` means Conductor did not attempt an instrument write. Reading the patch still uses Logic’s **Save A Copy As** command.
- `ui_restored: true` describes the interface. When a failed read opened a new editor, Conductor checks that the editor closed and focus returned to the original project or peer window. This flag gives no guarantee about the project’s saved state.

**Mac mini results.** In a disposable project on Logic Pro 13.0.1, an out-of-range Controls request returned focus to Tracks and left the project marked as modified. This happened again after reopening and reconnecting. Both independent exports agreed on 1,455 parameters and 22 routes. The same eight notes produced identical stereo audio.

We then tested each action directly in Logic with the test relay stopped. We started each check with the project marked as saved and compared the window’s edited indicator with Logic’s document status.

| Action | Project marked as modified |
| --- | --- |
| Open the editor | First open only, across three opens |
| Complete Save A Copy As | Both exports |
| Cancel Save A Copy As | No |
| Switch to Controls and back to Editor | No in either direction |
| Close the editor | No across three closes |

The two completed exports matched the earlier patch apart from the chosen name and file padding. These checks cover one sound. Opening other sounds can affect [loop crossfades](alchemy-controls-recall.md).

## Saved shapes and waveforms

Conductor 1.19 distinguishes a saved reference from a choice you can write. For example, in **Chrysalis**, `source.a.additive.waveform` reads as `Pattern 06.raw`. Its entry in `read_only_asset_references` points to the LFO library. That file exists on the Mac mini. Its presence does not establish that the additive oscillator can use it.

Two other saved values appeared in the installed library. **Light Glider** uses `Doubles.csv` for additive pan on source A. **Abstracted Possibilities** stores `Fmt htness` for additive amplitude on source B. Neither matched a file in the corresponding Alchemy resource folder. Leave these settings unchanged to preserve the saved references.

For other unknown assets, Conductor returns `unverified_sha256_` followed by a digest of the saved reference. Compare this value after reopening to check whether the reference changed. It identifies the text in the patch. It cannot verify the file contents.

## Large Controls tables

On the Mac mini, Conductor checks that the requested row is still visible before reading its cells. Start with the visible page. Request a specific row only when needed. A partial page does not describe the entire instrument.

On Logic Pro 13.0.1 and macOS 27.2.1, Logic had been running for over 63 hours. We checked the beginning, middle and end of a 1,114-row table, then returned to the first page. A request for row 1,114 was outside the zero-based range. Conductor refused it without writing and restored the view.

After reopening and reconnecting, the same pages, layout, 1,455 parameters and 22 routes matched. Two independent Logic preset exports agreed. Three solo bounces of the same eight notes produced identical audio. The other track retained its MIDI.

This [bounded test](https://github.com/ion-cascade/conductor/commit/9007c14e) leaves the risk of a crash during a full scan unresolved. The earlier [editor and project opening failures](alchemy-qualification.md#detecting-a-host-exit) remain recorded under [#80](https://github.com/ion-cascade/conductor/issues/80).

## Recovery verified in 1.18

The [restart test](alchemy-qualification.md#restart-between-requests) confirmed that Conductor rejected stale references after Logic restarted. During the [Secret Light crash](alchemy-qualification.md#detecting-a-host-exit), the saved sound was recovered without replaying the load. These are carried results from 1.18.

## Morph controls

On an initialized four-source patch, setting morph mode to 4 and changing the linear mode altered the sound. Each row below used the same seven-second note at velocity 80 and MIDI pitch 48.

| Morph mode | Linear mode | RMS before and after reopening |
|---|---|---|
| 4 | 2 | −64.326 dBFS |
| 4 | 0 | −46.856 dBFS |
| 4 | 1 | −34.906 dBFS |

Each pair matched all 956 parameters, routes, sample state and audio after reconnecting. Resetting both modes to 2 restored the original audio exactly. See [the measured results](https://github.com/ion-cascade/conductor/issues/74#issuecomment-8080054773).

## Archived readback

Of 394 paired factory records from 1.18, 310 contained all 52 fields marked for review in the [section inventory](alchemy-section-coverage.csv). All matched the two independent exports per preset. Three private fields report only whether data is present. The other 84 pairs predate parts of the readback schema. These checks establish neither editability nor an audio pass.

[Compatibility matrix](compatibility.md) · [1.19 milestone](https://github.com/ion-cascade/conductor/milestone/24)

## Aquatic Resonator drive

Read the patch with `get_alchemy_state`. If `parameters` includes `filter.1.drive.primary`, you can change the first value from 0 to 1 with up to four decimal places. This control does not accept modulation.

For a small change from the factory setting, include `{"changes":{"filter.1.drive.primary":0.05}}` in `edit_alchemy_patch` with the current references and snapshot. Check that `read_only_pairs` reports `filter.1.drive` as `[0.05, 0.075]`. Use fresh state to reset the first value to 0.035.

**Allow extra headroom.** On the Mac mini in Logic Pro 13.0.1, raising drive to 0.85 increased the level by 12.34 dB on eight identical notes. The four stereo bounces used the same four bars at 120 BPM.

| Stage | Drive pair | RMS (dBFS) |
| --- | --- | ---: |
| Factory | 0.035, 0.075 | −40.272 |
| Edited | 0.85, 0.075 | −27.931 |
| Reopened and reconnected | 0.85, 0.075 | −27.970 |
| Reset | 0.035, 0.075 | −40.221 |

All 1,189 parameters and 44 routes matched after reopening. Four independent Logic exports confirmed the second value and all other sound data stayed fixed. The reset restored the factory sound fingerprint. Both render comparisons passed the level, dominant frequency and spectral centroid checks. The PCM differed between renders. Conductor refused 1.1 before writing and a fresh read confirmed the original state.

## Ashes Of Time cutoff

The second main filter starts disabled. To hear the cutoff change, enable the filter and route audio through it. The following comparison uses series routing on a copy of the factory patch. Changing the routing can change the sound by itself.

1. Read the patch with `get_alchemy_state`. Check that `filter.2.cutoff.primary` appears in `parameters`.
2. Send `{"changes":{"filter.2.enabled":true,"filter.series_mix":1}}` to `edit_alchemy_patch` with the current references and snapshot. Listen to this baseline first.
3. Use the returned state to send `{"changes":{"filter.2.cutoff.primary":0.25}}`. Check that `read_only_pairs` shows `filter.2.cutoff` as `[0.25, 0.155]`. The first value accepts 0 to 1 with up to four decimal places. It cannot take a modulation route.
4. To reset the cutoff alone, set the first value to 0.995. To return to the factory routing too, switch filter 2 off and set `filter.series_mix` back to 0.

On the Mac mini with Logic Pro 13.0.1, five independent exports confirmed that the cutoff edit preserved the second value and all other sound settings. All 1,862 parameters, 41 routes and sample identities matched after reopening and reconnecting. Conductor refused 1.1 before writing. A fresh read matched the baseline.

| Stage | Cutoff pair | RMS (dBFS) |
| --- | --- | ---: |
| Filter 2 enabled | 0.995, 0.155 | −34.683 |
| Edited | 0.25, 0.155 | −42.708 |
| Reopened and reconnected | 0.25, 0.155 | −42.678 |
| Cutoff reset | 0.995, 0.155 | −34.981 |

Both comparisons passed the level, dominant frequency and spectral centroid checks with the same eight notes. The reset recovered the enabled-filter sound fingerprint. The PCM varied between renders.

## Mystic Stringed Pluck EQ width

**Factory loading remains blocked.** The original sound failed its audio comparison after reopening. This edit applies to an existing patch with the measured source layout and three-band EQ in rack 1, slot 1.

1. Read the patch with `get_alchemy_state`. Check that `effects.1.1.type_12.Eq3LoBw.primary` appears in `parameters`. Note the current value before editing.
2. With the latest references and snapshot, send `{"changes":{"effects.1.1.type_12.Eq3LoBw.primary":0.85}}` to `edit_alchemy_patch`.
3. In `read_only_pairs`, check that `effects.1.1.type_12.Eq3LoBw` now reads `[0.85, 0.0033]`. Use the latest state to restore the original first value. This control accepts 0 to 1 with up to four decimal places and does not accept modulation.

**Controlled test on Logic Pro 13.0.1.** On the Mac mini, Conductor refused the restricted factory load before writing. We opened a previously exported copy through Logic and checked its sound fingerprint. To isolate the EQ, we used a fixed-phase oscillator on C, muted A and B, disabled both main filters and the other effects, and set low-band gain to 0.15.

Changing only the width from 0.135 to 0.85 lowered the eight-note render from −41.138 to −47.722 dBFS RMS. Both channels changed. All 1,220 parameters, 45 routes and sample identities matched after reopening and reconnecting. The reopened edit reproduced the edited PCM exactly. Resetting the width reproduced the controlled baseline PCM exactly. These results apply to the isolated test sound.

## Checking a second editor

With two unlinked Alchemy editors open on the Mac mini, we requested Controls row 2047 on the Lead. Conductor refused the request without writing. It verified both window layouts and the original focus on refusal and on the next successful read.

We then changed the Lead’s source A pan to 0.188. Five independent Logic exports showed that the Control kept all 956 parameters and four routes. After reopening and reconnecting, the Lead matched all 1,455 edited settings and 22 routes. The same eight notes produced a different bounce after the edit and identical audio before and after reopening the edited project.

Logic reopened the Lead 20 points higher and 20 points to the left. The layout check covers one call. It cannot guarantee where Logic will place a window in a later session.

Separate Swift tests changed the second window’s position, size, zoom and view. Missing initial dimensions and duplicate view controls also prevented a positive restoration result. These tests simulated window changes. The live check used two stationary windows at 100% zoom.

## Missing sample during import

Conductor checks selected WAVs and the patch’s existing sample dependencies again after navigating Logic’s Open panel. Custom preset loads also check that the selected preset revision is still current. Files can still change after the last check, so Conductor verifies the result independently after submission.

In a disposable project on the Mac mini, we removed the second WAV of a two-zone sampler map while Open was visible. Conductor cancelled the panel and returned `alchemy_sample_changed`, `write_attempted: false` and `ui_restored: true`. A fresh read matched the initialized patch’s 956 settings. An independent Logic export confirmed the original fingerprint.

With both files available, a fresh map assigned keys 0–51 and 52–127 to separate WAVs. We changed source A pan from 0.5 to 0.25. After saving, reopening and reconnecting, all 998 parameters and four routes matched the edited patch. Both samples from each of three independent Logic exports decoded identically to the originals. The eight-note phrase exercised the lower zone. Its audio changed with the pan edit and repeated exactly after reopening. The upper zone was checked by file and mapping, without a separate listening test.

## Recalling a two-zone user preset

If `load_alchemy_preset` returns `unknown_or_changed_preset`, check the file before continuing. Replacing a preset with an identical copy can invalidate its ID. Use `list_alchemy_presets` to find the current revision and read the instrument again before requesting a new load.

On the Mac mini, we saved a sampler preset split at MIDI note 64, reset the instrument and replaced the test preset with a byte-identical copy while Open was visible. Conductor cancelled the panel without submitting the load. The instrument retained its initialized fingerprint and all 956 settings.

With a fresh preset ID, the load succeeded. We saved and reopened the project, reconnected and compared three independent Logic exports.

| Check | Original | After recall | After reopening |
| --- | ---: | ---: | ---: |
| Note 60, lower zone | 262 Hz | 262 Hz | 262 Hz |
| Note 67, upper zone | 330 Hz | 330 Hz | 330 Hz |
| Stereo RMS | −34.075 dBFS | −34.075 dBFS | −34.075 dBFS |

All three eight-second bounces matched sample for sample. Both WAVs contained 96,000 frames at 48 kHz. Each of the six exported companions decoded identically to its original WAV. Logic changed the sample location from Music to the project package. The two key ranges, 998 parameters and four routes matched throughout. The neighbouring track retained its MIDI, 1,455 parameters and 22 routes.

## Recovering an edit across two displays

**Check the fresh state before editing again.** When Conductor 1.19 returns `native_setting_mismatch`, the `immediate_readback` object describes the first export after the write. Keep that response while you read the instrument again.

- Compare `observed_sound_fingerprint` with `prior_sound_fingerprint` and `expected_sound_fingerprint`. A match with the prior sound does not mean the write was cancelled.
- `bound_rows_match` compares the native rows for the expected controls and their attached routes. Other saved data can still differ.
- `sample_digest_matches` compares the expected and observed sample digests. It is also true when neither patch has a sample digest.

These fields cannot authorize another edit. Use the fresh instrument reference and snapshot for any new change.

**The first verification failed.** In Logic Pro 13.0.1, an edit to Lead returned `native_setting_mismatch` with `write_attempted: true` and `safe_to_retry: false`. We left the edit alone and read the instrument from a fresh connection. Source A pan had changed from 0.5 to the requested 0.277. The other 1,454 parameters and all 22 routes matched.

Both unlinked Alchemy windows used 100% zoom on separate 3008 × 1692 displays. Independent macOS measurements showed the same frames before the edit and at recovery.

| Editor | Display | Origin | Size |
| --- | --- | --- | --- |
| Control | Main | (1422, 775) | 1154 × 884 |
| Lead | Second | (3336, 196) | 1154 × 884 |

A request for unavailable Controls row 2047 had already been refused without writing or moving either window. After the edit we confirmed the result twice, then returned Lead to its starting position on the main display for the independent exports. Three Control exports preserved its 956 parameters and four routes. Replacing only the pan value in a copy of the Lead export reproduced its original fingerprint.

The edited Lead survived a save, reopen and reconnect. The same eight notes measured −15.0293 dBFS RMS before the edit and −15.3292 dBFS afterwards. Both edited bounces matched sample for sample. The first run did not retain the mismatched fingerprint.

**The next run identified the other instrument.** The first export after the edit matched Control exactly. Two fresh reads matched the predicted Lead sound. We issued the edit only once.

**Conductor now checks focus before each settings command** when multiple editors are open. It keeps the original focus for the final restoration check. With the same two displays, the first export immediately matched the edited Lead. The invalid row request still failed safely and both windows kept their positions.

## Controls that depend on the patch

The [section inventory](alchemy-section-coverage.csv) lists 40 fields that appear as parameters only in some positions. The [factory inventory](alchemy-factory-bindings.csv) adds the fifth effect switch and the rack filter type. We checked all 42 keys against independent Logic exports from 13 Mac mini tests before and after reopening. Each column below counts one side of those pairs. The counts and values matched on both sides.

| Native section | Keys | Direct parameters | Other occurrences |
| --- | ---: | ---: | --- |
| Effects | 6 | 30 | 296 empty slots across the first five positions of five racks and one read-only filter type |
| Sequencers | 10 | 170 | 130 rows in the extra seven-step records beyond the active count |
| Sources | 8 | 172 | 156 mirrored send destinations and 88 group rows on empty sources |
| Zones | 18 | 666 | 396 rows without a sample |
| Total | 42 | 1,038 | 1,067 |

For example, the seven-step record after the last active sequencer has its own values in the preset. Exposing those values as a second sequencer on a one-sequencer patch would give the client controls it cannot use. Likewise, each source send appears four times in the native file. The four copies must agree before a single binding can represent them.

The checks used three factory comparisons, the Kaleidoscope Skies diagnostic, the separate Warm Bell Pad pitch variation edit, four additive mode edits and four granular mode edits. Tribal House Atmosphere exposed filter type 34 with version 0. Kaleidoscope Skies retained type 19 in version 1 as a read-only setting. These checks establish readback for those layouts. The factory audio failures remain recorded separately.

For factory copies with unchanged media paths, put each MCP JSON response beside its matching ACP export using the same filename stem. Run `python3 Scripts/check-alchemy-conditional.py first.acp reopened.acp`. Both exports need distinct names and fresh project, track and instrument references. For the four granular fixtures we checked the original and packaged WAV, CAF digest, source owner and normalized native fingerprint with [the granular verifier](../../Scripts/check-alchemy-granular-tempo.py) before comparing conditional rows. The factory command refuses changed media paths.

## Additive mode on sources A to D

Read the current patch before switching modes. For example, use `{"changes":{"source.a.additive.mode":"0"}}` to change source A alone. To return an active source to mode `"1"`, that source needs its own analysis zones. An analysis file on another source cannot satisfy the check. Conductor rejected all four missing-analysis cases before writing.

**Repeatability changed with pitch variation in this test.** With the original pitch variation settings on Sun Setting in Bora Bora, all four mode edits passed the level and spectral checks after reopening. None reproduced identical samples. We retained [the original measurements](https://github.com/ion-cascade/conductor/issues/74#issuecomment-8097394840).

For a separate comparison we set additive pitch variation to zero on all four sources in a disposable copy. We changed one source at a time from mode 1 to 0, saved, reopened, reconnected and reset it to 1. We kept the eight MIDI notes, levels and media fixed.

| Source in mode 0 | RMS (dBFS) | Dominant frequency (Hz) | Spectral centroid (Hz) |
| --- | ---: | ---: | ---: |
| None | −33.896 | 260 | 260.67 |
| A | −30.859 | 130 | 225.90 |
| B | −33.747 | 260 | 263.53 |
| C | −33.881 | 260 | 253.94 |
| D | −33.887 | 260 | 1950.84 |

Each edited bounce matched its reopened version sample for sample. Each reset restored the baseline audio. Restoring the four pitch variation values also reproduced the original factory audio. The [15-stage check](../../Scripts/check-alchemy-mode-control.py) compared independent Logic exports, 1,159 parameters, 30 routes, the four analysis files and solo bounces on Logic Pro 13.0.1. This comparison adds no factory qualification.

## Keys without a direct parameter

Filter [the factory inventory](alchemy-factory-bindings.csv) to rows with zero in **Factory direct** to find all 165 keys without a direct binding in the measured pairs. Of these, 162 appear in the [section inventory](alchemy-section-coverage.csv). The 52 marked Review have [separate readback results](#archived-readback). The other three keys are specific to layouts missing from the original eight exports.

- Effects `FilVer` selects the filter version. It determines whether Conductor can edit the filter type.
- Effects `FilFat` remains a saved setting. The fixed-phase test showed no audible change.
- Source `StRRPos` belongs to round-robin group ordering. Change the group mapping as a unit.

A native key can describe a file, an empty slot or part of a group. Use the current patch’s advertised choices and ranges to decide which parameters can be edited.

## Import modes on the Mac mini

In the Alchemy Controls view on Logic Pro 13.0.1, the **Import Mode** menu contained five items. Use these values with `import_alchemy_audio`. Choose a source from `a` through `d` and get fresh state between imports.

| Logic menu item | MCP mode |
| --- | --- |
| Additive | `additive` |
| Spectral | `spectral` |
| Add+Spec | `additive_spectral` |
| Granular | `granular` |
| Sampler | `sampler` |

For Additive, Spectral and Add+Spec, use one WAV per source. Pass a Boolean for `formant_analysis` to choose explicitly. Omitting it requires the existing preference to be on.

For Granular and Sampler, use either `path` for one WAV or `zones` for a map. Omit `formant_analysis`.

[Analysis instructions](alchemy.md#analyze-audio) cover layering and the files to keep.

### If the import stops

**Read the result before trying another import.** If `write_attempted` is true, reconnect and inspect the sound and samples. In one test the input file’s metadata changed during the request. Conductor returned `sample_changed` with retry disabled. A fresh read and independent Logic export showed the requested Add+Spec sound was already present.

We also found that the Accessibility press could return `cannotComplete` (−25204) while the menu was open. Conductor now requires that popup to be attached to the verified row immediately after an uncertain press. It checks the same menu again before selecting the item. It never repeats the press.

A separate project with stable input returned verified success. Both projects retained the expected 978 settings and four routes after reopening and reconnecting. Each pair of eight-second solo bounces peaked at 130 Hz and measured −19.4869 and −19.4902 dBFS RMS. The audio passed the comparison limits with different samples. The fresh analysis file differed from the packaged original, so their equivalence remains unverified.

The editor kept its frame during each call. Logic opened the editor 20 points farther right and down on the next project open. The checks establish layout preservation within the operation only.
