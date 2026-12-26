# Alchemy checks for Conductor 1.19

**Save a separate project copy before testing.** Logic Pro 13.0.1 has quit unexpectedly while opening a project or editor and while reading Controls. This has also happened when opening projects outside Conductor. The cause remains unresolved.

## If Logic quits

1. Reopen the saved copy in Logic. Check which project and track are active.
2. Reconnect and obtain fresh project, track and instrument references. Read the patch again.
3. Compare the sound and settings with the last saved state before deciding whether to repeat an edit. Conductor cannot recover unsaved changes.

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

The 1.19 candidate distinguishes a saved reference from a choice you can write. For example, in **Chrysalis**, `source.a.additive.waveform` reads as `Pattern 06.raw`. Its entry in `read_only_asset_references` points to the LFO library. That file exists on the Mac mini. Its presence does not establish that the additive oscillator can use it.

Two other saved values appeared in the installed library. **Light Glider** uses `Doubles.csv` for additive pan on source A. **Abstracted Possibilities** stores `Fmt htness` for additive amplitude on source B. Neither matched a file in the corresponding Alchemy resource folder. Leave these settings unchanged to preserve the saved references.

For other unknown assets, Conductor returns `unverified_sha256_` followed by a digest of the saved reference. Compare this value after reopening to check whether the reference changed. It identifies the text in the patch. It cannot verify the file contents.

## Large Controls tables

On the Mac mini, the candidate checks that the requested row is still visible before reading its cells. Start with the visible page. Request a specific row only when needed. A partial page does not describe the entire instrument.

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
