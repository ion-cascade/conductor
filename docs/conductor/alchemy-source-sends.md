# Alchemy source sends

Logic Pro 13.0.1 on the Mac mini stored four destination selectors in each of four source sections. Each selector belongs to one source. For example, `SAEfxRot` selects the pair for A wherever the row appears. Conductor offers [the source send control](alchemy.md#change-a-source-send) only when every section has exactly one matching copy in the measured range. It updates all four together.

## How Logic chose the values

The disposable Echo project used eight notes and one active saw source. Both main filters fed Main, which had an Extreme compressor. Rack A bypassed Main. The source blend was fully right.

- Changing only the first copy of A from 0 to 1 failed native verification. Conductor refused to retry. A fresh native export showed four zeros.
- Changing only the last section to 1, 2, 3 and 4 also failed exact verification. Logic repeated those four values across all sections.
- Setting every section to 5, 6, 7 and 8 passed the preset load check. The independently exported settings retained all sixteen entries.

The first two mismatches are diagnostic results. Neither counts as a successful preset load. Each subsequent read used fresh native state. Reopening and reconnecting preserved all three resulting sounds.

| A selector | First solo RMS | Reopened solo RMS |
| --- | ---: | ---: |
| 0 | −23.827 dBFS | −23.845 dBFS |
| 1 | −31.891 dBFS | −31.893 dBFS |
| 5 | −23.488 dBFS | −23.747 dBFS |

All six eight-second stereo bounces had a dominant frequency of 130 Hz. The level difference between 0 and 1 demonstrates audible routing in this setup. The following test isolates each endpoint.

## Send endpoints

Use the [selector table](alchemy.md#change-a-source-send) to choose a pair. The Mac mini test measured the destination of each signal in Logic Pro 13.0.1. The names in the guide describe those signals. We did not read the menu text from the editor.

The disposable Echo project played eight identical notes (MIDI 48) at 120 BPM. Each source used a fixed-phase sine at level 0.7943. Setting coarse tune to 0.5, 0.5625, 0.625 and 0.6875 separated the sources by six semitones. Master volume was 0.5. Both main filters were enabled at full mix. The Extreme compressor on Main had its output gain set to 0.

We measured the amplitude of each pitch from 100 to 250 ms into each note in both channels. In the reference, all four effects racks bypassed Main. We then set the four rack mixes to 0, 0.25, 0.5 and 0.75. The table shows mean amplitude relative to the same pitch in the reference. These ratios apply to this patch only.

| Check and settings | Ratios for A, B, C, D |
| --- | --- |
| **flat** — 1–4 at 1 | 1, 1, 1, 1 |
| **right** — 1–4 at 1 | 1, 1, 0.774, 0.774 |
| **high** — 5–8 at 1 | 0.517, 0.517, 0.275, 0.275 |
| **upper** — 5–8 at 0 | 0.9085, 0.2579, 0.9084, 0.2577 |
| **lower** — 1–4 at 0 | 0.9085, 0.2579, 0.9084, 0.2577 |
| **zero** — All 0 at 0 | 0.9086, 0.9085, 0.9084, 0.9083 |
| **other** — All 0 at 1 | 0.2488, 0.2488, 0.2488, 0.2487 |

Filter 1 fed rack A throughout. Filter 2 fed Main during the first three checks, then rack D. At blend 0, switching between the two groups of selectors produced identical stereo PCM. The alternating amplitudes identify the filter for each selector. After saving the final row, reopening and reconnecting, the 944 parameters, routes and sound fingerprint matched. Both eight-second bounces had identical stereo PCM.

**Reproduce the comparison.** Run `python3 Scripts/check-alchemy-sends.py --help` from the repository root. For each row supply the native edit response as JSON, the render session as JSONL and the stereo WAV. For `--reopened` use a new state read and render of the final row after saving, reopening and reconnecting. The [checker](../../Scripts/check-alchemy-sends.py) verifies MIDI, export identity, the eight-second range and each amplitude ratio to within 0.025. It also checks unaffected parameters, routes, source identities, fresh references, the sound fingerprint and exact reopened PCM.

## Editing and isolation

A live request combining selector 9 with a valid rack change was refused before writing. So was a change to disabled B. Independent reads after both refusals matched all 944 parameters. A valid edit changed only A from 5 to 0, leaving B through D at 6, 7 and 8. The new solo measured −23.761 dBFS RMS.

A single edit then enabled B through D, set the four selectors to 1, 2, 3 and 4 and lowered master volume to 0.25. Logic exported all sixteen selector entries. A fresh connection after reopening returned new project, track and instrument references. All 944 parameters, modulation routes and the sound fingerprint matched.

The first export attempt stopped at the Go to Folder sheet with `project_custody_lost`. The bounce had not fired. We dismissed the two test dialogs, confirmed the saved project, checked the sound and MIDI again and started a separate export. The failed attempt remains a delivery exception.

The random-phase bounces **failed** the level check. The first measured −37.645 dBFS RMS and the reopened file measured −36.498 dBFS RMS. The difference exceeded the 1 dB limit. Both had a dominant frequency of 130 Hz. A further diagnostic bounce lacked a matching instrument read from the same connection, so we excluded it.

**Fixed-phase control.** We retained the four selectors, set each oscillator phase to 0 and lowered master volume to 0.15. After saving, reopening and reconnecting, all 944 parameters, the routes, the sound fingerprint and the eight MIDI notes matched. The stereo PCM was byte-identical at −48.624 dBFS RMS and 130 Hz. This is a different sound. The two changes prevent attributing the earlier difference to phase alone.

## Factory files

All 456 installed factory files contained four copies of each selector, all zero. This observation says nothing about a user patch or the currently visible editor. The factory matcher now checks the complete ordered values. A readback test on Beyond Overdrive Lead rejected all sixteen single-copy substitutions. Across 458 installed and bundled revisions, three independent reference exports matched their intended files and rejected 1,371 other pairings. These are file comparisons. [Live recall](alchemy-qualification.md#factory-readback) remains incomplete.
