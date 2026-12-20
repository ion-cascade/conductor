# Alchemy sound design

Start with a short MIDI phrase on a disposable software instrument track. This guide covers the English desktop Logic Pro 13.0.1 profile, build 7801.111.1, on macOS 27.2.1. Native editing uses Alchemy’s version 166 patch format. [Apple’s source overview](https://support.apple.com/guide/logicpro/source-elements-overview-lgsid3c9346a/mac) explains the synthesis elements on sources A–D.

## Read the selected sound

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

**Use the latest response for every write.** Copy its `instrument_ref` and pass its `snapshot_hash` as `expected_snapshot`. Each successful state read or write replaces the previous binding. Read again after manual edits, switching tracks, reopening the project or reconnecting.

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

| Control | How to set it |
| --- | --- |
| Oscillator | `source.a.waveform` accepts `saw`, `square`, `sine` or `triangle` when the source and oscillator are enabled. |
| Filter, envelope and LFO | `filter.1.cutoff`, `envelope.1.release` and `lfo.1.rate` use normalized values from 0 to 1. For example, a cutoff of 0.42 represents a position on the control. |
| Morph and performance | `morph.x` and `morph.y` set source position. `performance.macro.1` changes the current macro. `performance.snapshot.2.macro.1` changes that macro in the second transform snapshot. |
| Sample controls | Read the active source after importing. Try `source.a.granular.size` or `source.a.additive.partials` on the corresponding engine. |

Read `normalized_decimal_places` for each control. Normalized performance controls allow three decimal places. Other normalized parameters and route depths allow four. Extra precision is refused. Use JSON booleans for switches and leave fields marked `read_only` unchanged.

For modulation, check `routes`, `route_sources` and `route_destinations` first. If the pair is available and absent, use this object as `changes`.

```json
{
  "routes": [
    {"action": "add", "source": "lfo.1", "destination": "filter.1.cutoff", "depth": 0.25}
  ]
}
```

Use `set` to adjust an existing depth. Use `remove` without `depth` to delete a simple route. Each pair can appear once per request, with up to 32 route edits and six routes per destination. Ambiguous matches and removals that would discard nested modulation are refused.

## Browse, save and recall

```json
{
  "command": "list_alchemy_presets",
  "params": {"query": "Pad", "limit": 10, "offset": 0}
}
```

Search by name, category or origin. Use `next_offset` for the next page. Select the `preset_id` for the exact name, origin and category you want. Listing a sound does not guarantee that its installed revision can load.

- **Factory sounds.** Start from a confirmed initialization. The four recognized profiles are **Analog Glide Lead** (Bass), **Glorious Sunrise** (Pad), **Filter Synth** (Mallets) and **Futuristic** (Pad). The hint `verified_revision_after_initialize` still requires an exact installed file match and a matching fresh export after Logic converts the legacy sound. Other factory entries are `browse_only`.
- **Save your patch.** Send `save_alchemy_patch` with the four current binding fields and a new `name`, for example `Glass Lead 01`. Use 1–96 UTF-8 bytes with letters, numbers, spaces, hyphens, underscores or parentheses. Include a letter or number and omit leading or trailing spaces and the extension. Conductor creates a new `.acp` under `~/Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/` and reads it back. Existing files are protected.
- **Recall.** Send `load_alchemy_preset` with the current references for the destination instance and the `preset_id` from the listing or `saved_preset`. A user patch requires a compatible layout and matching MIDI mono mode and pitch-bend range. List again if the file changed. Saving a patch and saving the Logic project are separate actions.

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

**Granular** accepts WAV or AIFF. Use an empty, single whole-file zone. Import enables the source and its granular engine. It switches off that source’s oscillator, noise, additive and spectral engines. A patch with an existing additive analysis cannot take this import.

**Additive** uses `mode` set to `additive` and a `.wav` file. Run a confirmed initialization first. Keep the **Manual** preset in **Advanced → Global** at **100%** with the full 1154 × 884 editor and space to its left on one display. The operation uses a native file drag. Leave the mouse and trackpad alone and pause remote pointer control until readback finishes.

Keep the original audio in place for both modes. For additive recall, also retain the `.aaz` analysis files in the patch folder’s `Analysis` subfolder. A patch file alone cannot restore those assets.

## Finish and check the result

Call `get_alchemy_state` with `close_editor` set to `true` and the two project and track references. Omit `open_editor`. Check `editor_closed` before bouncing. Save and reopen the project, reacquire the references and read the patch again. Compare the relevant controls, routes and sample identities. Bounce the same MIDI passage over the same range to hear the difference.

If a result reports State B, Logic may have applied the change. Inspect Logic and read fresh state before deciding what to do. For State C, correct the reported requirement and refresh the binding. After a [connection interruption](remote-bridge.md#check-or-reconnect), never resend the last write automatically.
