# Alchemy sound design

Start with a short MIDI phrase on a disposable software instrument track. This guide covers the English desktop Logic Pro 13.0.1 profile, build 7801.111.1, on macOS 27.2.1. Native editing uses Alchemy’s version 166 patch format. [Apple’s source overview](https://support.apple.com/guide/logicpro/source-elements-overview-lgsid3c9346a/mac) explains the synthesis elements on sources A–D.
[Conductor 1.19 checks](alchemy-119.md) · [Factory recall in 1.20](alchemy-factory.md) · [Earlier qualification](alchemy-qualification.md)


## Read the selected sound

**Before opening an existing sound**, check the [factory preset index](alchemy-factory.md). If its state is marked **Changed**, work on a project copy. Opening Alchemy after reopening the project can clear a stored loop crossfade, even without an edit or export. [See the editor check](alchemy-qualification.md#opening-the-editor).

**A read can trigger a save prompt.** Conductor asks Logic to export a copy of the patch for verification. Logic can mark the project as modified even when the request ends in a refusal. [Check what changed](alchemy-119.md#when-a-read-marks-the-project-as-modified) before saving or discarding changes.

1. Save the project. Load **Alchemy** on one uniquely named track such as **Glass Lead**. The exact track name `Alchemy` is ambiguous. Select only that track and show its Inspector.
2. Stop playback and recording. Keep Logic in front. Close other editors, menus and dialogs. If the Alchemy editor is already open, turn off **Link**.
3. Call `logic_project.inspect_session` with `scope` set to `whole_project` and `domains` set to `["tracks"]`. Use the current `project_ref` and pass the selected row’s `track_ref` as `target_ref`.

Send the following requests to `logic_plugins`. Replace each placeholder with the value from your session.

```json
{
  "command": "get_alchemy_state",
  "params": {
    "project_ref": "<current project_ref>",
    "target_ref": "<selected track_ref>",
    "open_editor": true
  }
}
```

This opens the editor if needed and leaves it visible. Conductor uses Logic’s **Save A Copy As** to read a fresh patch. Let the file panels finish. Check `preset`, `initialized`, `parameters`, `units` and `choices` before editing.

**Check spectral noise gain.** `read_only_spectral_noise_gain` returns the four saved flags by source. For example, Old Dreams returned `{"a":"1","b":"1","c":"1","d":"0"}`. Compare all four after reopening. An empty object means the layout could not be verified. These values are read-only.

**Compare legacy settings.** After reopening, compare `read_only_compatibility` with the original response. Each native key maps to an array of strings. For example, `"LegLfRGS": ["0", "1"]` gives the first and second LFO values in order. Source arrays run from A to D. An empty object means Conductor could not verify the layout. Leave these [playback settings](alchemy-qualification.md#playback-compatibility) out of edits.

**Check the saved MIDI settings.** After loading a sound, read `read_only_midi_extensions`. It reports the eight values in Logic’s current Alchemy export as strings. The installed preset can contain different values. For example, Robotic Groove stored `MidiMonoMode = 0` and Logic exported `1` both before and after reopening.

| Native keys | What to compare |
| --- | --- |
| `MidiMonoMode`, `MidiMonoPitchbendRange` | Saved mono mode and bend range |
| `MIDICtrlA`, `MIDICtrlB`, `MIDICtrlC`, `MIDICtrlD` | Saved controller numbers |
| `MIDICtrlBipolar`, `HasMidiCC74AutoAssignment` | Saved controller flags |

An empty object means the export lacked a complete, unambiguous set of eight numeric rows. The eight raw keys are read-only. They do not identify a connected controller or establish how Logic will respond to live MIDI.

**Edit controller polarity.** When `midi.controller_bipolar` appears in `parameters`, use `"changes": {"midi.controller_bipolar": false}` or set it to `true`. Read back `MIDICtrlBipolar` as `"0"` or `"1"` in `read_only_midi_extensions`. Integer inputs are refused. This setting does not reassign the four controllers. In the [recorded wheel test](alchemy-wheel.md), CC1 moved source A pan through macro 1 identically with either setting.

**Recall a user preset.** Compare the four controller numbers, CC74 auto-assignment, mono mode and bend range with the receiving instance. A mismatch or incomplete MIDI block returns `midi_configuration_mismatch` before loading. Use a compatible instance and fresh references. The project and the preset file retain their existing settings after a refusal.

**Compare saved settings.** Use `read_only_saved_settings` to compare 46 numeric values as saved, including the four source tempo rows and legacy quality settings. For example, compare `A-SSTempo` as a string so that you keep its decimal precision. `GuiMode` does not identify the open editor tab. For `DataLoc`, `PrsetLoc` and `UserData`, the response shows only `empty` or `present`. Matching presence cannot prove that the contents match.

These 49 entries are read-only. An empty object means at least one required row was missing, duplicated or malformed. See the [native field inventory](alchemy-qualification.md#native-section-inventory) for the full list.

**Source timing rows in 1.18.** Read the current `parameters` before editing. For an enabled source, `source.a.end` addresses the saved `A-End` value. With the granular element enabled and a sample loaded, `source.a.granular.GrTDel` and `source.a.granular.GrTInt` address `A-GrTDel` and `A-GrTInt`. Replace `a` with `b`, `c` or `d` for the other sources. These are normalized numbers from 0 to 1 with up to four decimal places. The raw extension names remain read-only. Conductor requires all twelve rows, the extra loop and tempo flag and the modern start/end format.

**Saved source tempo.** If `source.a.SSTempo` appears in `parameters`, send a number from 0 to 1 with up to eight decimal places. For example, `"changes": {"source.a.SSTempo": 0.5}` should return `"A-SSTempo": "0.50000000"` in `read_only_saved_settings`. The same rule applies to B–D. The source must be enabled. Conductor checks all four tempo rows and the twelve timing rows before exposing these bindings. In [isolated tests on A–D](alchemy-qualification.md#source-timing-rows), setting this value to 0.5 slowed the rise in pitch of a synchronized granular sweep compared with 0. Each edited bounce repeated exactly after reopening. The oscillator renders had identical PCM samples. These values have no verified conversion to BPM.

**Playback limits.** These writes verify the saved values. Changing `source.a.end` did not shorten the sampler notes in the [Mac mini test](alchemy-qualification.md#source-timing-rows). Do not use it to trim a WAV or infer a duration. The granular names preserve the native spelling because their units have not been established.

**Compare the performance bank.** Check `read_only_performance` after reopening. It reports `PerNum`, `PerCur`, `PerOctav`, `PerModWl` and `PerTime` as saved strings. Keep the decimal places when comparing values. An empty object means the header could not be verified. Leave these five raw names out of edits. On the initialized patch, moving `performance.x` and `performance.y` together from (0, 1) to (1, 0) changes `PerCur` from 0 to 7. Other moves still require exact readback. If verification fails, read the current state before making another edit.

**Edit the saved performance time.** When `parameters` includes `performance.time`, use a normalized value from 0 to 1 with up to three decimal places. For example, `"changes": {"performance.time": 0.5}` sets `PerTime` to `0.500`. Read the saved value back in `read_only_performance`. No conversion to seconds has been verified. On the initialized test sound, the change left the bounced audio identical.

**Performance octave.** Logic reset `PerOctav = 1` to zero when loading a user preset. Conductor refuses nonzero or ambiguous octave rows before loading that preset. A refusal leaves the original file intact.

**Assign the modulation wheel.** If `choices` includes `performance.mod_wheel_target`, send the listed native value. The menu skips 16. For example, the following `changes` assign MIDI CC1 to macro 1 and route that macro to source A pan on an initialized patch.

```json
{
  "performance.mod_wheel_target": 0,
  "routes": [
    {
      "action": "add",
      "source": "macro.1",
      "destination": "source.a.pan",
      "depth": 1
    }
  ]
}
```

**Choose a wheel source.** Targets 0–7 drive `macro.1` through `macro.8`. Targets 8–15 drive `native.6.8` through `native.6.15`. For example, to route target 8 in the request above, change the index to `8` and the source to `"native.6.8"`. Use only sources in `route_sources`. These IDs describe the MIDI response. Setting the first XY pad to maximum did not reproduce the wheel movement.

To change only the wheel assignment, omit `routes`. Check the chosen source already has a destination.

**Native value 17.** In the Wheel Probe project, switching from 0 to 17 left macro 1 at its saved setting during the CC1 pulses. The result does not establish the menu label or an inverted response.

**Replace a saved assignment.** If the current value is 18, 19, 21 or 23–27, you can select a value in `choices`. Conductor cannot write those eight original values back. Save a copy first if you need to restore one. For an unrecognized value, the setter stays unavailable.

**Europa X-12.** Changing 26 to 0 preserved the setting, but the reopened bounce was 1.002 dB quieter. Check the audio before relying on that edit. See the [wheel checks](alchemy-qualification.md#playback-compatibility).

**Read-only zone keys.** Check `read_only_zone_values` before changing a sample map. Water Shredder and Echo Back Bass use an upper key of 139. Tools Of Construction has a root key of −1. Leave these values out of edits. You can still change the zone’s pan without moving the key. Imported samples require keys from 0 to 127.

**Check for paired values.** `read_only_pairs` reports both numbers from the native row. The original control names remain unavailable for scalar edits and modulation. On Crypt Crawlers, for example, `source.c.pan` starts at `[0.5, 0.01]`.

**Edit the first value on Crypt Crawlers.** When `parameters` lists both controls below, send this change to `edit_alchemy_patch` with the current references and snapshot. Each value accepts 0 to 1 with up to four decimal places. Keep granular source C enabled.

```json
{"changes": {"source.c.level.primary": 0.55, "source.c.pan.primary": 0.25}}
```

Read back `source.c.level` and `source.c.pan` in `read_only_pairs`. Expect `[0.55, 0.01]` and `[0.25, 0.01]`. The second number stays fixed. Neither primary control accepts modulation. See the [native checks](alchemy-qualification.md#factory-readback).

**Source A pairs.** Send only a returned `.primary` name. Check the original name in `read_only_pairs` after the edit.

| Sound | Editable name | Tested change | Fixed second value |
| --- | --- | --- | --- |
| Atlantean Bells | `source.a.granular.density.primary` | 0.645 → 0.25 | 0.5 |
| At The Ruins | `source.a.stretch.primary` | 0.06 → 0.45 | 0.08 |
| Kaleidoscope Skies, nonlegacy copy only | `source.a.pan.primary` | 0.5 → 0.25 | 0.032 |

Stretch persisted in the original sampler mode (`source.a.granular.mode` equal to `"1"`) with no change in the rendered sound. In granular mode (`"0"`) it changed playback. Switching mode changes the sound in its own right.

**Kaleidoscope Skies limitation.** Leave the factory layout unchanged. The pan edit is unavailable while the legacy playback flag `LegSpVol` is set. Logic cleared that flag during two separate source isolation edits. Conductor reported a mismatch both times. Other edits can still encounter this mismatch. Stop and read fresh state if that happens. The pan comparison used a separate test copy where the flag was already zero.

**Low-band EQ width on Mystic Stringed Pluck.** The factory load was blocked in 1.19 and passed in 1.20. On an existing copy, Conductor 1.19 can edit `effects.1.1.type_12.Eq3LoBw.primary` when listed. The second value stays at 0.0033. [Check the EQ width on an existing copy](alchemy-119.md#mystic-stringed-pluck-eq-width).

**Filter cutoff on Ashes Of Time.** The factory patch has filter 2 switched off. In Conductor 1.19, use `filter.2.cutoff.primary` when listed. Changing the cutoff leaves the filter switch and routing alone. [Check the cutoff with filter 2 enabled](alchemy-119.md#ashes-of-time-cutoff).

**Filter drive on Aquatic Resonator.** In Conductor 1.19, use `filter.1.drive.primary` when it appears in `parameters`. Start with a small change. Raising drive from 0.035 to 0.85 made the test notes about 12 dB louder. The second value stays at 0.075. [Check the drive edit and reset](alchemy-119.md#aquatic-resonator-drive).

**Check the plug-in window.** Compare `editor_layout_before` and `editor_layout` for the window position (`x`, `y`), size (`width`, `height`) and Logic view (`editor` or `controls`). The graphical editor also reports `zoom_percent`. The final measurement is taken before an optional close. If either measurement is missing or the frame or view changed, `editor_layout_preserved` is false. These measurements describe Logic’s outer window during one call. [Reopening a project can move the window](alchemy-qualification.md#editor-at-the-display-edge). In Conductor 1.19, [read the tab](alchemy-119.md#reading-the-alchemy-tab) from the paired native exports. Compare `editor_layout_before.tab` and `editor_layout.tab`. A missing tab gives no evidence of which tab is active.

**With several Alchemy windows open**, `editor_layout_preserved` describes the selected editor. For `ui_restored: true`, Conductor also checks each other editor’s position, size and view, including zoom. If those measurements change or cannot be verified, it reports `ui_restored: false` and leaves the other windows in place. Check the windows before continuing. [See the two-editor checks](alchemy-119.md#checking-a-second-editor).

**If an edit returns `native_setting_mismatch`**, the edit may already have taken effect. Leave the editors in place. Read the selected track again with `get_alchemy_state` and compare the requested value, other settings and routes before deciding what to do. Never automatically repeat the edit. [See the two-display recovery](alchemy-119.md#recovering-an-edit-across-two-displays).

**Check focus separately.** A retained editor can keep its position and size while Logic returns keyboard focus to Tracks. Conductor checks that the focused window belongs to the project, the selected editor or a verified peer before bringing the selected editor forward. It verifies the resulting focus before using the editor. When a read starts in the editor and finishes on Tracks, `editor_layout_preserved` can be true while `ui_restored` is false. When a read starts and ends on Tracks, a temporary focus change alone does not count as lost focus.

**After a refused request**, check `ui_restored` before continuing. For an editor that was already open, Conductor checks the target and measures the [window again](alchemy-qualification.md#restoration-after-a-refused-read). If it moved, changed view or could no longer be verified, inspect the window and read fresh state. Conductor does not move the window back automatically.

**If Open is unconfirmed.** When you see `editor_open_unconfirmed`, check Logic for a dialog or a newly opened editor. Leave the plug-in preference unchanged. If the correct editor is already open, request fresh state without `open_editor`. Conductor [checks the Open action](alchemy-qualification.md#opening-and-closing-the-editor) before taking responsibility for a window.

### Read the Controls view

Add `"include_controls": true` to `get_alchemy_state` to inspect the current page without scrolling. Conductor temporarily switches to Controls when needed and restores the editor zoom. Each entry in `controls_view` has a zero-based row number and the elements Logic exposes, including labels and values.

**Inspect an offscreen row.** Use `"controls_row": 203` to request the page containing row 203. This option implies `include_controls` and conflicts with an explicit `false`. Conductor reveals one page, checks that the row is visible and restores the previous position. The row must exist in this patch. A `controls_range` refusal means the requested index was outside the current table. If restoration is unconfirmed, check the editor before continuing.

Both requests return at most 64 visible rows. Check `controls_total`, `controls_scope` (`visible_rows`) and `controls_complete` for coverage. Compare labels and patch identity across reads because enabling a source or engine can renumber rows. Never use a row number as a write target. The native patch parameter read is independent of the visible page.

**Use the latest response for every write.** Copy its `instrument_ref` and pass its `snapshot_hash` as `expected_snapshot`. Each successful state read or write replaces the previous binding. If the editor closed, [read fresh state](#finish-and-check-the-result) before another write. Read again after manual edits, switching tracks, reopening the project or reconnecting.

## Shape the sound

To start over, call `initialize_alchemy` with the four binding fields shown below and `confirmed` set to `true` in place of `changes`. **This replaces the current sound.** Save a patch first if you want to keep it. Wait for `initialized` to be `true` and refresh the references.

Try a square wave, a lower cutoff and a short attack on the initialized patch.

```json
{
  "command": "edit_alchemy_patch",
  "params": {
    "project_ref": "<current project_ref>",
    "target_ref": "<selected track_ref>",
    "instrument_ref": "<latest instrument_ref>",
    "expected_snapshot": "<latest snapshot_hash>",
    "changes": {
      "source.a.waveform": "square",
      "filter.1.enabled": true,
      "filter.1.cutoff": 0.42,
      "envelope.1.attack": 0.02
    }
  }
}
```

Use the returned parameter IDs. The source letters are lowercase `a`, `b`, `c` and `d`. You can enable a source or filter and edit it in the same request. Send 1–128 keys in `changes`.

- **Oscillator.** `source.a.waveform` accepts a waveform ID from its own `choices` list such as `saw`, `sine` or `Complex/Harmonic Edge` when the source and oscillator are enabled.
- **Filter, envelope and LFO.** `filter.1.cutoff`, `envelope.1.release` and `lfo.1.rate` use normalized values from 0 to 1. For example, a cutoff of 0.42 represents a position on the control.
- **Morph and performance.** `morph.x` and `morph.y` set source position. `performance.macro.1` changes the current macro. `performance.snapshot.2.macro.1` changes that macro in the second transform snapshot. Read a fresh state before reusing values from earlier 1.18 development builds. Those builds treated the first saved snapshot as live.
- **Sample controls.** Read the active source after importing. Try `source.a.granular.size` or `source.a.additive.partials` on the corresponding engine.
- **Effects.** Use the returned ID for an occupied slot. The bank, slot and effect type are part of the ID. Read again if the effect changes.
- **Arpeggiator and sequencer.** Edit the complete array returned for a pattern or step row. Keep the same length unless you [resize the pattern](#change-the-number-of-steps). Use booleans for ties and numbers from 0 to 1 with up to three decimal places for the other rows.
- **Sample mapping.** Use the returned zone number, for example `source.a.zone.1.low_key` and `source.a.zone.1.high_key`. Key and velocity bounds are integers from 0 to 127. Set both together when moving a range.

Check `choices` for the exact JSON type. For example, `morph.mode` takes a string such as `"3"`. Use booleans for switches. Read `normalized_decimal_places` for each scalar and allow four decimal places for route depths. Conductor refuses extra precision.

**Preserve unverified shapes and waveforms.** In Conductor 1.19, check `read_only_asset_references` before replacing a sound. If the parameter appears there, keep the original patch. You can select a supported replacement from `choices`, but Conductor cannot write the old reference back. [See the saved asset examples](alchemy-119.md#saved-shapes-and-waveforms).

For arpeggiator pattern selection, use one of the 16 normalized values in `choices` for the bank. For instance, `{"arp.source": 4, "arp.d.pattern": 0.2}` selects source D and its fourth pattern. Logic rounds intermediate positions when it loads the active bank. Conductor rejects those values before writing. If an older patch has an intermediate position on an inactive bank, supply a valid pattern in the same edit when selecting that bank.

For example, this `changes` object edits four existing steps. First check that the current sequencer has four steps.

```json
{
  "sequencer.1.steps.values": [1, 0.5, 0.75, 0.25],
  "sequencer.1.steps.ties": [false, true, false, false]
}
```

### Blend two sources

The `morph.ep_crossfade` switch changes how Alchemy blends sources as you move the morph point. Look for it in `get_alchemy_state`. Conductor exposes it when the native Morph section has one `EPXfade` switch. Use a JSON boolean.

To hear the difference, start with an initialized patch. Send this `changes` object to `edit_alchemy_patch`. Both oscillators start at a fixed phase. Source A plays on the left and B on the right.

```json
{
  "source.a.oscillator.phase": 0,
  "source.b.oscillator.phase": 0,
  "source.b.enabled": true,
  "source.a.pan": 0,
  "source.b.pan": 1,
  "source.a.level": 0.4,
  "source.b.level": 0.4,
  "morph.mode": "2",
  "morph.x": 0.5,
  "morph.y": 0.5
}
```

Use the fresh reference and snapshot for the next edit. Play the same notes with the switch off.

```json
{"morph.ep_crossfade": false}
```

On the reference patch the centre became 3.698 dB quieter on both channels. Set `morph.y` to 1 to blend along the A–B edge. With C and D disabled, the opposite edge can be silent. See [Apple’s morph controls](https://support.apple.com/guide/logicpro/morph-controls-lgsib359659f/mac) and the [Mac mini measurements](alchemy-qualification.md#morph-crossfade).

### Check filter drive

Read `filter_versions` and `parameters` in `get_alchemy_state`. Match each filter to its own version. For example, check `filter_versions["filter.1"]` alongside `parameters["filter.1.type"]`. The version is read-only. An omitted entry means the patch does not expose a recognized version for that filter.

This `changes` object sets drive on two enabled filters. The [drive checks](alchemy-effects-checks.md#filter-drive-checks) used version 0 on both filters, main type 1 and source type 11. Leave enough headroom before listening.

```json
{
  "filter.1.drive": 0.44,
  "source.a.filter.1.drive": 0.765
}
```

Both drives changed the sound on that patch. With version 0 and type 4 on both filters, drive changes produced identical audio. [Apple’s filter guide](https://support.apple.com/en-gb/guide/logicpro/lgsi377044f2/mac) explains that some designs have no Drive option. The numeric IDs above come from Logic exports. They do not identify the design by name.

### Filter Fat switches

Read `filter_fat_types` in `get_alchemy_state` before editing. Each entry lists the filter types that Conductor accepts for that switch on this patch. If main filter 1 and source A filter 1 are enabled and have compatible types, send this `changes` object to `edit_alchemy_patch`.

```json
{
  "filter.1.fat": true,
  "source.a.filter.1.fat": true
}
```

The two main filters and three filters per source have separate switches. Enable the source and filter first or in the same edit. The initialized type 0 cannot take Fat. When switching to an incompatible type, set Fat to `false` in the same edit.

**Audio effect unconfirmed.** Logic retained both switches after reopening. The switches produced identical audio in both tested filter versions, including tests with drive enabled on version 0 types 4 and 11. See the [filter checks](alchemy-effects-checks.md#filter-fat-checks).

### Check random grain timing and pan

If a granular patch sounds different on each bounce, check the enabled source in `get_alchemy_state`. In [Logic’s granular controls](https://support.apple.com/en-ca/guide/logicpro/lgsicdeaf0ce/mac), **RTime** varies where a grain starts in the sample. **RPan** varies its stereo position.

To test source A, keep a copy of the original patch and record both values. Use the same notes and bounce range for each comparison. In a disposable copy, send these `changes` to `edit_alchemy_patch`.

```json
{
  "source.a.granular.random_time": 0,
  "source.a.granular.random_pan": 0
}
```

Bounce twice, save, reopen and reconnect. Read back the edited settings and bounce again. Restore the two original values with a fresh snapshot and confirm the original `sound_fingerprint`. These controls change the sound. The [Mud Flats comparisons](alchemy-qualification.md#mud-flats-grain-controls) show why a repeatable edit cannot establish that the factory setting is repeatable.

### Change the number of steps

To shorten a 16-step sequencer to four steps, send this `changes` object. It replaces all four rows. Save a copy first if you want to keep the discarded steps.

```json
{
  "resize_steps": "sequencer.1.steps",
  "sequencer.1.steps.values": [1, 0.2, 0.7, 0.1],
  "sequencer.1.steps.ties": [false, false, false, false],
  "sequencer.1.steps.lengths": [1, 1, 1, 1],
  "sequencer.1.steps.swing": [0.5, 0.5, 0.5, 0.5]
}
```

For an [arpeggiator pattern](https://support.apple.com/en-ca/guide/logicpro/lgsi80dada26/mac), use a prefix returned in `parameters`, such as `arp.pattern.1`. Include all nine rows with that prefix. They are `ties`, `lengths`, `swing`, `amplitude`, `tune`, `pan`, `mod1`, `mod2` and `strum`. If no rows appear, insert a pattern first and read it back.

Use one target per request. All rows must have the same new length from 1 to 128. For an unchanged length, omit `resize_steps` and send just the rows you want to edit. Check the [resize results](alchemy-qualification.md#step-count-checks) for the lengths tested in Logic.

### Name and lock performance controls

Use `edit_alchemy_patch` with the following `changes` to name a macro, label one axis of an XY pad and rename a transform snapshot. Set `automatic_label` to `false` for a custom macro or axis name. The label and the current knob or pad position are separate fields.

```json
{
  "performance.macro.1.automatic_label": false,
  "performance.macro.1.label": "Weight",
  "performance.macro.1.locked": true,
  "performance.pad.2.y.automatic_label": false,
  "performance.pad.2.y.label": "Drive",
  "performance.snapshot.1.label": "Opening"
}
```

Append the field name to the control ID, as shown above.

- **Macros 1–8** use `performance.macro.1` through `performance.macro.8`. Each accepts `label`, `automatic_label` and `locked`.
- **XY pads 1 and 2** use the same fields on each axis. For example, use `performance.pad.1.x.label` for the first horizontal caption.
- **Performance envelope** controls accept `label` and `locked`. Replace `attack` in `performance.attack.label` with `decay`, `sustain` or `release` to address another stage.
- **Transform snapshots 1–8** use `performance.snapshot.1.label` through `performance.snapshot.8.label`.

Conductor accepts up to 26 ASCII letters, digits, internal spaces and the punctuation `# & ' + - . /`. Only XY labels accept an empty string. Use JSON booleans for the switches. Read the patch again after switching to automatic naming. See the [performance control checks](alchemy-qualification.md#performance-labels-and-locks) for the tested behavior.

### Choose which notes survive a chord

Conductor 1.18 lets you set polyphony, note priority, trigger mode and glide for the whole patch or separately for A–D. These settings determine what happens when notes overlap.

To make a monophonic bass that follows the lowest held note, pass this object as `changes` to `edit_alchemy_patch`. Start with an initialized patch.

```json
{
  "master.per_source_voices": true,
  "source.a.voices": 1,
  "source.a.priority": 2
}
```

| Priority | Note kept at one voice |
| --- | --- |
| 0 | Most recent |
| 1 | First held |
| 2 | Lowest pitch |
| 3 | Highest pitch |

**Build a split.** Keep A on the lowest note. Enable B, set `source.b.voices` to 1 and set `source.b.priority` to 3. Holding a chord now gives A the bottom note and B the top. You can enable B in the same request.

**Return to global settings.** Set `master.per_source_voices` to `false` and use `master.voices` and `master.priority`. Both global and source voice counts accept integers from 1 to 32. Stored source values remain readable. Changes must target the active voice mode and an enabled source. `source.a.oscillator.voices` controls oscillator unison separately.

Lowering the global limit can also reduce four saved compatibility counts in Logic. Raising it again leaves the reduced counts in place. Save a copy of the patch first if you need to preserve those values.

**Adjust glide.** Set `source.a.portamento` between 0 and 1. With `source.a.portamento_mode` set to 0, wider intervals take longer. With mode 1, the same glide time applies across intervals. The corresponding trigger setting is `source.a.play_mode`. Read `choices` for the available indices.

See the [voice priority and glide checks](alchemy-qualification.md#voice-priority-and-glide) for a repeatable chord test and Apple’s [master and voices guide](https://support.apple.com/guide/logicpro/lgsi1d9b7d23/mac) for the controls in Logic.

### Set the pitch bend range

In 1.18, read `master.per_source_voices` and the available ranges in `choices`. With global voices, this `changes` object raises the note by an octave at full upward bend and lowers it by five semitones at full downward bend.

```json
{
  "master.pitch_bend_linked": false,
  "master.pitch_bend_up": 12,
  "master.pitch_bend_down": -5
}
```

Use positive integers for up and negative integers for down. The measured magnitudes are 1, 2, 3, 5, 6, 12 and 24 semitones. These settings affect incoming pitch bend messages and leave the MIDI events unchanged.

**Give each source its own range.** Switching voice mode affects all four sources, including their stored play mode, polyphony and glide settings. To switch and give source A a linked octave in each direction, send this object as `changes` in `edit_alchemy_patch`.

```json
{
  "master.per_source_voices": true,
  "source.a.enabled": true,
  "source.a.pitch_bend_linked": true,
  "source.a.pitch_bend_up": 12,
  "source.a.pitch_bend_down": -12
}
```

Use `b`, `c` or `d` for the other sources. When linked, set both directions to equal magnitudes. To set unequal ranges, turn the link off in the same edit. Conductor checks the resulting voice mode and refuses edits to inactive banks or disabled sources.

After a refusal, read the patch again for a fresh instrument reference before correcting the request. Set `master.per_source_voices` to `false` to use the stored global ranges again. If a bank is missing, ambiguous or outside the measured choices, the mode switch is unavailable. See the [pitch bend checks](alchemy-qualification.md#pitch-bend).

### Match Logic’s control names

Use the IDs returned for the current patch. These labels appear in Logic’s **Controls** view.

| Logic label | Conductor ID |
| --- | --- |
| Morph Envelope X | `morph.time.x` |
| Morph Formant X | `morph.filter.x` |
| Noise Tune A | `source.a.noise.tune` |
| FX Send A | `source.a.filter_mix` |

Enable the noise source before changing its tuning. For example, use `{"source.a.noise.enabled": true, "source.a.noise.tune": 0.5625}` as the changes object. The normalized tuning value corresponds to 5625 on Logic’s 0–10000 slider scale. Check the returned `choices` for the available additive effect types in each slot.

### Change a source send

Read `source.a.send_destination` before editing. This integer selects a pair of [Send destinations in Logic](https://support.apple.com/en-ie/guide/logicpro/lgsi2cec5611/10.7/mac/11.0). The separate `filter_mix` control blends between the two endpoints. Use the letter of an enabled source, from `a` through `d`.

Find the selector in `source_send_destinations` in the state response. Its `left` and `right` fields give the destination IDs at `filter_mix` 0 and 1. The same table applies to each source. Only edit selectors listed under `parameters`.

| Selector | Left | Right |
| ---: | --- | --- |
| 0 | Filter 1 | Filter 2 |
| 1 | Filter 1 | Rack A |
| 2 | Filter 2 | Rack A |
| 3 | Filter 1 | Rack B |
| 4 | Filter 2 | Rack B |
| 5 | Filter 1 | Rack C |
| 6 | Filter 2 | Rack C |
| 7 | Filter 1 | Rack D |
| 8 | Filter 2 | Rack D |

For example, send A directly to rack A with these `changes` in `edit_alchemy_patch`.

```json
{
  "source.a.send_destination": 1,
  "source.a.filter_mix": 1
}
```

Save both original values to restore the sound. Rack A has the ID `effects.2` because Main occupies rack 1. The filter table below uses its own selector numbers. See the [source send checks](alchemy-source-sends.md#send-endpoints) for the audio measurements.

### Route a filter to an effects rack

Use `filter.1.effects_destination` or `filter.2.effects_destination` on an enabled main filter. Use the menu index for [Logic’s filter destination](https://support.apple.com/guide/logicpro/lgsi7131ceac/mac). The rack number in an effect ID starts at 1.

| To | Index | Rack | Mix into Main |
| --- | --- | --- | --- |
| Main | 0 | 1 | Direct |
| A | 1 | 2 | `effects.2.main_mix` |
| B | 2 | 3 | `effects.3.main_mix` |
| C | 3 | 4 | `effects.4.main_mix` |
| D | 4 | 5 | `effects.5.main_mix` |

For example, put a compressor on Main and send filter 1 through A. Use this `changes` object with `edit_alchemy_patch`.

```json
{
  "filter.1.effects_destination": 1,
  "filter.1.mix": 1,
  "effects.2.main_mix": 0
}
```

With rack A empty, listen to the bypassed signal. Then set `effects.2.main_mix` to 1 in a fresh edit to hear the compressor. Start with the volume low. The rack mix accepts 0 to 1 with up to four decimal places. It affects the rack, including any other signals sent there. The filter’s own `mix` controls how much reaches the effects section. See the [routing checks](alchemy-effects-checks.md#filter-routing-and-rack-mix).

### Insert an effect or pattern

Choose an ID from `effect_presets` or `pattern_presets`. This example fills an empty effect slot and an unused arpeggiator pattern. Racks, slots and patterns start at 1. Conductor refuses to overwrite an existing entry, even when bypassed.

```json
{
  "insert_effect": {"rack": 1, "slot": 1, "preset": "Compressor/Light Compression.vcp"},
  "insert_pattern": {"pattern": 1, "preset": "Arp/Bouncing.arp"}
}
```

### Change Phat on an existing effect

Look for `BEnhPhat` (Bass Enhancer) or `ComPhat` (legacy compressor) in `get_alchemy_state`. Copy the full key from the effect you want to change and check that its slot is enabled. On Thunder Line, these are the two settings in the `changes` object of `edit_alchemy_patch`. Send only the entries you want to change.

```json
{
  "effects.1.1.type_8.BEnhPhat": true,
  "effects.1.3.type_7.ComPhat": true
}
```

Use `false` to turn a switch off. These switches take Boolean values and cannot be modulation targets. The type 22 compressor uses a different layout. Logic retained both switches after reopening. Compressor Phat changed the audio. Bass Enhancer Phat produced identical samples in two controlled tests. See the [Phat switch checks](alchemy-effects-checks.md#phat-switches) for the measured results.

### Edit a three-point Waveshaper

Open a patch with [Waveshaper](https://support.apple.com/guide/logicpro/filter-effects-lgsi3cb6f574/mac) and call `get_alchemy_state`. Find `WSMix` in `parameters`. Use its rack and slot prefix for every change. Check that the slot is enabled and the mix is above zero.

For a three-point curve, copy the current `levels` array and change just the middle value. For example, with the effect on Main in slot 2 and endpoints at 0 and 1, send this `changes` object to `edit_alchemy_patch`.

```json
{
  "effects.1.2.type_23.levels": [
    0, 0.75, 1
  ]
}
```

- `positions` sets the three horizontal positions. Keep the first at 0 and the last at 1. Place the middle point strictly between them.
- `levels` sets the three heights from 0 to 1.
- `curves` takes three values from 0 to 1. Copy unchanged values from the current array.
- `WSPrRoll` and `WSPoRoll` set the pre-filter and post-filter shape from 0 to 1, with up to three decimal places.
- `WsBipolr` takes `true` for bipolar or `false` for unipolar.

Use up to eight decimal places for point values. Check the returned values after Logic rounds them to its native precision. These six controls accept direct changes only. If Conductor cannot identify one matching three-point curve, leave the curve untouched and check `read_only_effect_settings` for saved setup values. The [reopen and bounce checks](alchemy-effects-checks.md#waveshaper) also explain why the type 22 compressor setting `CoPBasMd` stays read-only.

### Edit Acoustic Reverb

Choose a patch that already uses [Acoustic Reverb](https://support.apple.com/en-ca/guide/logicpro/lgsi01e3bbbf/mac). In `get_alchemy_state`, look for `AcoMix` and copy its rack and slot prefix. Check that the effect is enabled and its mix is audible. The example below uses rack 1, slot 1.

Send these values in the `changes` object of `edit_alchemy_patch`.

```json
{
  "effects.1.1.type_11.AcoQual": 0.355,
  "effects.1.1.type_11.AcoVar": 0.045,
  "effects.1.1.type_11.AcoSize": 0.235
}
```

`AcoQual` sets processing quality, `AcoVar` changes the reverb colour and `AcoSize` sets the room size. Use numbers from 0 to 1 with up to three decimal places. Logic stores these as fixed settings, so they cannot be modulation destinations. Check the [reverb test results](alchemy-effects-checks.md#acoustic-reverb) before comparing bounces.

### Change a rack filter

Load **Swampy Lead** and call `get_alchemy_state`. Its filter sits in rack 1, slot 2. Find the slot in `rack_filter_settings` to read its saved type, version and Fat setting. To change the type, look for the same slot’s `FilType` key in `parameters`. Only keys listed there are editable.

For example, **Girls Choir 02** reports type 16 in rack 1, slot 3. This version 1 filter has no editable `FilType` key. On the Mac mini, Conductor refused the change before writing and the next read returned the same sound.

For a comparison, start with type 4. Send these values in the `changes` object of `edit_alchemy_patch` and play a few notes.

```json
{
  "effects.1.2.type_5.FilCut": 0.55,
  "effects.1.2.type_5.FilRes": 0.8
}
```

Use the latest instrument reference and snapshot to change just the type. Play the same notes again.

```json
{
  "effects.1.2.type_5.FilType": 21
}
```

Set `FilType` back to 4 to hear the first sound again. To restore the factory cutoff and resonance on Swampy Lead, set `FilCut` to 1 and `FilRes` to 0.

For version 0 rack filters, choose from [types 0, 1, 4, 10, 12, 13, 15, 17, 21, 28, 29, 33, 34 and 36](alchemy-effects-checks.md#rack-filter-types). The type takes an integer and cannot be modulated. The filter version and Fat setting stay untouched. Delay and source filters use separate type tables.

**Mac mini check.** With source C’s fixed-phase oscillator isolated and the other rack effects bypassed, switching from type 4 to 21 moved the dominant band from 70 to 390 Hz. Both settings produced identical audio before and after reopening. Returning to type 4 restored the original samples exactly. The experimental Fat switch changed the saved value but produced identical samples in all six renders, so Conductor leaves it unavailable.

### Edit a stereo delay

On an initialized patch, insert `Delay/Slapback.dly` in rack 1, slot 1 using the example above. Read the patch again. If you use a different slot, copy its exact parameter names from the result.

This example turns off tempo sync, enables mono and switches from the first filter to the second. It also sets filter 1’s type for the next time you enable it.

```json
{
  "effects.1.1.type_1.DelSync": false,
  "effects.1.1.type_1.DelMono": true,
  "effects.1.1.type_1.DelF1On": false,
  "effects.1.1.type_1.DelF2On": true,
  "effects.1.1.type_1.DelF1Typ": 12
}
```

Check `choices` separately for `DelF1Typ` and `DelF2Typ`. The available numbers depend on each filter’s version. For example, Slapback starts with filter 2 at 0. The eight setup controls take direct edits and cannot be modulation destinations. See the [delay checks](alchemy-effects-checks.md#delay-setup).

### Change the Delay filter sound

Use `DelF1Fat` and `DelF2Fat` on the Delay itself. These switches are separate from the source and main filter Fat switches. Conductor lists a switch only when it recognizes that filter’s version and type.

Leave headroom before switching Fat off. On Dirty Quantum Water Jug, switching both filters out of Fat mode raised the bounce level by about 14 dB and hit the 24-bit ceiling at the factory volume.

To hear each change, start with a fresh Slapback in rack 1, slot 1 on an initialized sound. Leave filter 1 enabled at its original type. Set up the two filters with this `changes` object.

```json
{
  "effects.1.1.type_1.DelF2On": true,
  "effects.1.1.type_1.DelF2Typ": 17,
  "effects.1.1.type_1.DelF1Cut": 0.65,
  "effects.1.1.type_1.DelF2Cut": 0.32,
  "effects.1.1.type_1.DelF1Res": 0.36,
  "effects.1.1.type_1.DelF2Res": 0.31,
  "effects.1.1.type_1.DelMix": 0.68
}
```

Play the same notes after each edit. Use the latest snapshot and instrument reference each time.

```json
{"effects.1.1.type_1.DelF1Fat": true}
```

```json
{"effects.1.1.type_1.DelF2Fat": true}
```

To undo just the two switches, set both to `false`. Use the filter numbers from your own patch if you try a different delay. See the [Mac mini comparison](alchemy-effects-checks.md#delay-filter-fat-switches).

### Modulation

For multi-stage envelopes and modulation maps, send the complete point array. Keep the same number of points in time order. Logic stores single-precision values. For example, a level of `0.45` reads back as `0.44999999`.

**Set a map grid.** Use `modulation_map.1.snap_x` and `modulation_map.1.snap_y` to set the horizontal and vertical grids independently. Read each axis’s `choices` first. The numbers are Logic indices and the two lists differ. The grid affects editing. To change an existing point, edit the point array itself.

```json
{
  "modulation_map.1.snap_x": 1,
  "modulation_map.1.snap_y": 34
}
```

**Move an envelope loop.** Read `mseg.1.times` to find the available points. The first point is 0 and the last is one less than the number of points. Set both endpoints together when moving the loop. The start can equal the end. A start beyond the end or a point outside this envelope is refused.

```json
{
  "mseg.1.loop_start": 0,
  "mseg.1.loop_end": 1
}
```

After a refused edit, run `get_alchemy_state` again. Use the new instrument reference and snapshot for the corrected edit.

See the [grid and loop checks](alchemy-qualification.md#map-grids-and-envelope-loops) for the verified settings and the unresolved audio comparisons.

For modulation, check `routes`, `route_sources` and `route_destinations` first. If the pair is available and absent, use this object as `changes`.

```json
{
  "routes": [
    {"action": "add", "source": "lfo.1", "destination": "filter.1.cutoff", "depth": 0.25}
  ]
}
```

Use `set` to adjust an existing depth. Copy the source and destination from the same row in `routes`. Some native IDs allow depth changes only on an existing route. Conductor preserves the modulation map and nested routes. Use `remove` without `depth` to delete a simple route. Each complete route path can appear once per request, with up to 32 route edits and six routes per destination. Ambiguous matches and removals that would discard nested modulation are refused.

**Edit a nested depth in Conductor 1.19.** In Alien Swarm, Macro 8 controls how much LFO 2 changes Filter 1 cutoff. It also controls a different LFO on Filter 2. To change only the first connection, find `lfo.2` on `filter.1.cutoff` in `routes` and confirm that its `depth_routes` contains `macro.8`. Send this object as `changes`.

```json
{
  "routes": [
    {
      "action": "set",
      "destination": "filter.1.cutoff",
      "via": ["lfo.2"],
      "source": "macro.8",
      "depth": 0.05
    }
  ]
}
```

Keep the original parameter as the destination. List the parent sources in `via`, starting at the parameter and ending just before the source you want to edit. By default, each name must match exactly one route at that level. An existing nested depth can be edited even if the destination does not accept new routes. The usual checks for active sources and effects still apply. Only `set` accepts `via`. Use one to seven parents and a depth from 0 to 1 with up to four decimal places.

**If the name is missing from `route_sources`,** check the existing path in `routes`. For example, Acoustic Cascades has `lfo.2` on `source.c.tune_fine`. Its `depth_routes` contains `native.5.3`. Copy that ID exactly to adjust the existing depth. You cannot add a new route with that ID.

This exception covers existing `native.5` IDs ending in 1, 3, 6, 7, 12, 13, 14 or 16 and existing `native.8` IDs ending in 0 through 6 on arpeggiator destinations. On the Mac mini, changing the Macro 3 depth under `native.5.6` on Alchemists Choir’s `morph.x` from 1 to 0.05 changed the audio. Reopening reproduced the edited audio exactly. Restoring 1 recovered the original audio exactly. This check covers that path only.

**Choose between repeated sources.** In C64 Multiplexer, `source.a.tune_coarse` has two `lfo.1` routes. Read `routes` in the current snapshot. The first has map 1. The second has map 2 and a `macro.7` child with map 3. To edit that child, send this object as `changes`.

```json
{
  "routes": [
    {
      "action": "set",
      "destination": "source.a.tune_coarse",
      "via": ["lfo.1"],
      "source": "macro.7",
      "occurrences": [2, 1],
      "depth": 0.05
    }
  ]
}
```

Count from 1 among rows with the same source on that destination. Here `[2, 1]` selects the second LFO 1 and the first Macro 7 inside it. Follow the order in `via`, then `source`. For the second LFO’s own depth, omit `via`, use `"source": "lfo.1"` and supply `"occurrences": [2]`.

Use `occurrences` only for `set` when a name repeats. If the path is ambiguous or the requested occurrence is missing, Conductor refuses the edit. Read the patch again and check the order before submitting a new change. After a successful edit, verify the selected depth and its neighbours in the returned routes.

**Missing modulators.** A saved route can refer to a module that the patch no longer contains. For example, Scrapyard Bass stores a route to the third LFO but contains only two. Conductor reports the stored ID `native.1.2` and leaves `lfo.3` out of `route_sources`. This route is read-only. Adding an LFO that would reconnect it is also refused.

**Choose a native source.** On the initialized patch, adding `native.5.0` to `source.a.pan` at depth `1` moved all eight test notes fully right. With `native.5.11`, the pan varied between notes and the pattern changed after reopening. Use the first route for a repeatable [Source A pan test](alchemy-qualification.md#two-native-sources-on-source-a-pan). These IDs identify saved routes. Their panel names remain unverified.

**Test a direct pan route.** On the initialized test sound with wheel assignment 17 and no other source A pan routes, use the following `changes` object.

```json
{
  "routes": [
    {"action": "add", "source": "native.5.5", "destination": "source.a.pan", "depth": 1}
  ]
}
```

This moved the sustained tone to the right in the [recorded controller test](alchemy-wheel.md). It did not follow the CC1 pulses. For a wheel-controlled pan, use the [macro 1 assignment](#read-the-selected-sound). To remove the direct route, use `"action": "remove"` with the same source and destination and omit `depth`.

### Route a sequencer or multi-stage envelope

Check existing routes to `master.pan` before changing the stereo image. A preset can modulate pan from more than one source. The [factory comparison](alchemy-qualification.md#master-pan-and-modulation) checks these routes separately from the arpeggiator’s pan steps.

To hear the first sequencer move the stereo image, check that `sequencer.1` appears in `route_sources` and `master.pan` appears in `route_destinations`. Start with a centered pan and a pattern containing different step values. Send this `changes` object once.

```json
{
  "routes": [
    {"action": "add", "source": "sequencer.1", "destination": "master.pan", "depth": 0.69}
  ]
}
```

To switch to a multi-stage envelope, check for `mseg.1` and replace the route in one edit.

```json
{
  "routes": [
    {"action": "remove", "source": "sequencer.1", "destination": "master.pan"},
    {"action": "add", "source": "mseg.1", "destination": "master.pan", "depth": 0.69}
  ]
}
```

Read the patch again before the next change. Only slots with a matching bank count and step or envelope data appear as available sources. The Mac mini test covered slot 1 of each bank.

### Add LFOs, envelopes and sequencers

Use `insert_modulators` inside `changes` to increase one or more banks to the specified total. An initialized patch starts with one active slot per bank. Each requested total must exceed the current count and can be at most 16. Conductor keeps existing modules and adds new ones with their native defaults.

Logic also saves a seven-step record outside the active sequencer bank. Conductor preserves it and exposes only the declared slots. If the count and layout disagree, sequencer editing is unavailable.

```json
{
  "insert_modulators": {"lfo": 16, "envelope": 16, "sequencer": 16},
  "lfo.16.rate": 0.3333,
  "lfo.16.phase": 0.2742,
  "envelope.16.attack": 0.3342,
  "envelope.16.sustain": 0.6321,
  "sequencer.16.attack": 0.2341,
  "sequencer.16.sustain": 0.3489,
  "routes": [
    {"action": "add", "source": "lfo.16", "destination": "master.pan", "depth": 0.735},
    {"action": "add", "source": "envelope.16", "destination": "master.tune_fine", "depth": 0.61}
  ]
}
```

Logic labels the sequencer’s sustain value **Hold** in Controls. Sequencer settings and steps are editable. Only use modulation sources listed in `route_sources` when adding routes. If the request times out, read fresh state before deciding which slots still need adding.

### Envelope follower

Start with an initialized patch. To create the first follower and route it to master amplitude, send this object as `changes` in `edit_alchemy_patch`. Gain, attack and release use normalized values from 0 to 1.

```json
{
  "routes": [
    {
      "action": "add",
      "source": "envelope_follower.1",
      "destination": "master.amplitude",
      "depth": 0.48
    }
  ],
  "envelope_follower.1.input": 7,
  "envelope_follower.1.gain": 0.5555,
  "envelope_follower.1.attack": 0.358,
  "envelope_follower.1.release": 0.4625
}
```

Check the four values in `parameters` and the new assignment in `routes`. For later edits, send only the parameters you want to change. Use `set` for an existing route’s depth. You can create up to 16 followers. Add them in consecutive order, starting at 1. A batch may contain several new routes. Each new follower needs its own route. To change just the last follower’s gain in a full bank, send `{"envelope_follower.16.gain": 0.6317}`.

Use the zero-based position in `envelope_follower_inputs` for `input`. The follower number itself starts at 1.

| Input | Signal |
| --- | --- |
| 0–3 | Source A, B, C or D |
| 4–5 | Filter 1 or 2 |
| 6 | Master PreFX |
| 7 | Master PostFX (default) |
| 8 | SideChain |

Choosing SideChain tells the follower to listen to the plug-in’s sidechain. It does not assign a track or bus to that input.

## Browse, save and recall

```json
{
  "command": "list_alchemy_presets",
  "params": {"query": "Pad", "limit": 10, "offset": 0}
}
```

Search by name, category or origin. Use `next_offset` for the next page. Select the `preset_id` for the exact name, origin and category you want. Check the [factory preset index](alchemy-factory.md) for native recall and audio results. Listing a sound does not guarantee that its installed revision can load.

**Read the test results before choosing a sound.** For a recognized factory or bundled file, the list shows the Mac mini results on Logic Pro 13.0.1. These are historical checks for that exact file. Loading still checks the current file and media.

- `editor_reopen_check` reports `matched`, `changed` or `pending`. A changed sound can require Controls view.
- `factory_audio_check` reports `solo_passed`, `mix_passed` or `retest_passed` for a passing Editor comparison. A mix can include other tracks. A retest passed after an earlier failure.
- `controls_exact` and `controls_passed` apply only to Controls view. Exact means identical audio samples. A passing comparison can still contain small differences.
- `failed` means the audio fell outside the [comparison limits](alchemy-factory.md). A patch can match on reopening and still fail this check. `not_rendered` and `pending` give no audio assurance.

**Check the view that was tested.** When reopening in Editor changed the sound, `controls_audio_check` reports the separate Controls result as `exact`, `passed` or `failed`. For example, The Sad Choir has `factory_audio_check` set to `not_rendered` because the Editor test stopped before bouncing. Its Controls test failed on level.

When measurements are available, `editor_audio_failures` or `controls_audio_failures` lists the failed checks as a comma-separated string. The codes are `rms` for level, `peak` for dominant frequency, `centroid` for spectral balance and `near_silent_output` for insufficient signal. For example, `peak,centroid` means both checks failed for Kaleidoscope Skies. See [how we checked the earlier recordings](alchemy-qualification.md#earlier-editor-recordings).

**Factory loading in 1.18.** Of 458 indexed settings, 381 passed in Editor and 16 require Controls. The remaining 61 are browse-only. The 56 with matching settings but failed audio comparisons return `factory_audio_unverified`. This includes **Analog Glide Lead** and **Glorious Sunrise**, which 1.17 could load. The other five lost a loop crossfade in Editor and failed the Controls audio check. See [remaining factory work](https://github.com/ion-cascade/conductor/issues/73).

**Check before initializing.** If `load_policy` is `browse_only`, leave the current sound in place and choose another preset. A changed or unreadable file at a known location returns `load_block_reason` set to `unverified_factory_revision` without the historical results. A [known crossfade loss](alchemy-qualification.md#factory-loop-crossfades) without a verified alternative returns `factory_crossfade_not_preserved`.

- **Controls view only.** When the list says `keep_controls_view_after_initialize`, use a project copy. Initialize Alchemy, then include `"keep_controls_view": true` in `load_alchemy_preset`. Leave this instance in **Controls** when saving and reopening. Switching back to **Editor** can clear the loop crossfade. Without the option Conductor refuses the load. [See the verified revisions](alchemy-controls-recall.md) and [Endless Strummer checks](alchemy-controls-recall.md#endless-strummer).
- **Factory sounds.** Start from a confirmed initialization. For `verified_revision_after_initialize`, Conductor checks the expected native snapshot. For `check_revision_and_media_after_initialize`, it checks the installed file and source media before loading, then compares the converted controls, sample order and media identities with Logic’s export. A changed revision or missing sample can prevent loading. Check the result before editing.
- **Bundled settings.** For [`#default` and `#init`](alchemy-reopened.md#bundled), choose the row with `origin` set to `bundled` and an empty category. Run `initialize_alchemy` and check for `Manual` before loading. English Logic shows **User Default** for `#default`, then **Default Preset** after reopening. For `#init` it shows **User Initialize** both times. The response keeps the file name in `loaded_preset.name` and the visible label in `preset`. Loading `#init` can leave the sound unchanged.
- **Before loading.** If Conductor reports `unverified_factory_slices`, it cannot establish the expected sample markers. If it reports `factory_crossfade_not_preserved`, Logic changed a loop crossfade on reopening that sound. This check also covers renamed native copies of the affected sounds. Both refusals stop before loading. Choose another preset.
- **If verification fails.** A `factory_readback_mismatch` can mean Logic already changed the sound. Read `get_alchemy_state` before taking another action. Avoid repeating the load. See the [morph preset checks](alchemy-qualification.md#morph-preset-markers) for an example.
- **Save your patch.** Send `save_alchemy_patch` with the four current binding fields and a new `name`, for example `Glass Lead 01`. Use 1–96 UTF-8 bytes with letters, numbers, spaces, hyphens, underscores or parentheses. Include a letter or number and omit leading or trailing spaces and the extension. Conductor creates a new `.acp` under `~/Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/` and reads it back. Existing files are protected.
- **Recall.** Send `load_alchemy_preset` with the current references for the destination instance and the `preset_id` from the listing or `saved_preset`. A user patch requires a compatible layout and matching [instance MIDI settings](#read-the-selected-sound). List again if the file changed. Saving a patch and saving the Logic project are separate actions.

## Import audio

Use an absolute path on the Mac under your own Music folder. Choose a local mono or stereo PCM file up to 32 MiB. Use integer PCM up to 24 bits or 32-bit float for exact readback. Avoid hidden folders, links and aliases. Replace the example path with your file.

```json
{
  "command": "import_alchemy_audio",
  "params": {
    "project_ref": "<current project_ref>",
    "target_ref": "<selected track_ref>",
    "instrument_ref": "<latest instrument_ref>",
    "expected_snapshot": "<latest snapshot_hash>",
    "source": "a",
    "mode": "granular",
    "path": "/Users/your-name/Music/Samples/Bell.wav"
  }
}
```

**Sampler and granular** accept WAV or AIFF. Set `mode` to `sampler` for sample playback or `granular` for grain controls. Use an empty, single whole-file zone. The import switches off the source’s oscillator, noise, additive and spectral engines. An existing managed analysis blocks this operation.

For a map, replace the single `path` with `zones`. Supply 2–128 distinct WAV files directly inside your Music folder, up to 32 MiB combined. Use lowercase `.wav` extensions. Ranges include both endpoints. Two zones can share a key only when their velocity ranges are disjoint.

```json
{
  "zones": [
    {"path": "/Users/your-name/Music/Low.wav", "key": 48, "low_key": 0, "high_key": 59, "low_velocity": 0, "high_velocity": 127},
    {"path": "/Users/your-name/Music/High.wav", "key": 72, "low_key": 60, "high_key": 127, "low_velocity": 0, "high_velocity": 127}
  ]
}
```

**If an input changes while Open is visible**, Conductor can return `alchemy_sample_changed` before submitting the load. Check `write_attempted` and `ui_restored`. Verify the original files and read the patch again before deciding whether to import. [See the missing sample test](alchemy-119.md#missing-sample-during-import).

**After saving a map**, reopen the project and read Alchemy again. When Logic copies the map into the project, Conductor checks each zone against the WAV in the project’s Alchemy Samples folder. A missing or changed copy stops verification even if Music contains a file with the same name.

**When loading a saved map**, use the current preset ID. Replacing the preset file can invalidate the previous ID even when its contents match. [Check recall across both zones](alchemy-119.md#recalling-a-two-zone-user-preset).

**128-key test on Logic Pro 13.0.1.** We assigned a different half-second WAV to each MIDI key on source A. In both sampler and granular mode, all 128 key and velocity ranges, decoded samples, 3,374 parameters and four routes matched after saving, reopening and reconnecting. Conductor rejected a 129th zone before writing.

We also saved each map as a user preset, reset Alchemy, loaded the saved preset and repeated the reopen check. All four sampler bounces were sample-identical at −29.304 dBFS RMS. The four granular bounces varied from −31.840 to −31.063 dBFS RMS. All six granular pairs passed the level, peak frequency and spectral centroid checks.

The four-bar audio check played eight notes on key 48 at velocity 80. It verified the expected 720 Hz tone on that key. The other 127 keys were checked by native readback only.

### Play a sample on release

Use this when you want one sound on key press and a different sound on key release. For example, a piano note can have a separate damper noise. [Apple’s group controls](https://support.apple.com/en-ae/guide/logicpro/lgsi2edd350a/mac) describe the two triggers.

Start with an active Sampler source and two populated zones. In this example zone 1 covers notes 44–51, zone 2 covers 52–60 and both respond to velocity 80. First read `get_alchemy_state` and save the current values for undo. Check for `source.a.group.1.trigger` and the two zone assignments. The group numbers in the parameter names start at **1**. Logic stores the zone’s `group_index` starting at **0**.

Send these `changes` to `edit_alchemy_patch`. The second zone moves to group 2 and extends down to note 44 so it can respond to the same note as the attack sample.

```json
{
  "split_group": "a",
  "source.a.group.1.name": "Attack",
  "source.a.group.1.fade_seconds": 0.1,
  "source.a.group.1.polyphony": 1,
  "source.a.group.2.name": "Release",
  "source.a.group.2.trigger": 2,
  "source.a.zone.2.group_index": 1,
  "source.a.zone.2.key": 48,
  "source.a.zone.2.low_key": 44
}
```

Play note 48 at velocity 80, hold it and listen as you let go. Notes that only fall inside the release zone have no attack. For the [Mac mini example](alchemy-qualification.md#sample-group-triggers), the first note lasts four seconds.

**Undo the example** with the latest instrument reference and snapshot. Merging moves all zones back to group 1 and removes group 2. Substitute your saved values if you started with a different map.

```json
{
  "merge_groups": "a",
  "source.a.group.1.name": "Group",
  "source.a.group.1.fade_seconds": 0,
  "source.a.group.1.polyphony": 0,
  "source.a.zone.2.key": 55,
  "source.a.zone.2.low_key": 52
}
```

Conductor supports up to four groups with an unconditional start rule. Use trigger 1 for attack and 2 for release. The available fade settings are 0 and 0.1 seconds. Polyphony 1 limits the group to one voice and 0 restores the original setting on this map. Assign at least one zone to each group. Each release zone needs an attack zone with overlapping key and velocity ranges. Turn off round robin before adding or merging groups. Other conditional start rules remain outside this editor.

### Alternate samples with round robin

Use this when repeated notes should cycle through different recordings. Start with two populated zones in a Sampler source. Check `get_alchemy_state` for `round_robin_orders`. An empty list for a source means rotation is off. If the source is missing, Conductor could not identify a supported group layout.

**Create the cycle.** In the same two-zone map used above, start from the original single group. This `changes` object gives both samples the same root and key range. Play note 48 at velocity 80 to hear the first sample, then the second, then the first again.

```json
{
  "split_group": "a",
  "source.a.zone.1.high_key": 60,
  "source.a.zone.2.low_key": 44,
  "source.a.zone.2.key": 48,
  "source.a.zone.2.group_index": 1,
  "round_robin": {"source": "a", "order": [1, 2]}
}
```

**Reverse playback.** Use the fresh reference and snapshot from the last edit. The order lists the group to play on each successive note. Group numbers start at 1. Use each exactly once. The zone assignment `group_index` starts at 0.

```json
{"round_robin": {"source": "a", "order": [2, 1]}}
```

**Play both layers.** Turn rotation off with an empty order. This keeps the groups, their samples and their ranges. Where the ranges overlap, both groups can sound together.

```json
{"round_robin": {"source": "a", "order": []}}
```

To undo the example, send `merge_groups` for source A and restore the original key ranges. Merging keeps group 1 and moves all zones into it.

**Larger maps.** You can change the order for two to four attack groups. A factory source with a single position can report `[1]` but cannot be reordered. With rotation off, each `split_group` adds one group. Assign it at least one zone in the same edit. Set every trigger to attack and make sure each group covers the keys and velocities you want to repeat. With four groups, `[4, 1, 2, 3]` starts with group 4 and wraps back to it on note five. See the [Mac mini playback checks](alchemy-qualification.md#round-robin-playback).

### Loop sample zones

To play a sample once, find the populated zone in `get_alchemy_state` and send this `changes` object to `edit_alchemy_patch`.

```json
{
  "source.a.zone.1.loop_mode": 0
}
```

If the zone already has Loop XFade enabled, keep mode 1 or 2. To switch an active sampler loop to one-shot playback, change both settings in the same edit.

```json
{
  "source.a.zone.1.loop_crossfade": false,
  "source.a.zone.1.loop_mode": 0
}
```

To keep the sample playing under a held note, try index `1`. Save the original index before editing so you can restore it. Hold the note past the end of the sample, then play a note in the next zone to check that it stayed the same.

The field uses native indices from 0 to 6. Changing the mode leaves the loop markers in place. The [sample loop checks](alchemy-qualification.md#sample-zone-loops) describe which indices sounded alike on the test map.

### Move a sample loop

Read the zone’s `loop_points_seconds` pair and keep it for undo. On a sampler zone with matching four-point warp and slice tables, set both times together. For example, to repeat the section from 0.5 to 1.125 seconds, send this `changes` object to `edit_alchemy_patch`.

```json
{
  "source.a.zone.1.loop_points_seconds": [0.5, 1.125]
}
```

The start must be positive and earlier than the end. Look up the same parameter ID in `loop_end_exclusive_seconds`. Keep the end below that value, which can be earlier than the end of the WAV. If the loop crossfade is active, allow room for it on both sides of the loop start. Conductor updates both tables together. It leaves sliced or warped tables with different timing untouched.

Use the latest snapshot for undo. Restore the original pair at full precision. See the [loop point checks](alchemy-qualification.md#sample-loop-points).

### Crossfade a sample loop

Use a populated zone with the Sampler element active and loop mode 1 or 2. [Apple’s waveform editor guide](https://support.apple.com/guide/logicpro/zone-waveform-editor-lgsie916f66a/mac) explains how Loop XFade blends the material before the loop start into the end of the loop.

For a 50 ms crossfade, send these changes together.

```json
{
  "source.a.zone.1.loop_crossfade": true,
  "source.a.zone.1.loop_crossfade_seconds": 0.05
}
```

Use positive seconds in whole milliseconds. The duration must fit both the audio before the loop start and the loop itself. Conductor requires four warp points with zero offsets. A legacy switch value other than 0 or 1 appears in `read_only_zone_values`. Leave that zone’s crossfade unchanged.

To turn the crossfade off, send only the switch set to `false`. The saved duration remains in the patch. See the [crossfade checks](alchemy-qualification.md#sample-loop-crossfades).

### Fade sample zones

Choose a populated sampler zone from `parameters`. Disable morphing for that source before testing the sound. [Apple’s zone inspector guide](https://support.apple.com/en-asia/guide/logicpro/lgsif61cff0d/10.7/mac/11.0) explains how morphing affects zone fades.

For example, on a two-zone map covering keys 44–51 and 52–60, send these `changes` to `edit_alchemy_patch` to soften the low end of the first zone and the high end of the second.

```json
{
  "source.a.zone.1.fade_left": 7,
  "source.a.zone.2.fade_right": 8
}
```

Use `fade_left` and `fade_right` for key widths in semitones. Use `fade_bottom` and `fade_top` for velocity widths in MIDI steps. Use whole numbers from 0 to 127. A fade width cannot exceed the difference between the corresponding high and low limits. Zero removes the fade. If shrinking the range, reduce the fade in the same edit.

Set `source.a.zone.1.fade_mode` to native index `0` or `1`. In our two-zone test, 0 attenuated both edge notes more than 1. Use the same MIDI when comparing modes. A note very close to the edge can become nearly silent.

See the [zone fade checks](alchemy-qualification.md#sample-zone-fades) for the measured levels on individual notes. The import rule against overlapping key and velocity ranges still applies.

### Analyze audio

**Additive and spectral** analysis uses one WAV per source. Open one unlinked Alchemy editor. You can stay in Controls or use the graphical editor. Run a confirmed initialization, then send `import_alchemy_audio` with `source` set to `a`, `b`, `c` or `d` and `mode` set to `additive` or `spectral`.

**Choose formant analysis.** For an additive, spectral or combined WAV import, include `"formant_analysis": false` to analyse without formants or `"formant_analysis": true` to enable them. Conductor checks the exported setting and restores the previous import preference. If you omit the option, Import Mode Formant must already be on. Omit it for sampler, granular and zone maps.

The [Mac mini checks](alchemy-qualification.md#importing-without-formant-analysis) cover a single WAV on A in each analysis mode and [two additive layers](alchemy-qualification.md#two-additive-layers-without-formants) on A and B. For two additive layers without formants, include `"formant_analysis": false` in both imports. When spectral readback reports `prior_analysis_equivalence: unverified`, preserve the original WAV, project and analysis files. The fresh export has its own identity.

### Layer two spectral sources

Start with an initialized patch. Use `import_alchemy_audio` twice with `mode` set to `spectral` and `formant_analysis` set to `false`. Import one WAV on A, then a different WAV on B. Use the new instrument reference and snapshot from A for the second import. Leave the first sound unchanged until both imports finish.

To hear A alone, send this `changes` object to `edit_alchemy_patch`.

```json
{
  "source.b.enabled": false
}
```

Leave at least one layer on. For an enabled, unmodulated source, use a separate edit for `source.a.spectral.level`, `source.a.spectral.high_pass` or `source.a.spectral.low_pass`. Use the latest snapshot for each edit. Restore B with `{"source.b.enabled": true}`.

With A and B both enabled, the six settings can go in a single `changes` object. This example lowers the two layers to different levels and narrows their frequency ranges.

```json
{
  "source.a.spectral.level": 0.6113,
  "source.a.spectral.high_pass": 0.0311,
  "source.a.spectral.low_pass": 0.9134,
  "source.b.spectral.level": 0.5637,
  "source.b.spectral.high_pass": 0.0532,
  "source.b.spectral.low_pass": 0.8561
}
```

**Use the sound in another project on this Mac**

1. Save and reopen the source project. Read the patch again and check that `spectral_analysis_by_source` lists A and B.
2. Call `save_alchemy_patch` with a new name. Check for `cross_project_pair: true`. Keep both original WAVs, the managed analyses and the preset’s macOS extended attributes.
3. Initialize Alchemy in the destination with the same MIDI mode. Use the current preset ID, instrument reference and snapshot for `load_alchemy_preset`. Check for `recall_method: portable_analysis_pair`.
4. Save and reopen the destination, reconnect and compare the sound. The [spectral pair checks](alchemy-qualification.md#two-spectral-sources) cover these six edits on A and B with formant analysis off.

### Edit additive sources

**Adjust one additive level.** With a single additive WAV on A and the editor showing Manual, send `{"source.a.additive.level": 0.5143}` as the only change in `edit_alchemy_patch`. Use one unlinked editor and an active source with no modulation on that level. Conductor checks the named slider and its prior value before writing. The [Mac mini comparison](alchemy-qualification.md#additive-level-without-a-reload) shows why this matters. Reloading a patch can change the analysis file.

**Isolate a single import on B, C or D.** When A still plays the initialized oscillator, send `{"source.a.enabled": false}` by itself. Check the other source is active, then use the new snapshot and reference to adjust that source’s level. For example, send `{"source.b.additive.level": 0.5143}`. To bring A back, set `source.a.enabled` to `true` in a separate edit.

**Shape the partials.** With one active additive import in Manual, you can adjust level, partial count and pitch variation together or separately. For the isolated D test, we sent two normalized slider positions in one `changes` object.

- Set `source.d.additive.partials` to `0.5760`.
- Set `source.d.additive.pitch_variation` to `0.1469`.

**Check the analysis after reopening.** Logic can re-encode a named additive analysis while the original remains in the project. If `additive_reencoded_sha256_by_source` appears, it lists the new export hashes by source. The patch still references the verified original. See the [isolated source checks](alchemy-qualification.md#isolating-an-additive-source) for what was compared. Use a fresh read before editing again.

**Layer additive sources.** Initialize once. Import a WAV into A with `mode` set to `additive`. Use the returned instrument reference and snapshot to import the second WAV into B with the same mode. Leave other patch settings unchanged until both imports finish. Conductor rejects an occupied source and verifies that adding B preserves A’s sample, analysis, settings and routing. Keep both WAVs and both analysis files. You can continue with C and D using the latest references after each import. The Mac mini tests covered A+B, then C and D in that order. Keep every original WAV and its managed analysis.

**Edit multiple additive layers.** In Manual, use a patch with one additive WAV per source and no other sample maps. You can send level, partial count and pitch variation together in one `changes` object. For example, set `source.a.additive.level` to `0.7311` and `source.c.additive.partials` to `0.5449`. Keep the target layers active and the sliders free of modulation. Conductor checks all requested names and prior values before moving the first slider.

If you receive `additive_slider_unavailable`, check for muted layers and modulation. If a request stops after writing starts, read the patch again before deciding which changes remain. See the [four-layer edit checks](alchemy-qualification.md#four-layer-edits).

**Hear one layer.** With the A+B patch active and the editor showing Manual, send `{"source.b.enabled": false}` as the only change in `edit_alchemy_patch`. Use the new reference and snapshot to switch B back on. Leave another additive source enabled. Restore both before saving the custom patch.

**Combined additive and spectral analysis.** Use `"mode": "additive_spectral"` for both engines on one source. Conductor selects Add+Spec in Logic’s Controls view. For one combined source you can turn off formant analysis. Save the custom patch before closing the project. Recall from an initialized instance uses the saved analysis setting.

### Two combined sources in 1.18

Use a disposable project while testing. Logic Pro 13.0.1 quit during an earlier attempt to rebuild two sources through the Controls table. The current paired recall uses Logic’s native Load command. Creating a pair still uses the Controls table.

**Create and save the pair.** Choose formant analysis separately for A and B.

1. Start from Initialize. Import a WAV on A with `"mode": "additive_spectral"`.
2. Use the returned reference and snapshot to import a second WAV on B with the same mode. To [mix the two settings](alchemy-qualification.md#mixed-formant-settings-on-two-combined-sources), pass `"formant_analysis": false` on A and `"formant_analysis": true` on B, or reverse them. To [disable formant analysis on both](alchemy-qualification.md#two-combined-sources-without-formants), pass `false` on each import.
3. Finish both imports before editing. Keep both original WAVs and their managed analyses. Save the Logic project.

A preset saved before reopening uses the same-project workflow below. For a different project, save a new preset after reopening.

**Move a variation to another project on the same Mac**

1. Reopen the source project. Read the instrument and confirm that `spectral_analysis_by_source` lists A and B.
2. Call `save_alchemy_patch` with a new name. Check for `cross_project_pair: true`. Conductor saves the original media references and records what Logic actually exported after reopening.
3. In the destination project, select an initialized Alchemy instrument with the same MIDI mode. Read its state and list the saved preset again. Moving a preset can change its ID even when its contents are unchanged. Load it using the current preset ID, instrument reference and snapshot.
4. Check for `recall_method: portable_analysis_pair`. Save and reopen the destination project, reconnect and compare a bounce.

Keep the original WAVs and managed analyses in place. The preset stores verification data in a macOS extended attribute. Copying through a service that drops attributes can remove this data. If that happens, return to the source project and save a new preset. The preset alone does not contain the samples.

**Recall a saved variation in the same project**

1. Reopen the project and read the instrument. Check that `spectral_analysis_by_source` lists both A and B. Each must have a packaged hash and a fresh export hash.
2. List the presets and locate the saved variation using the same original WAVs, analyses and MIDI settings. Save any project changes you want to keep.
3. Call `initialize_alchemy` on that instrument. This replaces its current sound. Keep the editor open.
4. Use the returned `instrument_ref` and `snapshot_hash` immediately with `load_alchemy_preset`. Pass the snapshot as `expected_snapshot`. An intervening read, editor close or reconnection can discard the reference.
5. Check for `recall_method: project_analysis_pair` and compare a bounce. Conductor checks each fresh analysis against its earlier export and each packaged analysis against its original. Logic can rewrite analysis data, so the two hashes can differ.

A preset saved before reopening lacks the cross-project evidence. If you receive `paired_analysis_reference_required`, reopen the saved project with the pair intact. Do not keep initializing the blank instance. If a connection drops during Load, read the current state before taking another action.

**Try an edited pair.** After importing both sources, pass these normalized values as `changes` in one `edit_alchemy_patch` request. Keep both layers enabled. Use the returned reference and snapshot to save the preset. The Mac test verified these four sliders after recall and again after reopening.

```json
{
  "source.a.spectral.level": 0.7222,
  "source.a.formant.analysis.shift": 0.5063,
  "source.b.spectral.level": 0.6850,
  "source.b.formant.analysis.shift": 0.5201
}
```

When you save after reopening, Conductor uses the verified original analyses for the preset. The newly exported analyses remain separate comparison data.

The Mac mini loaded the muted variation and the variation with formant synthesis on B in about 21 seconds each. These timings cover the Load call, including readback. Initialization and bouncing take additional time.

If a moved preset returns `unknown_or_changed_preset`, verify the intended file and list the presets again before using its current ID.

**Isolate a layer.** Send `{"source.a.enabled": false}` as the only change in `edit_alchemy_patch` to hear B. Use the latest reference and snapshot for each edit. Re-enable A before muting B. Conductor refuses to mute the last enabled analysis source or to change a muted source’s spectral sliders.

**Check the level after restoring both layers.** On a reopened A+B pair, Conductor applies supported edits by loading a copy of the patch with the original media. Switching A on through this path restored the reference level immediately and after reopening. An earlier switch through the Controls table produced a 4.419 dB jump. Keep a reference bounce for your own project. The response uses `verification_scope: native_patch_and_media` and `audio_verified: false`. A changed switch that enables a layer also returns `render_check: reopen_after_layer_enable` because the current setting cannot establish whether that layer was muted when Logic opened.

**Shape B while A is muted.** Start near the current shift value. On the test WAV, even a shift from 0.5000 to 0.5201 with a modest spectral level change lowered RMS by about 14 dB. These are normalized values. Listen at a consistent monitoring level and check the bounce before adjusting gain.

```json
{
  "source.b.spectral.level": 0.6850,
  "source.b.formant.analysis.shift": 0.5201
}
```

Check both entries in `spectral_analysis_by_source` after every edit of a reopened pair. The packaged and fresh hashes for each source should stay unchanged across the edit. Save your project before any confirmed initialization, which replaces the patch.

All three modes use the named source’s file picker. For B–D Conductor first enables the requested source. If you start with B–D, the initialized oscillator on A stays active. If the request returns `write_attempted: true` without verification, read the instrument again. The source may have turned on or the file may already have loaded.

Keep the original audio and the `.aaz` files in the patch folder’s `Analysis` subfolder. A patch file alone cannot restore those assets.

### Shape an additive sound

Read `get_alchemy_state` and look under `additive_effect_slots` for your source. In [Alchemy’s current additive engine](https://support.apple.com/guide/logicpro/additive-element-effects-lgsi0d66351f/mac), slot 1 controls amplitude, slot 2 controls pitch and slot 3 controls pan. The response lists complete slots on enabled additive sources when Logic exports `NewAdditiveEffects = 1`. An empty result means Conductor could not identify an active source with that layout.

For an initialized patch, turn off the oscillator and enable additive synthesis with this `changes` object in `edit_alchemy_patch`.

```json
{
  "source.a.oscillator.enabled": false,
  "source.a.additive.enabled": true,
  "source.a.additive.level": 0.55
}
```

Use the new snapshot and instrument reference for the next edit. On source A, check that `amplitude` has `enabled` set to true and `type` set to 2. Take the first entry in `parameter_ids` and set it to 0.33.

```json
{
  "source.a.additive.effect.1.parameter.1": 0.33
}
```

If a slot is off, use `type_id` and `enabled_id` to choose a nonzero type from `choices` and enable it in the same request. The four parameter IDs are in native order. Their functions depend on the selected type.

**Which control changes the sound?** Start with the effect slot. The separate `legacy_shape_id` points to a stored selector. Changing the three legacy selectors left the [test audio](alchemy-effects-checks.md#additive-effect-slots) unchanged.

### Edit two spectral effects

**Lower your monitoring level first.** On Octave Strums, the two Smear edits below raised the average level by about 23 dB. Try one slot at a time.

Load Octave Strums and read `get_alchemy_state`. Check that source A and its spectral engine are enabled. Look for `source.a.spectral.effect.1.type` in the response. The [two spectral effects](https://support.apple.com/en-euro/guide/logicpro/lgsi2e657b8f/mac) belong to this source, separately from the effects rack.

**Choose by name.** Send a `changes` object to `edit_alchemy_patch`. This example uses both slots.

```json
{
  "source.a.spectral.effect.1.type": "Bloom",
  "source.a.spectral.effect.2.type": "Blur"
}
```

Read `spectral_effect_types` for the exact names, numeric types and four default values in parameter order. Selecting an effect by name enables the slot and loads its defaults, even if you select the same name again. Include individual parameters in the same edit to override those defaults. Each named selection uses six of the 128 changes allowed per batch, including any overrides for that slot.

| Type | Name | Type | Name |
| ---: | --- | ---: | --- |
| 0 | None | 6 | Gate |
| 1 | Smear | 7 | Glide |
| 2 | Freq Shift | 8 | Metallize |
| 3 | Blur | 9 | Shimmer |
| 4 | Bloom | 10 | Shuffle |
| 5 | Cloud | 11 | Freq Stretch |

**Clear or bypass.** Set `type` to `"None"` to switch off the slot and reset the four values. To keep your settings, change only `enabled` to `false`. You can’t edit parameters in a disabled slot.

**Set values yourself.** A numeric type leaves the switch and four values alone unless you supply them. To try Smear from the original Octave Strums preset, send this edit for slot 1.

```json
{
  "source.a.spectral.effect.1.type": 1,
  "source.a.spectral.effect.1.enabled": true,
  "source.a.spectral.effect.1.parameter.1": 0.85,
  "source.a.spectral.effect.1.parameter.2": 0.32,
  "source.a.spectral.effect.1.parameter.3": 0.74,
  "source.a.spectral.effect.1.parameter.4": 0.26
}
```

Use the returned instrument reference and snapshot for slot 2.

```json
{
  "source.a.spectral.effect.2.type": 1,
  "source.a.spectral.effect.2.enabled": true,
  "source.a.spectral.effect.2.parameter.1": 0.65,
  "source.a.spectral.effect.2.parameter.2": 0.52,
  "source.a.spectral.effect.2.parameter.3": 0.38,
  "source.a.spectral.effect.2.parameter.4": 0.87
}
```

To hear slot 2 alone, send `{"source.a.spectral.effect.1.enabled": false}`. Bypassing a slot keeps its four settings. Enable the slot before changing them or enable it in the same edit.

The [Mac mini checks](alchemy-effects-checks.md#spectral-effect-slots) cover both menus on source A. Legacy three-slot layouts remain read-only. Keep the current analysis files and use the source IDs returned by your patch.

### Select additive and spectral shapes

Read `get_alchemy_state` and check the source’s `choices`. On Mystic Stringed Pluck, source A has both engines enabled. This example sets additive amplitude to Fifths, pan to Brightness, pitch to Dbl-Odds and spectral amplitude to Fmt 2. Send the following `changes` object to `edit_alchemy_patch`.

```json
{
  "source.a.additive.amplitude_shape": "Fifths",
  "source.a.additive.pan_shape": "Brightness",
  "source.a.additive.pitch_shape": "Dbl-Odds",
  "source.a.spectral.amplitude_shape": "Fmt 2"
}
```

Use the exact names returned for each control. A filename or path will fail. To clear a selector, use `Default` for additive or `Off` for spectral. If a legacy sound returns a value outside `choices`, leave that field out of the edit. The additive selectors require an enabled additive engine. The spectral selector also requires active spectral synthesis with analysis data. The [shape checks](alchemy-effects-checks.md#partial-shape-checks) cover a factory sound. Imported analyses have separate editing limits.

### Edit combined spectral and formant controls

After importing with `"mode": "additive_spectral"`, use the source that owns the analysis. Keep its editor open and unlinked. Use a separate `edit_alchemy_patch` request for these controls. This example shows the `changes` object for source A.

```json
{
  "source.a.spectral.level": 0.6151,
  "source.a.spectral.high_pass": 0.0812,
  "source.a.spectral.low_pass": 0.8643,
  "source.a.formant.analysis.shift": 0.5374,
  "source.a.formant.analysis.key_tracking": 0.7515,
  "source.a.formant.analysis.size": 0.4766,
  "source.a.formant.analysis.centre": 0.1047,
  "source.a.formant.analysis.smooth": 0.4318
}
```

Conductor finds the named sliders in Logic’s Controls view. It checks every starting value before writing, checks each slider immediately after writing and then compares a fresh patch export and sample digests. Logic applies the changes one at a time. If the connection drops or the editor loses focus, read the patch again and compare it with your requested values before deciding what to change.

### Enable formant synthesis

Use the letter of the source that owns the combined import. For B, send `{"source.b.formant.synthesis.enabled": true}` as the only change. Logic adds four sliders to its Controls view. Read back the switch and use the updated instrument reference and snapshot for the next request. For example, send this `changes` object.

```json
{
  "source.b.formant.synthesis.shift": 0.5062,
  "source.b.formant.synthesis.size": 0.4593,
  "source.b.formant.synthesis.centre": 0.1654,
  "source.b.formant.synthesis.select": 0.3175
}
```

Logic calls the last two sliders **Center** and **Vowel**. You can edit them together with the spectral and analysis sliders on the same source. Send the switch separately because Logic rebuilds the table when it changes. Keep synthesis enabled when saving edits to its sliders.

**Recall a combined patch.** Keep the original WAV and managed analysis. The simplest option is to call `save_alchemy_patch` before reopening the project. Initialize again, then pass its saved preset ID to `load_alchemy_preset`. Conductor rebuilds the sound on the original source and checks the full snapshot, source and analysis digests. For a combined import on B, C or D, you can save A’s VA phase and on/off setting too. Conductor verifies the import, restores the phase while A is active, then mutes A if requested. Each step requires a fresh native read. The two-edit recall took 154 seconds on the Mac mini. The source A example above took 108 seconds to recall. Other edits, additional zones and multiple analyses cannot be reconstructed by this operation.

**Hear B, C or D alone.** On a single combined import, send `{"source.a.enabled": false}` as the only change to `edit_alchemy_patch`. Use `true` to bring A back. Conductor changes the native switch in place and checks the full patch and media identities. The D-only test passed after reopening. Allow time for Logic to rebuild its Controls table. These two edits took about 50 seconds each on the test Mac.

**Repeat a layered bounce.** With A and its VA oscillator on, send `{"source.a.oscillator.phase": 0}` as the only change to `edit_alchemy_patch`. This sets a fixed start phase and changes the sound. Use `1` to restore the initialized [random phase](https://support.apple.com/guide/logicpro/va-element-controls-lgsi20945160/10.7/mac/11.0). Conductor leaves phase alone unless you ask. On the Mac mini the edit took 35 seconds. For reuse in another project, save a custom preset before reopening.

**Save a single spectral or combined source after reopening.** Logic can rewrite the analysis while keeping the original WAV outside the project. For a combined source a normal save then returns `combined_analysis_changed`. To save the current settings against the original analysis, follow these steps.

1. Read `get_alchemy_state`. Check that `packaged_analysis_sha256` matches the original import’s managed `.aaz` filename without the extension. Keep the WAV and that managed file.
2. Send `save_alchemy_patch` with a new name, the current references and snapshot, and `expected_packaged_analysis_sha256` set to the original 64 lowercase hex digits. A mismatch stops the save before writing a preset.
3. Check that `saved_analysis_origin` is `verified_packaged_original` and `saved_analysis_sha256` matches your request. Initialize and load the saved preset, then compare the bounce before relying on it.

The preset uses the original analysis and supported settings from the reopened instrument. Logic’s new export has its own `fresh_analysis_sha256`. Conductor keeps `prior_analysis_equivalence` at `unverified` because the two analyses can differ. This option requires a verified project companion for one Spectral or Additive + Spectral source. Keep the preset’s extended attributes when copying it. A single spectral preset uses them to verify the source before repeating the native analysis on an initialized instance. Paired imports use a separate recall path.

**Verified on Logic Pro 13.0.1.** We imported a WAV into source A in Spectral mode with formants on, saved and reopened the project, then reconnected. Supplying the fresh analysis hash in place of the original returned `packaged_analysis_mismatch` before writing. The correct hash allowed a custom save. A second project loaded the preset after initialization and reproduced the original analysis. Both projects retained all 978 parameters and four routes after reopening. The four isolated bounces passed all six comparisons. The two projects matched each other sample for sample at the same stage. Within each project the level moved from −31.9598 to −31.9579 dBFS RMS on reopen.

If an import reports `alchemy_sample_changed` after a write attempt, inspect the current state before taking further action. In one test the input’s file metadata changed during the import while its content hash stayed the same. Conductor could not verify that operation. A separate project with a stable input passed.

## Finish and check the result

Keep the same editor open between changes. On the final write, add `"close_editor": true` to `params`. This works with `initialize_alchemy`, `load_alchemy_preset`, `edit_alchemy_patch`, `import_alchemy_audio` and `save_alchemy_patch`. Conductor verifies the result before closing. For example, to save a new variation and close in one request, use a name you haven’t used before.

```json
{
  "command": "save_alchemy_patch",
  "params": {
    "project_ref": "<current project_ref>",
    "target_ref": "<selected track_ref>",
    "instrument_ref": "<latest instrument_ref>",
    "expected_snapshot": "<latest snapshot_hash>",
    "name": "Glass Lead 02",
    "close_editor": true
  }
}
```

If you have finished writing, use `get_alchemy_state` with the project and track references and `close_editor` set to `true`. Omit `open_editor`. Check that the result reports `verified: true` and `editor_closed: true` before bouncing. Closing retires the instrument reference.

Save and reopen the project, reconnect and reacquire the project and track references. [Read the selected sound](#read-the-selected-sound) again. Compare the controls, routes and sample identities. Bounce the same MIDI passage over the same range to hear the difference.

If a result reports State B, Logic may have applied the change. Inspect Logic and read fresh state before deciding what to do. For State C, correct the reported requirement and refresh the binding. After a [connection interruption](remote-bridge.md#check-or-reconnect), never resend the last write automatically.

If you see `logic_host_exited` during [session inspection or an Alchemy request](alchemy-qualification.md#detecting-a-host-exit), reopen the saved project. Get new project and track references, select the intended track and read Alchemy again. Check what survived before making another edit. See the [Mac mini recovery checks](alchemy-qualification.md#editor-crash-and-recovery).

### Source A pair measurements

The [source checker](../../Scripts/check-alchemy-paired-source.py) takes `granular.density`, `stretch` or `pan` and four groups of state JSON, independent ACP, render JSONL and WAV in baseline, edit, reopened edit and restore order. Each test isolated A with source morphing, random grain time and pan, and rack effects off. Each preserved all other values, media and routes. All four reopened edits and restores matched their respective PCM exactly.

Atlantean Bells density 0.645 → 0.25 raised both channels by 3.73 dB (1,047 parameters, 27 routes). At The Ruins stretch 0.06 → 0.45 produced unchanged sampler PCM and raised granular playback by 3.44 and 4.30 dB (1,170 parameters, 34 routes). Only the mode differed between the two starting copies.

Kaleidoscope Skies pan 0.5 → 0.25 gave 6.97 dB more on the left (1,233 parameters, 51 routes). That pass required a nonlegacy copy, zero depth from `native.5.11` to source A position, both main filters off and A filter 1 off.

Before bypassing filters the two reopen comparisons failed at 140 → 390 Hz and 130 → 390 Hz. The second had zero position depth. Both factory isolation attempts returned a native mismatch as Logic cleared `LegSpVol`. A separate recovery bounce with stale MIDI references was excluded. These tests do not qualify the original factory audio.
