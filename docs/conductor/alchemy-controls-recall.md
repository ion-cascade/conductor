# Keep the loop crossfade in Controls

If a preset is marked **Controls passed** in the [factory index](alchemy-factory.md), leave that instance in **Controls**. Switching to **Editor** after reopening can clear source A’s first loop crossfade. Use a project copy if you need the graphical editor.

1. Check `list_alchemy_presets` before initializing. Look for `load_policy` equal to `keep_controls_view_after_initialize`. A matching title alone is insufficient.
2. Initialize the destination, then pass `"keep_controls_view": true` with the [usual load arguments](alchemy.md#browse-save-and-recall). Conductor checks the installed revision and media, loads in Editor, then selects Controls. Loading Sequential Acoustics directly in Controls changed delay settings, macro labels and routes in the test project. If it changes the view, expect `ui_restored: false`.
3. Check for a verified result with `recall_method` equal to `factory_controls_view`. Save the project. You can close the plug-in window while in Controls.
4. After reopening and reconnecting, get fresh references and call `get_alchemy_state`. Compare the sound fingerprint, parameters, routes and samples. The snapshot can change. Use the latest snapshot for any further write.

The default load still refuses affected revisions. This option does not repair a lost flag or unlock renamed copies. See the [original Editor results](alchemy-qualification.md#factory-loop-crossfades).

## Mac mini checks

Logic Pro 13.0.1 saved and reopened each test project with Controls selected. Each row compares two native exports and two solo bounces with the same MIDI. Exact means identical audio samples. The table abbreviates the sound fingerprint. Conductor compares the full value.

| Factory sound | Parameters | Sound fingerprint | Audio |
| --- | ---: | --- | --- |
| `Sequential Acoustic Morphs` | 1081 | `9c23b4d46ec492c8` | Exact |
| `Sequential Acoustics` | 1094 | `371137402b54050b` | Exact |
| `Streaming Strummer` | 1045 | `19981770fb3e6247` | Exact |

**Why the view matters.** On a separate copy of Streaming Strummer, reopening in Controls preserved all 1,045 parameters. Changing only the view to Editor at 100% turned off `source.a.zone.1.loop_crossfade`. No other exposed parameter changed. Matching audio alone would have missed the fault.

To audit a pair, use the [factory checker](../../Scripts/check-alchemy-factory-pair.py) with `--controls-recall` and `--session-logs`. It requires explicit consent in the load request, distinct references after reconnecting, two native reads in Controls with the flag enabled, matching sound and media, verified solo transitions and two separate renders.
