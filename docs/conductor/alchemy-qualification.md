# Alchemy coverage in the 1.18 development build

**Release pending.** [Editor crash and recovery](#editor-crash-and-recovery) remains open. Use the [1.17.0 guide](https://github.com/ion-cascade/conductor/blob/v1.17.0/docs/conductor/alchemy.md) for the published build. The [1.18 milestone](https://github.com/ion-cascade/conductor/milestone/23) tracks the remaining work.

## What has been checked

All native checks use a disposable project in English Logic Pro 13.0.1, build 7801.111.1, on macOS 27.2.1. The project contains two independently named Alchemy tracks. The test client reconnects to a separate Conductor process after the project reopens.

**[Factory library](https://github.com/ion-cascade/conductor/issues/73)** — Preflight found 456 installed files across 13 categories plus two bundled entries. All 458 had distinct control signatures. Find a sound in the [factory preset index](alchemy-factory.md) to check its native and audio results.

**[Sound design](https://github.com/ion-cascade/conductor/issues/74)** — Reopened native exports retained edits to morph modes, sources, filters, envelopes, effects, performance and pattern data. The control instance stayed unchanged during an edit to the lead. All 564 listed automation controls now have a matching native slider across the tested patches. The [section inventory](#native-section-inventory) tracks additional fields. Direct automation by numeric ID remains unverified.

**[Audio sources](https://github.com/ion-cascade/conductor/issues/75)** — Sampler playback, a two-zone map, granular controls and additive import produced stereo audio after reopening. Spectral analysis changed on disk. Combined imports on A–D matched native state. The A+D layer varied with random phase. All 15 fixed-phase comparisons passed. Other sample-dependent configurations remain open.

**[Editor targeting](https://github.com/ion-cascade/conductor/issues/76)** — The four-source patch passed Controls readback and return at all seven zoom settings from 50% through 200%. The earlier 75% test used a drag. The current file picker passed an additive import at 100% near the top left of the second display. An in-place phase edit also preserved that window’s position and size. Two unlinked Alchemy editors passed a separate isolation check. The [display edge checks](#editor-at-the-display-edge) cover the outer window. The internal tabs remain unverified.

**[MIDI placement](https://github.com/ion-cascade/conductor/issues/77)** — Pitches 60 and 67 survived reopening at ticks 0 and 480, both 432 ticks long, with velocities 72 and 76. The neighbouring track retained its notes. The source lane is intentionally retained after a copy. Check the destination before cleaning up that lane.

**[Delivery](https://github.com/ion-cascade/conductor/issues/78)** — The candidate passed the focused Swift checks and GitHub bridge checks. Installation, final artifact checks and release approval are pending. Before the first command on each QA bridge, run `python3 Scripts/check-alchemy-candidate.py PID_FILE LIVE_EXECUTABLE BUILD_EXECUTABLE` on the Mac. Supply the bridge PID file, its staged server path and the candidate binary. Record the returned process IDs and SHA-256. Stop if the running file or build differs.

**Check factory readiness before release.** Run `python3 Scripts/check-alchemy-coverage.py --installed --require-complete` on the qualification Mac. The command checks the installed revisions and requires a passing native and audio result for every preset in at least one view. Without `--require-complete`, the checker allows an accurate index of unfinished work. The other milestone checks remain separate.

## MIDI placement and keyboard focus

Logic 13.0.1 sometimes gives keyboard focus to a lane with no accessible parent. In 1.17, the copy stopped at `arrange_focus_unverified`. Conductor now verifies the focused lane or region against the Tracks area of the bound document and checks focus again before Copy and Paste. A selected track alone is insufficient.

On the Mac mini a single `record_sequence` request placed one region on the empty Alchemy destination. Before and after saving, reopening and reconnecting, the destination and import lane each contained exactly the two notes listed above on channel 1. The neighbouring region retained its three original notes. The destination played directly from the new region. Its solo bounces measured −34.018 and −34.032 dBFS RMS, both at 390 Hz.

Only after comparing all three tracks did the test remove the retained import lane by fresh track reference. A final read confirmed both remaining regions and all five notes. If an import result is uncertain, inspect the tracks before trying again.

The 56 focused Swift tests covered the keyboard and recording paths, including refusal for text, combo boxes, custom insertion points and a foreign document. Cancellation, deadlines and extra paste results were tested with simulated failures. The live checks above used the normal Logic workflow.

## Patch checks
**Custom recall.** The test changed a partial effect and the depth of an existing filter cutoff route, saved the patch, initialized the instrument, loaded the saved patch, and reopened the project. All 746 controls matched. The three solo bounces had identical PCM samples. Their SHA-256 digest was `22ec0ca3d03aa35eaabb09faf0efcb07a12df2872080396c0fcf8e448b6120a5`.

**Two instances.** The test selected the track through the native track header with a second unlinked editor open. The control patch stayed unchanged. The edited lead retained its pan value after reopening. One isolated server launch reported missing Accessibility trust and refused the read. A fresh launch verified the edit without a permission change. Both lead bounces measured −25.15 dBFS RMS.

**Spectral import.** Logic returned the same 755 controls and routes. The two solo renders measured −28.628 and −28.644 dBFS RMS with a dominant frequency of 130 Hz. The analysis identity changed. Conductor reported `fresh_spectral_export` and `prior_analysis_equivalence` remained `unverified`.

**Rechecking a retained export.** The combined analysis payload differed in 695 bytes after excluding the embedded source path. The spectral-only pair differed in 2,044 bytes. Two independent exports from the same reopened spectral instance were byte-identical. The difference across reopening cannot be attributed to a filename change alone.

On the reopened D patch, separate MCP sessions with and without the retained fresh export reported the same 764 parameters, snapshot and two distinct analysis digests. With the fresh export present, saving the combined patch returned `combined_analysis_changed` and `write_attempted: false`. Synthetic tests also refused changed and missing package companions after retention. The instrument reference now binds the package digest as well as the fresh sample identity.

### Two additive sources

We initialized Alchemy, imported distinct WAVs into A and B and saved the result as a custom patch. An attempt to overwrite A stopped before writing. Adding B preserved A’s analysis digest, controls and routes. The reopened project retained the full snapshot, both source digests and all 773 parameters.

After another initialization, loading the custom patch restored all 773 parameters and routes. The native analysis files changed. Two terminal coefficients on A and one on B each moved down by one Float32 step. The existing additive check verified each payload separately and rejected unrelated changes in tests. A new relay read the same post-load snapshot and both new source digests after reopening.

| Stage | RMS (dBFS) | Peak frequency |
| --- | ---: | ---: |
| Initial pair | −17.724 | 130 Hz |
| Reopened pair | −17.833 | 130 Hz |
| Recalled custom patch | −17.833 | 130 Hz |
| Reopened custom patch | −17.833 | 130 Hz |

All six pairwise audio comparisons passed. The last three bounces had identical PCM.

**Layer isolation.** Disabling B changed only its enable flag. The A-only bounce dropped to −20.596 dBFS RMS, a 2.763 dB difference. Re-enabling B restored the exact snapshot and both source digests. The restored and reopened bounces matched the pre-mute PCM byte for byte. The three comparisons between active-pair renders passed. All three comparisons against the muted control differed as expected.

These checks cover two additive imports on A and B. The following check extends the pair to C and D. See the separate [two-source spectral checks](#two-spectral-sources).

### Four additive sources

Starting with the reopened pair, we imported two different two-second WAVs into C and D. Logic reported 782 parameters with C and 791 with D. Both additions preserved the earlier sources, routing and unrelated settings. Each import took about 112 seconds on the Mac mini.

The first client exited during readback after reopening. A new client returned `alchemy_sample_path`. A separate native export showed that Logic kept the C and D WAVs outside the project and stored their analyses under the earlier custom preset name. The D payload changed by one Float32 step at a terminal coefficient. Conductor now checks for a unique additive companion in the bound project, verifies its managed original and checks the payload. Ambiguous names, missing originals, links and unrelated byte changes failed in focused tests. Neither import was repeated. The corrected reader recovered all four source identities and the full snapshot.

**Custom recall.** At 75% zoom, saving the patch, initializing and recalling it preserved the window frame. The recalled patch matched all 791 parameters and the routing. In the analysis payloads, two coefficients on A, one on B and one on D each moved down one Float32 step. C was unchanged. A new relay confirmed the post-load snapshot and all four source digests after reopening. The initial four-source bounce measured −17.268 dBFS RMS. The reopened, recalled and reopened-again bounces measured −17.264 dBFS RMS and had identical PCM. All six comparisons passed at 130 Hz.

### Four-layer edits

The old quartet preset ID was stale. Listing it again resolved the correct file, but the file referenced two WAVs inside another Logic project. Both load attempts stopped before writing. We confirmed the destination was still initialized and imported the four original WAVs separately with formant analysis on. The result matched the prior quartet’s 791 parameter values. The newly imported and reopened quartet measured −17.146 and −17.264 dBFS RMS respectively. These recordings passed the audio comparison with different PCM bytes.

After reopening and reconnecting, setting only C’s level to 0.4143 preserved all 790 other values. The next request set three different normalized slider positions on each active source. Conductor verified all 12 changes and the remaining 779 parameters in 53.2 seconds. The routing, four source identities and fresh analysis hashes were unchanged.

The values below give level, partial count and pitch variation in that order.

- **A**  0.7311 · 0.4827 · 0.0536
- **B**  0.6622 · 0.5138 · 0.0847
- **C**  0.5933 · 0.5449 · 0.1158
- **D**  0.5244 · 0.5760 · 0.1469

**Reopen and reconnect.** The first relay restart reported the project as unobserved. The test verified the project window and restarted the test relay once more. A new session matched all 791 parameters, routing and media, including the three re-encoded analysis hashes. The baseline measured −17.264 dBFS RMS. Editing C alone produced −17.226. Both 12-slider bounces measured −19.609 at 130 Hz with identical eight-second PCM.

**Muted layer.** We muted D and sent one request targeting A’s level and D’s partial count. Conductor returned `additive_slider_unavailable` with `write_attempted: false`. A fresh export matched the complete muted snapshot and media, including A’s prior level. Re-enabling D restored the 12-slider snapshot and exact PCM.

### Editor zoom and window position

At each zoom, the MCP read 22 visible rows of 719 in Controls and returned to the editor. Independent macOS accessibility measurements matched the reported frame before and after every request. The origin remained at (1022, 375), including when part of the editor extended beyond the primary display. All 791 parameters, routing and four source identities matched throughout.

| Zoom | Window size in points |
| ---: | ---: |
| 50% | 579 × 514 |
| 75% | 867 × 699 |
| 100% | 1154 × 884 |
| 125% | 1442 × 1069 |
| 150% | 1729 × 1254 |
| 175% | 2017 × 1439 |
| 200% | 2304 × 1624 |

**Edits at both extremes.** At 200% we switched D off. Only its enable flag changed and RMS dropped by 0.665 dB. At 50% we switched D on again. Both edits preserved the starting frame, zoom, routes and analysis identities. The restored snapshot and PCM matched the original four-source state.

**Interrupted export.** After reopening and reconnecting, all 791 parameters and source digests matched. The next bounce stopped at Go to Folder with `project_custody_lost`. The export reported no write and no bounce. The output directory was empty, but the sheet and save panel remained open. We closed the two owned panels, independently verified the project, track and MIDI notes, then exported to a new empty folder. That bounce matched the pre-mute PCM byte for byte. The cause of the original custody failure remains unknown.

**Cleanup after a failed project check.** The candidate records the first Go to Folder sheet attached to its empty Save panel before checking project ownership again. A failed check stops the export. Cleanup requires fresh proof of the same project, panel, sheet and keyboard focus. In a separate Mac build we injected one failed check as soon as the sheet appeared. Logic returned to Tracks with both dialogs closed, no bounce and an empty destination. Tests with persistent loss of custody, a replacement sheet or changed focus sent neither Escape nor Cancel. A sheet that cannot be identified remains untouched.

With the injection removed, we reopened the project and reconnected, verified the lead MIDI notes and ran a separate bounce. The eight-second PCM matched the pre-mute recording exactly (SHA-256 `66ba183a8962913dd039c6067a99fcde2351e6135c7cae676e92f7f0c75bbf99`).

These measurements establish the Logic wrapper view and frame. The internal Browse, Simple and Advanced tabs require separate evidence. At 100% zoom a read-only accessibility probe sampled 756 positions in the upper editor area. Logic returned the window itself for 730 and wrapper controls for the rest. None identified a tab. All 154 local ACP exports inspected during the spectral menu checks reported `GuiMode = 2`. This sample provides no way to distinguish the three tabs by that field.

### Editor at the display edge

At 50% zoom, the 579 × 514 editor sat six points from the right and bottom edges of the second display. Switching to Controls and back, importing a WAV into source A in Additive mode without formant analysis and changing its additive level from 0.7943 to 0.5143 all preserved the exact frame at (5431, 1172).

**What persisted.** The edit regenerated the analysis file, so a check for identical bytes across the edit failed. A fresh native read confirmed the new digest. After saving, reopening and reconnecting, all 764 parameters, routing, snapshot and edited media digests matched. Both eight-second stereo bounces had identical PCM at −31.224 dBFS RMS with a dominant frequency of 130 Hz.

**What moved.** Logic retained 50% zoom but reopened the editor at (1142, 495) on the first display. `editor_layout_preserved` describes a single operation. It does not guarantee the same window position across project opens.

**Oversized editor.** Logic declined a request to move the window to (100, 40). At the existing position, 200% zoom produced a 2304 × 1624 window spanning both displays and extending below them. Conductor read 22 visible rows out of 477 and returned to that exact frame. Setting the level back to 0.7943 preserved the frame and restored all original parameter values and routing. With the same MIDI, the bounce rose by 11.326 dB to −19.898 dBFS RMS at 130 Hz. We restored 100% zoom before closing. After reopening and reconnecting, the second edited snapshot, media digests and bounce PCM matched exactly.

**Earlier reload path.** Each level edit reduced the bytes at offsets 9061 and 17560 by one in the 24,856-byte analysis. All other bytes matched. Returning the control to its starting value did not restore the initial analysis. Keep the original patch and media for exact recovery.

### Additive level without a reload

On the same Mac mini, we reopened the patch from the oversized editor test. This time Conductor used the native **Additive Volume A** slider for the isolated level edit. The 100% editor returned to the original frame. Changing 0.7943 to 0.5143 preserved the entire analysis file, including the two bytes affected by a reload. The other 763 parameter values and routing were unchanged.

After a project reopen and relay restart, all 764 parameters, the snapshot and media digests matched the edited state. Both bounces matched the earlier −31.224 dBFS RMS recording sample for sample.

Reversing the edit to 0.7943 recovered the starting snapshot and −19.898 dBFS RMS audio exactly. The direct edits took 32.1 and 32.4 seconds including native readback. Swift tests covered source selection on A–D. This reversal test covers A with formant analysis off. The following checks cover isolated imports on B, C and D. Multi-layer patches need separate evidence.

### Isolating an additive source

We initialized Alchemy and imported the same WAV into one source at a time with formant analysis off. We disabled A’s oscillator layer using the native source switch, bounced the isolated source, changed its additive level from 0.7943 to 0.5143 and bounced again. Each reopen included a test bridge restart, fresh references and a new native export.

**Why the first B comparison failed.** Logic kept the original analysis in the project and re-encoded the export. A file from another test matched the re-encoded bytes. Its presence changed which analysis Conductor returned. The regression test reproduced the changed snapshot, changed source digest and acceptance of a missing managed original.

The corrected reader checks the unique project companion, its managed original, decoded WAV and analysis payload. It checks the [measured coefficient change](#two-additive-sources) or, for a non-formant project analysis, the [counted timestamp runs](#controls-after-a-layout-change). The original identifies the patch. When export bytes differ, `additive_reencoded_sha256_by_source` reports the fresh hash separately. A fresh read of B matched the original edited snapshot and all 764 parameters. The post-fix bounce matched the first reopened recording sample for sample.

**Across B, C and D.** Each source produced the same PCM as the other two at each stage. The isolated baseline measured −19.902 dBFS RMS. The edited bounce measured −31.228 before reopening and −31.224 after reopening, both at 130 Hz. The pre-reopen and reopened recordings differed by 0.004 dB and passed the [audio comparison](#what-the-audio-checks-measure).

On all three sources the corrected reader matched the edited snapshot, 764 parameters, routing and original media. The export differed from the original at the same two offsets documented in the [display edge test](#editor-at-the-display-edge). On D the client stopped after the matching readback. We confirmed the editor had closed and collected the missing bounce in a new session without repeating the edit.

**Two sliders on D.** Starting from the reopened D patch, one direct edit changed partial count from 0.6815 to 0.5760 and pitch variation from 1 to 0.1469. The other 762 settings, routing, managed analysis and fresh export hash stayed unchanged. The spectral centroid fell from 234.122 to 220.112 Hz while RMS stayed at −31.224 dBFS. Reopening and reconnecting preserved the full edited snapshot, both analysis hashes and the exact eight-second PCM. The two sliders were tested together, so this comparison does not isolate each slider’s contribution.

### Interrupted audio imports

On Logic 13.0.1, the Go to Folder sheet’s close button cleared its text and left the sheet open. Conductor now sends Escape once after checking that the original panel, sheet and path field still have focus. If focus moves elsewhere, it leaves the dialog alone and reports incomplete cleanup.

In a disposable project, a test build injected a cancellation error at three points during an Add+Spec import on source A. In Controls view, interruption inside Go to Folder and immediately before Open left all 755 settings, routes and source identities unchanged. The folder check also passed from the graphical editor at 100% with the original position and size restored.

After Open, the same interruption returned `write_attempted: true` and `safe_to_retry: false`. A fresh native export showed source A and 764 settings. Read the current state before deciding what to do next. The test covers these interruption points only.

### Importing without formant analysis

We imported the same WAV on source A in two initialized patches. Each test used a single unlinked editor at 100%, the same MIDI notes and an eight-second solo bounce before and after reopening and reconnecting. Both retained all 764 settings and routes. The editor returned to its original frame.

All four bounces peaked at 130 Hz.

- **Additive** measured −19.902 dBFS RMS before reopening and −19.898 afterward. The spectral centroid moved from 232.56 to 234.08 Hz.
- **Spectral** measured −28.604 dBFS RMS before reopening and −28.602 afterward. The spectral centroid moved from 166.94 to 166.05 Hz.

**Additive.** The first attempt failed readback because Logic named the analysis file with `-A.aaz` instead of `-AF.aaz`. The corrected import matched the independently exported file byte for byte. Compared with the formant-on run, only the formant analysis switch changed among the 764 settings. The analysis digest survived reopening.

**Spectral.** The first reopen check refused an external WAV with its analysis inside the project. The corrected reader verified the original WAV path and the project’s `-S.aaz` file against the managed analysis. The fresh export had a different checksum. Conductor reports both and leaves prior analysis equivalence unverified. The bounces passed the [audio checks](#what-the-audio-checks-measure).

### Combined analysis without formants

The Mac mini imported one WAV on A with both engines enabled and formant analysis off. An early save refused the patch while the project, managed file and fresh export still matched. The reader now checks all three copies and the original WAV path before accepting that match.

Saving the preset took 8.2 seconds. After reopening and reconnecting, all 764 settings and routes matched. The fresh analysis had a different checksum, reported separately from the original. Loading the saved preset into the initialized instrument took 48.8 seconds and restored the original analysis checksum and settings.

All three eight-second bounces used the same verified MIDI and peaked at 130 Hz. The original and recalled sounds measured −20.032 dBFS RMS. The reopened sound measured −20.028 dBFS RMS. The PCM differed across renders.

### Two spectral sources

We imported two mono WAVs on A and B using Spectral with formant analysis off. The files contained two seconds at 330 Hz and 440 Hz respectively. Both used 48 kHz PCM. Adding B preserved A’s sample and analysis identities, all four modulation routes and every parameter outside B. The active pair reported 912 parameters.

We saved, reopened and connected through a new relay. All 912 parameters and four routes matched. The original WAVs and both packaged analyses matched their hashes from import. Independent Save A Copy As exports confirmed the two new analysis hashes. Conductor reports `prior_analysis_equivalence: unverified` for each one.

| Source | Original | Export |
| --- | --- | --- |
| A | `be42db5b` | `8018b6cd` |
| B | `429d5787` | `47690c44` |

The table shows the first eight digits of each SHA-256. The same three MIDI notes were verified before each eight-second stereo bounce. The two-layer sound measured −27.886 dBFS RMS before reopening and −27.805 afterwards. The spectral centroid moved from 138.62 to 138.69 Hz. Both peaked at 130 Hz.

**Layer isolation.** Muting B changed only its enable flag. A alone measured −32.422 dBFS RMS, compared with −32.423 before adding B. Conductor rejected a level edit on muted B and an attempt to switch off the only remaining layer. Fresh native reads confirmed both refusals left the patch unchanged.

Lowering A’s spectral level from 0.7943 to 0.5143 took both channels to −43.748 dBFS RMS. Restoring 0.7943 recovered the exact isolated PCM. All four routes and both layers’ analysis identities remained fixed during these edits.

**Two-source edit.** With B enabled again, the bounce matched the reopened pair sample for sample. We sent six values in one edit. The native slider readback and both independent exports matched. The other 906 parameters, routes and source identities stayed fixed.

| Source | Level | Low cut | High cut |
| --- | --- | --- | --- |
| A | 0.6113 | 0.0311 | 0.9134 |
| B | 0.5637 | 0.0532 | 0.8561 |

The edited and reopened bounces matched sample for sample at −35.586 dBFS RMS and 130 Hz. This verifies the combined audio change. The separate level test isolated one control. The test did not isolate the sound of each cut control.

**Preset recall in a second project.** We reopened a copy of the source project, applied the six edits and saved a preset. We loaded it into an initialized instance in a separate project on the same Mac. All 912 parameters and four routes matched immediately and again after reopening with a new relay. Independent Logic exports confirmed all six values, both WAV hashes and both fresh analysis hashes. The two analysis payloads matched their respective source exports byte for byte.

The source, destination and reopened destination produced identical stereo PCM at 48 kHz and 24 bits. Each eight-second bounce used the same three verified MIDI notes. The PCM SHA-256 began with `806311e44f69`. The original and fresh analyses still have different hashes. This comparison starts with the reopened source.

For the offline checks, set `CONDUCTOR_ALCHEMY_SPECTRAL_PAIR` to the folder with the single-layer export `SpectralOpen.acp` and both pair exports `spairpre118.acp` and `spairpost118.acp`. Include `spairsix118.acp` and `spairsixback118.acp` from the six-slider edit in the same folder. Set `CONDUCTOR_ALCHEMY_SPECTRAL_EXPORTS=1` and `CONDUCTOR_ALCHEMY_SPECTRAL_BANDS=1`, then run `swift test --filter spectralPair` on the Mac.

For the transfer test, also set `CONDUCTOR_ALCHEMY_SPECTRAL_TRANSFER=1`. Keep the source and destination packages (`Conductor Dual Spectral.logicx` and `Conductor Spectral Transfer.logicx`), their media, the two destination exports (`sptransfer118.acp` and `sptransferback118.acp`) and the matching export folders in place. This test requires the original WAVs and managed analyses on that Mac. It rejects the unedited preset as proof for the edited sound.

### Two combined sources without formants

We imported a different WAV on each of A and B with `additive_spectral` and `formant_analysis` set to `false`. Adding B preserved A’s sample and analysis, the routing and every setting outside B. Reopening the project and restarting the relay preserved all 773 settings and routes. Both packaged analyses matched their original checksums. Both fresh exports differed, so Conductor reports `prior_analysis_equivalence: unverified` for each source.

With the same MIDI notes, the eight-second stereo bounces measured −16.986 dBFS RMS before reopening and −17.145 dBFS RMS afterwards. Both peaked at 130 Hz.

Muting B changed only its enable switch. Its bounce matched the reopened A-only reference at −20.028 dBFS RMS and 130 Hz. Enabling B restored the exact reopened snapshot.

We saved the pair as a custom preset, initialized Alchemy and loaded the preset by ID in the same project. After another save, reopen and reconnect, the snapshot, routes and both sets of analysis checksums matched the first reopened pair. The restored, saved, recalled and reopened renders all measured −17.145 dBFS RMS at 130 Hz. Their PCM differed.

**Transfer to a second project.** We moved the preset with its macOS verification attribute intact. The preset ID changed despite an unchanged file checksum. We listed the preset again and used the current ID to load it into an initialized instrument in a separate project on the same Mac. The snapshot, both pairs of checksums, all 773 settings and routes matched before and after reopening and reconnecting. Both destination bounces measured −17.145 dBFS RMS at 130 Hz with different PCM.

### Mixed formant settings on two combined sources

Logic kept both WAVs outside the project and stored a named analysis for each source inside it. With formants off for A and on for B, the first read after reopening stopped at `alchemy_sample_path` before writing. Conductor now looks up each source’s analysis using its own formant setting. Reconnecting to the same open project recovered the pair without another import.

Both combinations retained all 773 settings, routes and packaged analysis checksums after reopening and reconnecting. The fresh exports differed from the packaged originals. Muting B changed only its enable switch. Restoring B and recalling the saved preset by ID after initialization both reproduced the reopened snapshot and source identities.

The column headings describe formant analysis on each source. Each column shows seven eight-second bounces in dBFS RMS. All used the same verified MIDI and peaked at 130 Hz. PCM differed even where the levels matched.

| Bounce | A off, B on | A on, B off |
| --- | ---: | ---: |
| A alone | −20.032 | −20.731 |
| Both sources | −17.340 | −17.386 |
| Reopened | −17.477 | −17.543 |
| B muted | −20.028 | −20.730 |
| B restored | −17.476 | −17.543 |
| Preset saved | −17.477 | −17.543 |
| Preset recalled | −17.476 | −17.543 |

On cleanup after the first test, Logic reported no keyboard focus. Conductor refused the Solo shortcut. Both tests cleared Solo using the track’s native checkbox and verified its state before closing the disposable project.

### Two additive layers without formants

We imported separate WAVs on A and B with `formant_analysis` set to `false` each time. Adding B preserved A’s WAV, analysis checksum, routes and every setting outside B. All 773 settings and both source identities matched after reopening and reconnecting.

- The paired bounces measured −16.830 and −16.989 dBFS RMS. Both peaked at 130 Hz.
- Muting B after reopening reproduced the reopened A-only reference byte for byte. The two A-only renders made before reopening also matched each other exactly.
- Enabling B restored the original 773 settings. The PCM matched the reopened pair byte for byte.

On the first reconnect the QA process reported `instrument_accessibility` before reading the instrument. A second read in the same process also failed. Starting the updated QA binary against the same open project restored access. Restarting that same binary again preserved access and returned all 773 settings. The cause of the first refusal remains unconfirmed. No import was repeated.

Paired combined analysis with formants off remains open in [#75](https://github.com/ion-cascade/conductor/issues/75).

### Switching from Spectral to Additive

An earlier attempt stopped before import because Conductor could not confirm Additive. A diagnostic build saw both the previous menu button and the current row report Additive on selection and Spectral on restoration. The original failure did not recur, so its cause remains uncertain.

Conductor now reads the current Import Mode row up to three times after a single selection. An unexpected mode, a changed row or loss of the instrument stops the operation. On the Mac mini the candidate imported a WAV on A in 47.2 seconds, restored the previous mode and retained the 100% editor layout. After reopening and reconnecting, all 764 settings, routes and source identities matched.

Both eight-second solo bounces used the same verified MIDI. RMS levels were −20.597 and −20.596 dBFS. Both peaked at 130 Hz, with spectral centroids of 230.55 and 231.97 Hz. They passed the [audio comparison](#what-the-audio-checks-measure) with different PCM bytes. Other analysis options remain tracked in [#75](https://github.com/ion-cascade/conductor/issues/75).

## Factory readback

The [read-only browser check](../../Scripts/check-alchemy-browser.py) matched all 456 indexed entries to installed files and pinned revisions. It found 17 version 162 files, 31 version 163 files and 408 version 166 files. No title or path was duplicated. Two additional bundled entries sit outside this index. To compare another installation, run `python3 Scripts/check-alchemy-browser.py` from the repository root on the Mac.

**Factory media.** The reference Mac mini had 440 settings with external media and 18 without. The 10,325 file references resolved to 5,230 distinct files, including 4,333 WAVs, 565 AAZ analyses and 332 CAFs. The [media inventory](../../Sources/LogicProMCP/Instruments/AlchemyInstalledMedia.swift) contains hashes only. It describes the tested installation of Logic Pro 13.0.1.

For each preset, Conductor compares the original file bytes in source and zone order with that revision’s reference before opening the editor. This catches a replacement at the same path even if the new file decodes successfully. Conductor checks the file identities again before confirming Load and during readback. A changed container can fail even when its decoded audio matches.

**Check your installation.** From the repository root on the Mac, run `python3 Scripts/check-alchemy-media.py`. The [read-only checker](../../Scripts/check-alchemy-media.py) lists affected presets without opening Logic. It checks the standard installation paths. A different library revision needs separate qualification.

**Test the refusal.** With the reference library installed, set `CONDUCTOR_ALCHEMY_FIXTURES` to your fixture directory and `CONDUCTOR_ALCHEMY_CHIMES` to the path of a Chimes Of Our Life export from Logic. Run `swift test --filter 'installedMedia|alchemyPanelRejectsMediaChange'`. The replacement test changes a temporary copy of the WAV and leaves the installed file intact. A separate simulated panel test checks that a late change cancels the dialog without pressing Open.

**What a match proves.** The [recall table](alchemy-reopened.md) covers 269 presets opened, saved, reopened and rendered in Logic. For 268 of them Conductor checks the full sound fingerprint observed on load and after reopening. This includes routing, effects and inactive sources, while allowing known browser indexing changes. The four original measured profiles, including Analog Glide Lead, retain their existing snapshot checks.

**Five presets with failed audio comparisons.** Random Phrase, Mud Flats, Tools Of Construction, Kaleidoscope Skies and Mystic Stringed Pluck each retained the same sound fingerprint after reopening. The Mac mini accepted all five original exports and rejected five copies with changed filter cutoff, with unchanged source digests. The legacy comparison originally missed these edits. It now rejects them independently of the fingerprint. Random Phrase has filter 1 disabled. Conductor refused the edit, so the test changed the cutoff in a copy of the exported file. All five [audio failures](#what-the-audio-checks-measure) remain open.

To repeat the fingerprint test, save independent Logic copies in the order above as `phrase118.acp`, `wetmud118.acp`, `toolsok118.acp`, `skies118.acp` and `stringed118.acp`. Set `CONDUCTOR_ALCHEMY_VARIABLE` to their directory and run `swift test --filter installedAlchemyVariableSoundsRejectChangedCutoff` on the Mac with the matching factory library.

For other indexed revisions, Conductor checks the installed file, the sample paths, the decoded media and the [performance bank](#factory-performance-snapshots). It compares 214 named fields when present, plus [master pan and its modulation](#master-pan-and-modulation) and the 14 filter cutoff values. The comparison includes 45 voice settings, covering play mode, polyphony, priority, portamento and pitch bend. Every installed revision had exactly one row for each of these 45 settings. A unique match identifies the preset. It cannot rule out every change to routing or effects. Edits still require the current full snapshot.

**Pattern verification.** Conductor compares the selected arpeggiator source, the counts and default flags of all 80 patterns, each explicit pattern’s nine rows and every sequencer’s four rows. This includes the trailing seven-step record that Logic keeps outside the editable bank. All 458 installed entries parsed. Of those, 384 legacy files lack the extensions section required in native exports. Conductor checks their pattern data separately and still requires that section on native readback.

Twenty independent Logic exports matched the installed controls. For each, changing only the arpeggiator source or one sequencer value failed the comparison even without checking the full sound fingerprint. Pluck Me also failed when offered as Mystic Stringed Pluck. To repeat the checks, set `CONDUCTOR_ALCHEMY_FACTORY_STEPS` to the directory containing the [named exports](../../Tests/LogicProMCPTests/AlchemyFactoryStepsTests.swift) and run `swift test --filter factorySteps`.

**Dimension Vortex.** The updated bridge loaded the installed file and confirmed source D as the arpeggiator selection, with explicit patterns 2–5. After saving, reopening and reconnecting, the sound fingerprint, samples, all 3,367 parameters and 40 routes matched. The project snapshot changed. Use fresh references after reopening.

We added the measured sound fingerprint to the factory comparison and checked the independent export against it in Swift. Changing one step in each of the 36 rows in turn failed the pattern comparison, even without the fingerprint. Set `CONDUCTOR_ALCHEMY_VORTEX` to the exported ACP file and run `swift test --filter factoryStepsRejectChangedPatternRows` to repeat this check.

**Older Bass presets.** The Bass bank has one v162 file and two v163 files. Logic 13.0.1 exported all three as v166. Each retained the loaded sound fingerprint, routing, sample digests and three MIDI notes after reopening and reconnecting. The snapshot hashes changed, so use the fresh binding for edits. The original Brawler check covered 852 parameters. The current build read 964 on the same sound. Each of the three independent exports matched only its own revision among the 28 Bass presets. Conductor rejected all 81 other pairings and all three copies with a changed filter cutoff.

To repeat the comparison, export Brawler, Power Drone and Water Jug Smack Bass from Logic as `brawler118.acp`, `powerdrone118.acp` and `jug118.acp`. Set `CONDUCTOR_ALCHEMY_BASS` to their directory and run `swift test --filter legacyBassExportsMatchOnlyTheirOwnRevision`.

**Legacy curves.** Logic exports multi-stage envelopes and modulation maps with tabs between points. Five Rhythmic presets use double spaces in 21 tables. Conductor converts the separators in those installed rows before comparing all 63 vectors against Logic’s output. It checks the point order, loop bounds, sync, snap and map mode. In the legacy library Logic converts envelope trigger 0 to 1 and 1 to 2. Built-in settings keep their native numbering.

**Impact Atmosphere.** A fresh load initially failed the factory check. Logic kept the master limit of four voices and all four source limits of eight. It reduced three device limits from 5, 5 and 8 to 4 each. This conversion requires the exact installed revision and the complete measured sound fingerprint. Restoring any old limit or lowering it to three fails the comparison.

**Reproduce the curve check.** Set `CONDUCTOR_ALCHEMY_CURVES` to a folder with Logic exports from Random Phrase (`phrase118.acp`), Clockwork Guitar (`clock118.acp`), Mud Flats (`mud118.acp`), Microscopic Wave Machine (`microscopic118.acp`) and Impact Atmosphere (`impact118.acp`). Run the Swift tests matching `factoryCurves`. They compare each native export and change one point per vector and one trigger per preset to check that Conductor refuses mismatches.

**Native zone keys.** Independent Logic exports kept all 97 zone mappings across three presets. Water Shredder D9 and Echo Back Bass B9 store 139 as the upper key for Analog Wow Bass C4. Tools Of Construction A61 stores −1 as the root key for Dark Strike Crash 1. Only these exact sample paths and field values qualify for read-only treatment. The factory check still rejects a changed key. Run `factoryZoneBounds` with `CONDUCTOR_ALCHEMY_ZONES` pointing to the directory containing `water118.acp`, `echo118.acp` and `tools118.acp` exported from those presets in order.

**Water Shredder.** Logic converted source C’s third filter resonance from 1 to 0.5. Only the measured revision accepts this conversion. The comparison rejects both 1 and 0.5001 in the exported patch.

**Tools Of Construction remains open.** All 1,394 parameters, the root key, routing, media and MIDI matched. The dominant peak moved from 8,860 to 7,910 Hz after reopening. Two more renders without changing the patch or reopening peaked at 12,270 and 7,730 Hz and differed by 1.167 dB. This shows variation within the session. Its cause remains unresolved.

**Reconnect limitation.** After reopening Water Shredder and Echo Back Bass, the first track inspection returned `fresh_track_read_unavailable`. We verified the project window, restarted the test relay and acquired fresh references before reading the sound. Neither load was replayed. First-connection reliability remains open in [#80](https://github.com/ion-cascade/conductor/issues/80).

**Sample mapping.** Conductor also compares each source’s groups and zones in order, including empty slots. It checks key and velocity ranges, fades, loops, tuning, pan, level and sample boundaries. Older installed files can omit both sample boundaries. The native export must contain them, with zeroes for those older files. Across three native exports, changing 26 group and zone settings one at a time produced 78 mismatches with identical sample paths.

**Group start rules.** The factory comparison now checks the start rule for each group and the playback order for round robin groups. All 458 installed and bundled maps parsed on the Mac mini. Across the 456 installed files, 1,604 groups started unconditionally and 486 had a round robin position. The native Dimension Vortex export matched. Changing any one of its ten positions or swapping the first two failed the control comparison before the full fingerprint check.

For the library and substitution checks, set `CONDUCTOR_ALCHEMY_VORTEX` to the native Dimension Vortex export and run `swift test --filter AlchemyFactoryMapTests`. The map comparison does not establish audible recall for every preset or qualify other conditional start rules.

**Warp and slice markers.** The 456 indexed files contain 9,962 zones. Of these, 1,199 have more than five markers. In six independent native exports, Logic moved the installed marker list to the slice table and selected four positions for the warp table. They mark the start, loop start, loop end and end. Aquaponics used indices 0, 2, 6 and 8. At The Ruins used 0, 26, 38 and 75.

Conductor checks the marker counts, order, offsets, non-loop times and the link between the two tables. The two bundled settings already contain both tables.

### Morph preset markers

Of 456 indexed factory sounds, 395 have five warp points in every zone. Just 23 use morph mode 3. Conductor could calculate expected slice times for all 671 zones in those 23 revisions on the Mac mini. All 23 presets have independent Logic exports before and after reopening. Twenty-one retained their full sound fingerprints. Two lost a crossfade and remain open under [#73](https://github.com/ion-cascade/conductor/issues/73).

All 23 pairs kept the five warp points and added a separate four-point slice table. Conductor compares warp times, offsets and loop indices with the installed file. It checks the slices independently using the verified factory media. Changing an offset in either table fails verification.

| Source | How Conductor checks the four slice points |
| --- | --- |
| WAV | Start at zero. Add one frame to the inclusive loop end, capped at the decoded frame count. The last point lies one frame beyond the decoded frame count. |
| CAF | Use the sustain region’s start and exclusive end directly. The final point follows the same rule as WAV. |
| Audio without a loop | Repeat zero and the final point. |
| Alchemy analysis | Use the first, loop start, loop end and final warp times. Keep fractional times and repeated points. |
| Empty zone | Check the four native defaults at 0, 1, 1.49230766 and 1.5 seconds. |

**Other morph modes.** Plucked Then Bowed Guitar (mode 5, 32 zones) and Chrysalis (mode 1, 43 zones) kept all five warp points. Logic added four slices per zone and changed filter 2 resonance from 0 to 1. Conductor accepts that conversion only for the two measured revisions. It checks each slice against the zone’s media and requires the full sound fingerprint.

**Reservoir Rhodes.** Mode 0 uses a different conversion. All four zones moved 11 warp points into the slice table and retained four points in the warp table. Logic changed filter 1 resonance from 0 to 1 and the modulation depth from 1 to 0.25. Tests rejected each change in isolation.

Set `CONDUCTOR_ALCHEMY_MORPH_MARKERS` to the native copy folder. Run `alchemyMorphMarkerCopies` with the existing fixtures and the `pluck136` and `chrys136` pairs. Run `reservoirRhodesRequiresBothMigratedResonanceAndDepth` with the `rhodes136` pair. Each pair uses the prefix followed by `118.acp` for the first copy and `back118.acp` for the reopened copy.

**Living History.** In 13 of its 33 zones, the WAV loop end already equalled the file length. Conductor expected an extra frame and refused the first load after reading it back. Both native exports placed the first loop end at frame 282,310 and the last slice at 282,311. The corrected reader rejects a loop starting at the file length or ending beyond it.

The Retreat, Weather Pipes and Ebb and Flow used the same boundary in 2, 1 and 21 zones respectively. All three loaded directly on the corrected build. The Mac mini verified the native state, MIDI and solo audio again after reopening and reconnecting. The largest level difference was 0.923 dB for The Retreat.

**Power Chords and The Rhythms.** The first loads returned `factory_readback_mismatch`. Native copies showed that Logic converted filter 2 resonance from 0 to 1 for both v166 presets. Conductor requires the exact installed revision, filter type 36, filter version 0, an unmodulated zero and the full migrated fingerprint. An unrelated preset with the same filter gets no exception.

The corrected build loaded both sounds directly. Power Chords passed both comparisons at 390 Hz. Its first pair measured −20.818 and −20.749 dBFS RMS. The Rhythms initially passed at −35.753 and −34.930 dBFS RMS. After the correction, The Rhythms measured −34.937 before reopening and −36.539 dBFS RMS after reopening. The 1.602 dB difference failed the level check. Both peaks stayed at 660 Hz.

Two further solos in the same reopened session measured −37.184 and −35.118 dBFS RMS, with peaks at 330 and 660 Hz. There was no intervening edit or reopen. This reproduces the variation without another reload. The audio issue remains open under [#78](https://github.com/ion-cascade/conductor/issues/78).

**Crow Girls.** The first load returned `factory_readback_mismatch`. A fresh read and independent exports showed how Logic converted the 22 warp loops at 44.1 kHz. For the first ten CAF zones, it rounded starts down and ends up to whole frames. The next twelve WAV zones started at their media loop points. Five warp ends fell one frame before the slice end, six fell one frame after and the last matched it. Only this installed revision uses those exact offsets. Both native copies retained the same sound fingerprint. The solo recordings were sample-identical.

**Icarus.** Logic changed filter 2 resonance from 0 to 1 and the modulation depth from 1 to 0.25. It also added a filter 1 cutoff route. In all four 44.1 kHz WAV zones, Logic rounded the warp loop start down and the end up to whole frames. The first loop ran from frame 179,712 to 516,098. The other three warp points and every offset stayed unchanged in each zone.

Conductor initially reported `factory_readback_mismatch`. A fresh read and two independent exports confirmed the conversion. Only this installed revision can use the conversion. It requires the full migrated sound fingerprint. Both solo bounces had identical PCM at −47.778 dBFS RMS and peaked at 130 Hz.

**Liquid Chaos.** Four zones share a 184,480-frame WAV at 44.1 kHz. Each zone has different warp times. All four slice tables end at frame 184,481. The first two bounces measured −23.976 and −24.196 dBFS RMS. Their peaks moved from 2,310 to 2,770 Hz. This exceeds the 10 Hz limit and remains open under [#78](https://github.com/ion-cascade/conductor/issues/78).

A fresh load on the corrected build matched the original sound fingerprint. The new pair failed again at 2,680 and 2,760 Hz, with levels of −24.873 and −24.499 dBFS RMS. A second bounce without another edit or reopen passed against the first reopened bounce at 2,760 Hz and −24.890 dBFS RMS. The cause of the variation remains unresolved.

**Waves of Enlightenment.** Source C’s CAF region ends at frame 590,524. The last slice point is 590,525. The three WAV sources each used the frame after the stored loop end. Both bounces peaked at 200 Hz and passed at −47.848 and −47.011 dBFS RMS. The corrected build loaded the same sound and passed against the reopened bounce at 200 Hz and −46.857 dBFS RMS.

**Oceanic Interference.** The first CAF zone in source A retained a region from frame 135,548 to 273,113 at 44.1 kHz. The first WAV zone in source C had a stored loop end of 382,102 at 48 kHz. Logic placed the slice boundary at 382,103. All 17 zones, 1,236 parameters, 26 routes and both source identities matched after reopening. Both bounces peaked at 130 Hz and passed at −44.218 and −43.839 dBFS RMS. The samples differed.

**Unstoppable Loop.** Both Alchemy analysis files kept their loop times. The two empty zones retained the native defaults. The 1,031 parameters, 25 routes, two source identities and sound fingerprint matched after reopening and reconnecting. The solo bounces had identical samples at −36.703 dBFS RMS and peaked at 30 Hz.

**Old Vinyl Piano Mallet.** The initial load failed verification. Logic expanded 13 warp loops to whole frames and left the final two unchanged. Independent native copies before and after reopening also showed that Logic cleared `source.a.zone.1.loop_crossfade`. The other 1,231 parameters, routes and source identities matched. The two solos had identical PCM at −23.003 dBFS RMS and peaked at 60 Hz. The corrected build refused this revision with `write_attempted: false`. A fresh read confirmed that the previous sound, Anastacia Phrase Morphs, stayed unchanged.

**Sequential Acoustic Morphs.** After reopening, Logic switched `source.a.zone.1.loop_crossfade` from true to false. The other 1,069 parameters, routes and source identities matched. The audio samples were identical at −31.807 dBFS RMS, with a 60 Hz peak. Loop mode was off. The sound fingerprint still changed. The corrected build refused that revision with `write_attempted: false`. A fresh native read confirmed the sound stayed unchanged. This failed case is separate from the table of matching sounds.

**Renamed copies.** We also tested both failed sounds through the user library. On the previous build, Logic accepted a renamed copy of each original native export. Both immediate reads retained the full original fingerprints. After saving, reopening and reconnecting, both lost the same first crossfade. The remaining parameters, routes and sample identities matched. The solo PCM was identical before and after reopening for each sound.

The corrected build refused both renamed copies before writing. Fresh reads after each refusal confirmed that the open instrument stayed unchanged. The check uses the complete sound fingerprint of each affected export. Power Chords has the same enabled flag and disabled loop mode, yet it kept its crossfade. It remains available. Changes to other parameters create a different fingerprint and need separate qualification.

To reproduce the comparison, put the original exports listed below and the four user-library exports in the same folder. Set `CONDUCTOR_ALCHEMY_CROSSFADE_COPIES` to that folder and run `swift test --filter AlchemyCrossfadeRecallTests`.

| Renamed copy | Immediate export | Reopened export |
| --- | --- | --- |
| Old Vinyl Piano Mallet | `vinylmalletcanon121118.acp` | `vinylmalletcanon121back118.acp` |
| Sequential Acoustic Morphs | `seqcanon121118.acp` | `seqcanon121back118.acp` |

**90s Luscious Pad.** The previous comparison expected Logic to move the five points into the slice table. It returned `factory_readback_mismatch` after loading the sound. A fresh read and an independent copy matched the earlier sound fingerprint. The first pair of bounces measured −33.339 and −33.516 dBFS RMS at 130 Hz.

The corrected build loaded the preset from an initialized instrument. After reopening and reconnecting, all 1,046 parameters, 37 routes, four source identities and the sound fingerprint matched. The two reopened copies from before and after the fix differed only in file name. The new bounces measured −33.351 and −33.598 dBFS RMS. Both peaked at 130 Hz and passed the [audio comparison](#what-the-audio-checks-measure). The samples differed.

To repeat the checks, set `CONDUCTOR_ALCHEMY_MORPH_MARKERS` to the folder with the independent Logic copies. Run `swift test --filter 'AlchemyMorphSliceTests|alchemyMorphMarkerCopies'` on the qualification Mac. Keep the installed files in place.

| Sound | Initial export | Reopened export |
| --- | --- | --- |
| 90s Luscious Pad | `padmorph118.acp` | `padmorphback118.acp` |
| Prismatic Bell | `bellrefusal118.acp` | `bellafter118.acp` |
| Through the Void | `voidraw118.acp` | `voidrawback118.acp` |
| Dust of Yesteryear | `dustraw118.acp` | `dustrawback118.acp` |
| Art Shimmer | `artshimmerraw118.acp` | `artshimmerrawback118.acp` |
| Crow Girls | `crowraw118.acp` | `crowrawback118.acp` |
| Plucked Into Echoes | `pechoesraw118.acp` | `pechoesrawback118.acp` |
| Power Chords | `chordsraw118.acp` | `chordsrawback118.acp` |
| The Rhythms | `rhythmsraw118.acp` | `rhythmsrawback118.acp` |
| Strange Stringed Thing | `stringthingraw118.acp` | `stringthingrawback118.acp` |
| Clockwork Grooves | `clockgroovesraw118.acp` | `clockgroovesrawback118.acp` |
| Anastacia Phrase Morphs | `anastaciaraw118.acp` | `anastaciarawback118.acp` |
| The Retreat | `retreatraw118.acp` | `retreatrawback118.acp` |
| Weather Pipes | `weatherraw118.acp` | `weatherrawback118.acp` |
| Ebb and Flow | `ebbraw118.acp` | `ebbrawback118.acp` |
| Living History | `livinghistoryraw118.acp` | `livinghistoryrawback118.acp` |
| Icarus | `icarusraw118.acp` | `icarusrawback118.acp` |
| Liquid Chaos | `liquidraw118.acp` | `liquidrawback118.acp` |
| Waves of Enlightenment | `wavesraw118.acp` | `wavesrawback118.acp` |
| Oceanic Interference | `oceanicraw118.acp` | `oceanicrawback118.acp` |
| Unstoppable Loop | `unstoppableraw118.acp` | `unstoppablerawback118.acp` |
| Old Vinyl Piano Mallet | `vinylmalletraw118.acp` | `vinylmalletrawback118.acp` |
| Sequential Acoustic Morphs | `seqraw118.acp` | `seqrawback118.acp` |

### Factory loop crossfades

**Check the listing first.** See [Controls recall](alchemy-controls-recall.md) for the revisions that now offer an opt-in. In the earlier Mac mini test, five read-only `list_alchemy_presets` requests with `query: "factory"` returned all 456 names once. All eleven affected revisions had `load_policy` set to `browse_only` with `load_block_reason` set to `factory_crossfade_not_preserved`. Check the current policy before initializing the destination. A test with a replacement at the same location returned `unverified_factory_revision`. A user patch and a different category with the same title did not inherit the warning.

Logic can clear a zone’s loop crossfade after a project is saved and reopened. By default Conductor refuses those factory revisions. Only the exact revisions listed for [Controls recall](alchemy-controls-recall.md) offer an alternative. Native copies that match an affected fingerprint remain blocked. Reopening a project with an existing instance can still change its state. Conductor does not repair that change.

Among 456 installed factory presets, 21 enable `source.a.zone.1.loop_crossfade`. Ten of those have looping off. The [morph mode 3 checks](#morph-preset-markers) found that Power Chords retained the flag while Old Vinyl Piano Mallet and Sequential Acoustic Morphs lost it. Both changed sounds produced sample-identical bounces. All seven mode 2 presets with looping off lost only the first crossfade flag. The other exposed parameters, routes and sample identities matched their immediate reads.

* **Organic Android** (`fade1211`). Failed level and dominant frequency. −38.620 to −40.256 dBFS RMS, 390 to 200 Hz.
* **Pebble Snare** (`fade1212`). Initial verification failed. A fresh read showed the flag on, then off after reopening. Audio passed within tolerance. −37.028 to −37.150 dBFS RMS, both at 130 Hz.
* **Rock Kicks** (`fade1213`). Audio passed within tolerance. −24.018 to −24.014 dBFS RMS, both at 20 Hz.
* **Vocal Percussion** (`fade1214`). Initial verification failed. A fresh read showed the flag on, then off after reopening. Failed dominant frequency. −36.902 to −36.352 dBFS RMS, 1,030 to 1,050 Hz.
* **Those Insects** (`fade1215`). Audio passed within tolerance. −32.599 to −32.367 dBFS RMS, both at 19,670 Hz.
* **Sequential Acoustics** (`fade1216`). Audio samples matched exactly at −28.393 dBFS RMS with a 100 Hz peak.
* **Streaming Strummer** (`fade1217`). Audio samples matched exactly at −31.259 dBFS RMS with a 100 Hz peak.

**Space Pan Flute.** Logic cleared `ZnLoopXE` in source A’s first zone. Its sample filename was empty, so the flag was absent from the editable controls. All 1,028 exposed parameters matched. Two fresh reads confirmed the changed fingerprint after reopening. The independent files differed only in that flag, the copy name, a browser tag and trailing spaces. The solos passed at −31.977 and −32.005 dBFS RMS, both at 260 Hz. The candidate blocks the initial sound and installed revision.

**Ta Ta Arps.** The first loss outside zone 1 occurred on source A, zone 17. A read after the initial load mismatch showed `source.a.zone.17.loop_crossfade` enabled. Two fresh reads after reopening showed it disabled. The other 1,913 parameters, 26 routes and sample identities matched. Both bounces had identical PCM at −36.177 dBFS RMS and peaked at 120 Hz. Compare `tata132118.acp` with `tata132back118.acp`. This failed recall even though the bounces matched.

In Pebble Snare, Logic converted legacy values 164 and 243 in the next two zones to 1. For both Pebble Snare and Vocal Percussion we took fresh reads without repeating the write. Those original Editor runs did not establish a verified factory load. The Controls results use separate load requests and new exports. Audio differences alone do not establish that the changed flag caused them.

**Check the original Editor exports.** Append `raw118.acp` and `rawback118.acp` to each stem for the initial and reopened Logic copies. Run `AlchemyCrossfadeRecallTests` with the same directory setting as the renamed copies above. For verified loads that subsequently lost the flag, pass `--crossfade-loss` to the [factory pair check](#what-the-audio-checks-measure). It requires the recorded revision, original sound fingerprint and exact flag change. The result still reports a native failure and returns exit code 1.

#### Opening the editor

**Opening and closing Alchemy alone reproduced the loss.** We used a disposable Streaming Strummer copy with master volume reduced from 0.565 to 0.5. The other 1,034 parameter values matched. We saved, reopened and reconnected, then changed track solo and saved with the editor closed. Both embedded settings with the test name still contained the enabled first crossfade.

We opened and closed the Alchemy window without asking for a patch export. After restoring solo and saving, the first embedded setting had the flag off. The second retained it. A subsequent independent export confirmed it was off. This locates the change in the saved data. It does not establish the live engine state before the editor opened. We inspected the disposable project files read-only.

**Loop length and mode.** We tested the original coincident endpoints and a one-second interval ending at the same position, each with loop mode 0 and 1. All four lost the flag. Only the flag changed among exposed parameters. The four bounces for the one-second interval matched sample for sample at −34.443 dBFS RMS, peaking at 100 Hz. The Sampler element was inactive. [Apple’s waveform editor guide](https://support.apple.com/guide/logicpro/zone-waveform-editor-lgsie916f66a/mac) describes when Loop XFade is audible and how coincident endpoints can represent a sustain point. Moving a marker changes the patch and is not a repair.

### Loop endpoints and long marker tables

**Loop endpoints.** Logic can move a legacy loop onto sample frames. When a time changes, Conductor checks it against that zone’s decoded sample rate. The start can shift by at most one frame in either direction. The end can move forward by up to two frames. A changed endpoint between frames or without a decoded rate fails verification. Matching the warp and slice tables alone is insufficient.

These bounds come from Logic 13.0.1 exports on the Mac mini. They allow more than one possible conversion. Where available, Conductor also requires the measured sound fingerprint. Other presets still lack proof of the exact converted times.

**Blacksmith.** Logic expanded a repeated time of 0.9708882 seconds in the second zone to frames 42,816 and 42,817 at 44.1 kHz. The other three zones kept their original endpoints. The first Swift test for a change of exactly one frame exposed a rounding error. Subtracting the positions in frames fixed it. The revised test also rejected the wrong rate, a missing rate, half-frame endpoints and a three-frame extension.

**Musical Box.** Logic expanded repeated loop times to adjacent frames in 10 of 12 zones at 44.1 kHz. Both presets retained their complete sound fingerprints, sample identities and routing after reopening and reconnecting. The new fingerprints were added after these live loads.

To test the saved exports, set `CONDUCTOR_ALCHEMY_FRAME_EXPORTS` to the directory holding `blacksmith118.acp` and `musicalbox118.acp`. Run `swift test --filter alchemyMarkerFrameExports`. The test checks the 11 frame conversions and changes both linked tables together. It also verifies that the control comparison rejects a cutoff edit and that the sound fingerprint changes.

**Longest marker tables.** Sweet Bell and Pluck Me account for all 58 zones with 507 markers. The next longest list has 88. Both presets use the same zone files and key ranges. They expose 1,302 parameters each, with 13 different values and different routing. Each retained its own sound fingerprint, source digests, routes and MIDI notes after reopening and reconnecting.

In both exports, Logic preserved all 507 times and offsets per zone and selected indices 0, 110, 305 and 506 for the warp table. Each export matched only its own revision among the 24 Keyboard entries. Conductor rejected the 46 other pairings. Moving the first zone’s loop end to 1.8 in both tables preserved their link and the media digests. Conductor rejected both altered copies.

To check the two presets, export them from Logic as `sweetbell118.acp` and `pluckme118.acp`. Set `CONDUCTOR_ALCHEMY_KEYS` to that directory and run `swift test --filter alchemyKeyboardMarkerExports`.

**Preset substitution.** The Mac mini compared all 458 revisions with three independent native exports. Another Time-Lapse, Arp Voyage and Coal Scuttler each matched once. All 1,371 other pairings failed. For each of the three exports, we changed each of the 45 voice settings, six routing settings and ten other controls one at a time. The control comparison alone caught all 183 changes with the source media unchanged. The original test relied on the full fingerprint to detect cutoff changes. The [cutoff comparison](#factory-filter-cutoff) now checks those values independently.

**Beyond Overdrive Lead.** The first load stopped at `factory_readback_mismatch`. Logic 13.0.1 converted filter 2 resonance from 0 to 1. The independent export and reopened patch agreed on 1. Conductor expects that conversion only for this exact v163 revision with filter type 36 and the measured sound fingerprint. Values of 0 and 0.5 failed the corrected check. All 458 control signatures remained distinct after the correction.

**Paired values.** Eight rows in seven installed files contain two numbers without a modulation count. Conductor returns recognised pairs in `read_only_pairs` and excludes those controls from `parameters` and `route_destinations`. A malformed or unknown pair still stops the read. Crypt Crawlers preserved both level and pan pairs on source C after reopening and reconnecting. A scalar write to the paired grain density on Atlantean Bells returned State C before writing. The next native read matched the exact snapshot and both values. All eight pairs survived reopening. Replacing either a filter or an EQ pair with just its first value can leave a valid patch. The factory comparison rejected all eight such changes independently of the full sound fingerprint.

**At The Ruins.** The first load reached Logic but returned State B. Source A has two values in the stretch field without a modulation count. Conductor now preserves that pair and excludes it from scalar edits. After reconnecting, a fresh read recovered the loaded setting. All 938 controls and the sound fingerprint matched after reopening. The recovery bounces measured −40.327 and −40.507 dBFS RMS. A separate load from an initialized instrument passed native verification.

**Repeat the checks on a Mac.** Use Logic’s Save A Copy As command to export the three reference presets as `Another.acp`, `Arp.acp` and `Coal.acp` respectively. Keep companion files alongside them. Set `CONDUCTOR_ALCHEMY_FIXTURES` to that folder’s absolute path. Set `CONDUCTOR_ALCHEMY_GUITAR` to the absolute path of a separate Beyond Overdrive Lead export. For the longer lists, export Aquaponics and At The Ruins as `aqua118.acp` and `ruins118.acp`. Set `CONDUCTOR_ALCHEMY_MARKERS` to their folder. From the repository run `swift test --filter 'installedAlchemy|alchemyLongMarkerExports|alchemyInstalledMarkerInventory|alchemyMarkerProjection|alchemyMarkerSnap'`. The export checks run only when their variables are set. The installed-media audit took about five minutes in a debug build.

For the paired-value checks, set `CONDUCTOR_ALCHEMY_PAIRS` to a folder containing the following native exports and run `swift test --filter 'alchemyInstalledPairs|alchemyExportedPairs'`.

- **At The Ruins** · Source A stretch · `ruins118.acp`
- **Crypt Crawlers** · Source C level and pan · `crypt118.acp`
- **Atlantean Bells** · Source A grain density · `bells118.acp`
- **Kaleidoscope Skies** · Source A pan · `skies118.acp`
- **Aquatic Resonator** · Filter 1 drive · `resonator118.acp`
- **Ashes Of Time** · Filter 2 cutoff · `ashes118.acp`
- **Mystic Stringed Pluck** · EQ low band width · `stringed118.acp`

### Reopened presets

[Browse all 458 factory and bundled presets](alchemy-factory.md), including those awaiting native checks.

[See the recall and audio results by category](alchemy-reopened.md). Each entry identifies the installed version and the result of the bounce comparison.

[Legacy preset checks](alchemy-legacy-recall.md) explain the conversions found in [version 162](alchemy-legacy-recall.md#version-162) and [version 163](alchemy-legacy-recall.md#version-163), with the independent exports and commands for testing each version.

**Check the evidence behind a result.** The [factory pair records](alchemy-factory-evidence.jsonl) contain the preset revision, sound fingerprint, hashes of both independent Logic exports and both PCM streams, and the measured levels and frequencies. The index checker recomputes the audio comparison and verifies the reported result against the native revision. It rejects missing sessions, duplicate entries, reused export hashes within a pair and changed pass labels. The hashes let us compare retained files without publishing audio, presets or private paths.

The [65 earlier results](alchemy-factory-carried.jsonl) retain their outcomes from [the prior qualification record](https://github.com/ion-cascade/conductor/blob/be7f2d2b86fcf3466d0746c1f0aed0a900b19ec3/docs/conductor/alchemy-reopened.md). They predate the full session reports. Their original outcomes are checked separately. A new measured pair can supersede one of these results without changing its history.

**Update the index.** Record the [native result](alchemy-reopened.md) and its verified fingerprint. Save the pair checker’s JSON output as `pair.json`, using both native exports and all six session logs as shown below. On the qualification Mac, run the following command to add the record and refresh the index and guide summaries.

```sh
python3 Scripts/check-alchemy-coverage.py --installed --update --record pair.json
```

Supply additional reports after `pair.json` to record a batch. Keep failed comparisons in the index. Run with just `--installed` to check the current records and installed library without writing.

## Two native sources on Source A pan

We set oscillator phase to zero on the initialized patch and played eight notes at pitch 48 and velocity 80. Each route used depth 1. After each change we saved, reopened, reconnected and checked a fresh native copy against the edit. All 938 parameter values and the other routes stayed fixed.

**Hard right.** With `native.5.0` both bounces had identical PCM. The left channel was silent and the right gained 3 dB against the centered reference. The factory comparison rejects silent channels. The dedicated pan test requires silence on the left and checks the right waveform against the reference on every note.

**Variable pan.** With `native.5.11` six notes went fully right before reopening and two afterward. The audio differed, with RMS levels of −26.769 and −26.778 dBFS and a 130 Hz dominant band in both. Both passed the stereo comparison. This test cannot establish why Vocal Percussion failed its factory comparison.

Removing the last route restored the reference fingerprint and exact stereo PCM. Run `python3 Scripts/check-alchemy-native-pan.py DIRECTORY` with NumPy and the six private Echo sessions and bounces to check the sequence. Set `CONDUCTOR_ALCHEMY_NATIVE_PAN` to the independent Logic export directory for the Swift comparison.

## Master pan and modulation

Across 458 installed revisions, 427 had a plain master pan value, 30 had one modulation route and one had two. The old comparison skipped all 31 modulated values. Conductor now compares the entire master pan row and its indented routes, including modulation applied to the depth of another route. The arpeggiator’s step values use the same name in a different section.

**Master pan conversion.** Logic changed the master pan source from ID 8 to 11 for two installed revisions, Vocal Percussion and [Fractal Chimes](alchemy-reopened.md#arpeggiated). Conductor requires the original type 5 route with map 0 and depth 1, the exact installed revision and the measured native sound. It compares the other 29 modulated pan routes directly.

The first Fractal Chimes load returned `factory_readback_mismatch`. Independent exports before and after reopening showed the same conversion. The updated matcher rejected copies with source 8, source 10 or depth 0.5. A fresh load passed native verification, independent recall and paired audio checks. [Vocal Percussion](alchemy-controls-recall.md) still fails audio comparison.

**Steam Reese.** We played eight half-second notes at pitch 48, velocity 80, one per second at 120 BPM. The factory sound passed the [audio comparison](#what-the-audio-checks-measure) on reopening. Changing only `master.pan` from 0.5 to 0.2 moved the left channel from 2.86 dB below the right to 5.97 dB above it. After saving, reopening and reconnecting, the left channel remained 5.73 dB above the right. The two independent Logic copies differed only in their names and pan rows.

**Failed audio check on the edit.** The two edited bounces measured −27.282 and −27.359 dBFS RMS. Both contained strong 30 Hz and 70 Hz bands. The 30 Hz band led by 0.233 dB before reopening and trailed by 1.426 dB afterward. That 40 Hz change exceeds the 10 Hz limit. Resetting pan to 0.5 restored the original sound fingerprint and put the left channel 2.80 dB below the right. The reset also failed the peak check against the original, with 70 Hz ahead of 30 Hz by 2.102 dB. The cause remains open under [#78](https://github.com/ion-cascade/conductor/issues/78).

**Prismatic Bell.** LFO 5 and LFO 7 drive pan. Macro 6 controls both depths through different modulation maps. The first load returned `factory_readback_mismatch`. We took a fresh reading before doing anything else with the patch. The pan routes matched. The discrepancy came from the sample markers.

Across all 21 zones, Logic retained the five installed warp points and wrote four new slice points. The two independent copies taken before and after reopening differed only in name and browser tags. Conductor checks this revision against both the calculated slice positions and the exact measured sound fingerprint. Changing a slice offset or a nested route depth fails verification.

**Fresh load and edit.** After the fix, we initialized Alchemy and loaded Prismatic Bell again. The sound matched the first independent pair, which measured −37.994 and −37.354 dBFS RMS. The new bounces passed at −38.070 and −37.920 dBFS RMS. Changing only `master.pan` from 0.5 to 0.7 put the right channel 6.04 dB above the left and 6.33 dB above after reopening and reconnecting. The edited pair passed at −36.984 and −37.361 dBFS RMS. Independent copies differed only in file name and pan. Resetting pan recovered the original fingerprint and passed at −38.743 dBFS RMS. All seven bounces peaked at 260 Hz. The paired recordings differed at the sample level.

**Reproduce the comparison.** On the qualification Mac, set `CONDUCTOR_ALCHEMY_PAN` to the directory containing independent Logic copies and run `swift test --filter independentPanCopies`. Use `dfsteamback118.acp` and `dfsteampanback118.acp` for Steam Reese at 0.5 and 0.2. Use `bellrefusal118.acp` and `bellafter118.acp` for Prismatic Bell before and after reopening. Use `dfbellpanback118.acp` and `dfbellpaneditback118.acp` for the reopened factory and edited copies at 0.5 and 0.7. The repository excludes factory files and local audio.

## What the audio checks measure

Each pair contains two eight-second stereo WAV exports at 48 kHz and 24 bits. Both channels must contain audio and remain below clipping. The 1.17 comparison also checks a level difference under 1 dB, a dominant frequency difference of at most 10 Hz and a spectral centroid ratio within 15% of unity over the first four seconds.

**When the strongest band changes.** The [pair checker](../../Scripts/check-alchemy-factory-pair.py) reports `peak_context` on a failed frequency comparison. It measures how far below the peak the other render’s strongest band sat, using the same 10 Hz bands and first four seconds. Zero power gives a null relative level. This diagnostic does not change the pass criteria.

We rechecked seven retained pairs against their original PCM hashes and metrics. Both bands were present in every pair. For Marching Forward, 30 Hz led 60 Hz by just 0.36 dB initially. After reopening, 60 Hz led 30 Hz by 0.50 dB. These observations alone cannot establish a change in tuning or its cause. **All seven comparisons still fail.** Each cell shows the peak frequency and its lead over the other band.

| Preset | Before | After |
| --- | ---: | ---: |
| Arp Psychedelic Chord (Controls) | 70 Hz, 0.98 dB | 130 Hz, 3.42 dB |
| Chrysalis | 840 Hz, 0.84 dB | 130 Hz, 1.62 dB |
| Distant Battle Horn | 110 Hz, 0.70 dB | 160 Hz, 4.86 dB |
| Fractal Strum | 130 Hz, 0.98 dB | 70 Hz, 1.60 dB |
| Gothic Bells | 3,190 Hz, 1.17 dB | 910 Hz, 1.10 dB |
| Marching Forward | 30 Hz, 0.36 dB | 60 Hz, 0.50 dB |
| Vocal Percussion (Controls) | 1,030 Hz, 1.30 dB | 1,050 Hz, 1.87 dB |

**Recheck a factory pair.** For the Conductor Echo fixture, use Python 3 with NumPy. Each render log must contain the four MCP exchanges for initialization, session inspection, MIDI readback and export. Keep the original WAV names from the capture, each named after its export directory. For responses containing `read_only_midi_extensions`, also supply `--native-exports first.acp reopened.acp`. The checker compares both full sound fingerprints and 22 fields covering eight MIDI settings, five performance settings (including the modulation wheel assignment), four spectral settings and five source or morph settings. When the response includes `read_only_saved_settings`, it also checks 46 numeric values and three presence indicators against each export. For Controls recall, `--controls-exports` supplies the same two files. Run this from the repository root.

```sh
python3 Scripts/check-alchemy-factory-pair.py \
  load.json initial.jsonl initial-123.wav \
  reopened.json reopened.jsonl reopened-456.wav
```

The check requires a verified factory load, a fresh native read with new references, a known sound fingerprint and the matching eight pitch-48 notes. It distinguishes Boolean values from numbers and rebuilds the sample digest from the ordered source digests. Only revisions listed without external media may omit that digest, and both reads must show empty sample and source tables. It checks the export range, filename, size and peak before comparing audio. A sample at either PCM24 limit fails the check. The session logs below establish solo status and the project close.

**Drifting Choir failed both exports.** Logic preserved 1,723 parameters and 35 routes across reopening. Both eight-second renders had identical PCM but peaked at only −67.865 dBFS. The exporter flagged both as near-silent. To audit that failure, add `--near-silent`. The checker requires two terminal near-silent results with no other verification reason and returns exit code 1. The standard check refuses these exports.

**Attack test.** Changing only `performance.attack` from 0.693 to 0 changed the active `_EnvAtt` row. The edit survived reopening and reconnecting. Restoring 0.693 recovered the original sound fingerprint. The fresh baseline, edit, reopened edit and reset all produced the same near-silent PCM as the original pair. Changing this control alone did not resolve the failure with the eight half-second notes.

**Check the session records.** For a direct load from an initialized instrument, append the following option to the command above. Use the six additional MCP logs from the same run, in this order.

```sh
--session-logs solo-on.jsonl load.jsonl cycle.jsonl ready.jsonl read.jsonl solo-off.jsonl
```

The checker verifies the lead’s solo transitions at the start and end of the batch. It compares the saved native responses with the load and read logs, checks the saves and orders all eight session captures. Logic acknowledges close and open without native verification. The next inspection must show the same project path with a new reference and a later project epoch. The logs cannot rule out an intervening manual change.

**Independent Bass copies.** Set `CONDUCTOR_ALCHEMY_FACTORY_COPIES` to the directory containing these Logic exports and run `swift test --filter AlchemyFactoryCopyTests`. The test compares each copy with its installed revision, then changes the arpeggiator level in a temporary copy. The observed source identities must stay unchanged and the altered sound must fail verification.

| Preset | Initial copy | Reopened copy |
| --- | --- | --- |
| Aquifer Blockage | `bx120araw118.acp` | `bx120arawback118.acp` |
| Bamboo Slurp | `bx120braw118.acp` | `bx120brawback118.acp` |
| Crypt Bass | `bx120craw118.acp` | `bx120crawback118.acp` |

A mixed bounce includes another instrument in the opening bar. The separate control bounce was silent from two seconds onwards. A lead-only interval helps diagnose a mixed comparison but does not override a failed check. Changes in generated audio require investigation even when every exported control matches.

**Random Phrase remains open.** The 70 Hz and 130 Hz bands appeared in all four renders. In the first render 70 Hz led by 1.25 dB. After reopening, 130 Hz led by 1.48 dB. Two unchanged controls also peaked at 130 Hz. The change in the dominant peak fails the comparison.

**Kaleidoscope Skies remains open.** The first solo bounce peaked at 130 Hz. After reopening, three consecutive renders peaked at 260, 390 and 530 Hz without another project change. After a second reopen they peaked at 130 and 400 Hz. MIDI, source identities, routing, the sound fingerprint and the two values for source A pan matched. The level ranged from −39.257 to −30.554 dBFS RMS. Variation also occurred within one session. Its cause remains unconfirmed.

**Kaleidoscope Skies control test.** Two consecutive factory renders peaked at 260 and 750 Hz without reopening. We changed only `lfo.6.waveform` from `Basic/Random Glide` to `Basic/Sine`. This LFO modulates filter 2 cutoff. Independent exports confirmed the edit before and after reopening. All 1,137 parameters, the source A pan pair and the routes matched across the reconnect.

The edited renders peaked at 4,170 and 530 Hz before reopening and 130 and 270 Hz afterwards. Restoring Random Glide recovered the factory sound fingerprint and produced a 760 Hz peak. Changing LFO 6 alone did not stabilize the audio. We kept the original comparison limits.

**Mystic Stringed Pluck remains open.** The original pair measured −45.607 and −44.599 dBFS RMS. Both peaked at 260 Hz, but the 1.008 dB difference exceeded the limit. Two further renders in the same session peaked at 260 and 450 Hz. The sound fingerprint, MIDI, routing, media and EQ pair matched after reopening.

In a disposable copy, we changed only `source.b.granular.random_time` from 0.275 to 0. All other 985 parameters and the EQ pair stayed unchanged. Two renders before reopening and two afterwards measured −43.946 to −43.947 dBFS RMS. All four peaked at 260 Hz. Restoring 0.275 recovered the original sound fingerprint and produced a −45.088 dBFS RMS bounce peaking at 450 Hz. Random grain timing appears to contribute to the variation. This experiment changes the sound, so the original failure still counts.

### Tools Of Construction grain timing

The factory solo peaked at 11,610 Hz before reopening and 7,910 Hz afterwards. A repeat in the same session peaked at 7,920 Hz. All 1,834 settings, 22 routes, source digests and the full sound fingerprint matched.

We changed only `source.a.granular.random_time` from 0.03 to 0. The first and reopened bounces both peaked at 8,860 Hz and passed the comparison. A second bounce before reopening peaked at 7,730 Hz. Across the four bounces with timing at zero the level ranged from −32.408 to −31.400 dBFS RMS. Disabling random grain timing alone did not make the sound repeatable. Restoring 0.03 recovered the factory sound fingerprint. The next bounce peaked at 12,260 Hz.

The independent Logic exports of the factory and reopened edited patches differed in the expected sound setting. Both retained the original media and the read-only root key of −1 in zone A61. To check both exports, save them as `toolstest118.acp` and `toolsfixed118.acp`, set `CONDUCTOR_ALCHEMY_TOOL_GRAINS` to their directory and run `swift test --filter factoryGrainTimingPreservesOutlierZone`.

### Mud Flats grain controls

The earlier factory comparison failed at 290 and 270 Hz. A fresh pair passed at 3,080 Hz on both renders. Both pairs used identical MIDI, sample identities, routes and sound fingerprints. The 867 previously reported values agreed with the current readback of 947 parameters. The strongest of the 270, 290 and 3,080 Hz bands changed between renders. All three were within 2.25 dB of the peak in each of these four bounces.

We [changed one grain control at a time](alchemy.md#check-random-grain-timing-and-pan) on source A.

- **Timing off, pan at 0.915.** Both solo bounces peaked at 510 Hz. Levels were −46.529 and −46.645 dBFS RMS.
- **Both off.** Two bounces and a third after reopening and reconnecting peaked at 510 Hz. Levels were −47.498, −47.499 and −47.498 dBFS RMS.
- **Timing at 0.335, pan off.** Peaks moved from 600 to 240 Hz in consecutive bounces. Levels were −47.885 and −47.908 dBFS RMS.

With both values at zero the first and reopened bounces had identical PCM. The intervening repeat differed. The independent export matched the two edits. Restoring both values recovered the original sound fingerprint and yielded a peak at 730 Hz. Random timing appears to contribute to the variation. The factory audio failure remains open.

Set `CONDUCTOR_ALCHEMY_GRAINS` to a directory containing the previous and fresh factory exports (`mud118.acp` and `wetmud118.acp`) plus the reopened edit (`mudboth118.acp`). Run `swift test --filter granularTimingAndPanMatchIndependentExports` with the reference library installed.

## Round robin playback

On the Mac mini, four samples played in the requested order twice. After saving, reopening and reconnecting through a new relay, the project, track and instrument references all changed. The new native export matched the sound fingerprint, 1,018 parameters, four routes, sample identities and order. Both eight-second stereo bounces contained identical PCM.

**Two groups.** Splitting and enabling `[1, 2]` in one edit reproduced the independently loaded reference. Reversing to `[2, 1]` played B, A, B and survived reopening with identical PCM. Conductor refused `[1, 1]` before writing and a fresh read matched the previous state.

**Disable and merge.** An empty order played both tones together on each note. Merging and restoring the key ranges and root reproduced the original single-group PCM.

**Three groups.** Order `[2, 3, 1]` played 330, 554.365 and 329.628 Hz on MIDI notes 48, 52 and 55. The new session matched all 1,014 parameters and the complete PCM.

**Four groups.** Adding the fourth group and setting `[4, 1, 2, 3]` played the expected first three tones before and after reopening. A separate eight-note project verified the fourth position and the return to the first.

For the eight-note check, use samples at 220, 330, 440 and 550 Hz with root 48 and overlapping ranges. At 120 BPM place eight half-second notes at one-second intervals from time zero, all at pitch 48, velocity 80 on channel 1. Native MIDI readback matched the retained import before its removal. The neighbouring track kept both notes. An initial solo request stopped when focus was unreadable. The test selected the verified region in the disposable project before continuing.

Bounce eight seconds at 48 kHz, 24-bit stereo, then reopen and repeat. The checker looks for 550, 220, 330 and 440 Hz twice in both channels and compares the complete PCM. For the three-note check, start the notes at 0, 4.5 and 6 seconds.

```sh
python3 Scripts/check-alchemy-round-robin.py --eight 4123 eight.wav eightback.wav
python3 Scripts/check-alchemy-round-robin.py 231 rotcycle.wav rotcycleback.wav
```

These checks cover two to four attack groups on simple Sampler maps. They do not qualify mixed start conditions, every factory sound or every possible overlap of key and velocity ranges.

## Sample group triggers
**What changed.** The [two-group example](alchemy.md#play-a-sample-on-release) uses a different sample for key release. The 456 installed files supplied 2,090 group rows, all with trigger 1, zero fade and polyphony 0. We tested another configuration in a disposable project. The reference was a separately prepared patch loaded into Logic and exported again. We could not identify the individual group menus through Accessibility.

**Playback.** Three notes played at velocity 80 and 120 BPM. Note 48 ended at four seconds, followed by notes 52 and 55. Only the first note fell inside both zones. With the release zone muted, the first difference from the full stereo render occurred at frame 191,985 and the last at frame 213,665. That puts the difference between 3.9997 and 4.4514 seconds at 48 kHz. The later notes did not trigger the release sample alone. Changing only the attack group fade from 0.1 to 0 changed 16,316 frames between frames 192,100 and 213,395.

**Reopen and reconnect.** A merge with the original key ranges restored the original PCM. Splitting the map through MCP reproduced the reference sound fingerprint and PCM. Reopening and reconnecting issued fresh project, track and instrument references. All 972 parameters, four routes, sample identities, the sound fingerprint and the eight-second stereo PCM matched.

**Refusals.** An exploratory patch with only a release group produced a silent bounce. That failed export remains excluded. An earlier hand-built pair omitted a start rule and Logic wrote a zero count. Conductor leaves that layout untouched. With the corrected map, requesting two release groups failed before a write. A second native read matched the prior patch. The Swift tests also reject disjoint key ranges, empty groups, malformed layouts and mixed start rules.

**Limits.** These checks cover the paired trigger behaviour and the stored polyphony setting. The three notes are sequential and do not test voice stealing. Turn rotation off before changing the group count. Group edits require Sampler mode. The controls are separate from the zone loop crossfade.

**Repeat the checks.** Set `CONDUCTOR_ALCHEMY_GROUPS` to the folder with the independent original and two-group exports named `grpbase118.acp` and `grpvalid118out.acp`. Run `swift test --filter AlchemySampleGroupTests`. For the bounces, run `python3 Scripts/check-alchemy-groups.py` with the seven stereo PCM24 WAVs in order — original, merged, independent two-group reference, MCP split, reopened split, muted release and final undo.

## Sample loop points
**Moving both points.** On a disposable copy of the [two-zone sampler](#sample-zone-loops), we moved the first loop from 1.0–1.4923076629638672 seconds to [0.5–1.125 seconds](alchemy.md#move-a-sample-loop). Logic’s independent export retained both times in its warp and slice tables. The edit and reopened bounce matched byte for byte. The earlier request with the end before the start was refused before writing. A fresh read showed no changes to either zone.

**Second zone comparison failed with the original release.** In both channels the first change occurred at frame 53,803. With `envelope.1.release` at 0.5, the final difference occurred at frame 216,313, about 6.5 ms after the next note started. The peak error during that overlap was two PCM24 counts.

**Shorter release.** At 0.2, the first changed frame was the same but the last was 214,241. Both channels matched exactly from the next note onward. This supports an overlapping release tail. The original comparison remains a failure.

**Precision and paths.** The first Swift check found that localized formatting lost precision in the saved endpoint. The revised encoder restored the exact original table. Copying the project also changed the stored source path and its fingerprint. The two project copies had matching controls, decoded media and baseline audio. We compared edits against the copy’s own fingerprint.

**Crossfade and reset.** With release restored to 0.5 and a 100 ms loop crossfade enabled, the second zone matched exactly. The reopened audio matched the edited bounce. The reopened state matched on 900 parameters and four routes. Restoring the original endpoints and disabling the crossfade reproduced the baseline audio byte for byte. The live run used the editable point pair. The next live run reported a 1.5 second exclusive upper bound for each zone through `loop_end_exclusive_seconds`.

**Reproduce the checks.** Set `CONDUCTOR_ALCHEMY_LOOP_PROJECT` to the original Fades project and `CONDUCTOR_ALCHEMY_POINTS_PROJECT` to the Points copy. Place Logic’s baseline, moved and crossfaded exports beside the copy as `ptbefore118.acp`, `ptmove118.acp` and `ptfade118.acp`. Run `swift test --filter alchemyLoopPoints`. For audio, put the eight stereo PCM24 bounces in one folder as `ptbase.wav`, `ptmove.wav`, `ptmove-back.wav`, `ptshort.wav`, `ptreference.wav`, `ptfade.wav`, `ptfade-back.wav` and `ptreset.wav`. Run `python3 Scripts/check-alchemy-loops.py --points FOLDER`. The recorded run exits 1 because the original release failed isolation.

### Isolating the two zones

**The second zone passed independently.** We kept the release at 0.5 and all three MIDI velocities at 80. Setting zone 1’s lower velocity limit to 81 excluded the first note. The two remaining notes matched byte for byte with the original loop, the edited loop and the reopened edit. Reset restored the complete baseline mix.

**The first zone’s release changed.** Setting zone 2’s upper velocity limit to 79 excluded both later notes. The last nonzero frame moved from 213,699 to 218,342. The isolated second zone first produced a nonzero sample at frame 215,754. The edited tail overlapped that audio in both channels.

**The edited sum failed exact comparison.** Adding the isolated PCM24 prints reproduced the original mix exactly. The edited mix differed from the sum on 2,199 frames per channel, all during the overlap. The largest difference was two counts. These results rule out a change to the isolated second zone on this fixture. They do not establish how Logic processes the overlapping voices.

Run `python3 Scripts/check-alchemy-loops.py --separate FOLDER` with `ptbase.wav`, `ptmove.wav`, `tailbase.wav`, `tailmove.wav`, `peerbase.wav`, `peeredit.wav`, `peeredit-back.wav` and `sepreset.wav`. The command checks the isolated second zone and reset first, reports both sums and exits 1 for the edited sum.

## Sample loop crossfades

We used [Loop XFade](alchemy.md#crossfade-a-sample-loop) on zone 1 of the two-zone sampler below. With loop mode 1, the first edit enabled a 50 ms crossfade. The second changed only its duration to 100 ms. After each save, reopen and reconnect, all 898 parameters and four routes matched. Each edited stereo bounce matched its reopened PCM exactly. The second zone matched the original from 4.5 seconds onward. Disabling the crossfade restored the original sound fingerprint and all 384,000 stereo frames.

The two durations first differed at frame 67,195 in both channels, about 1.400 seconds into the held note. The two enabled versions agreed throughout the first second. Enabling Loop XFade also changed playback before the loop. Phase changes in consecutive 100 ms windows from 0.1 to 1 second put the original near 219.989 Hz and both enabled versions near 220.000 Hz in each channel. That small pitch difference accumulated over the note. The exported CAF was byte-identical in all three cases. Switching the fade off recovered the original pitch. The cause inside Logic is unknown.

**Changing mode with a fade enabled.** The old validator accepted incompatible modes in a second request even though it rejected the same settings together. With a 100 ms fade active in mode 1, the corrected build refused a mode 0 request before writing to either zone. A fresh read matched the original sound. Mode 2 retained the fade. Turning the fade off and selecting mode 0 together also worked.

After each accepted transition we saved, reopened and reconnected. All 969 parameters, four routes, sample identities and the sound fingerprint matched the immediate result. Both stereo pairs matched sample for sample across reopening. The mode 2 audio matched the prior mode 1 recording with a 100 ms fade. The mode 0 audio matched the earlier one-shot recording. The two results differed from each other and both preserved the later notes in zone 2.

To compare the independent exports, set `CONDUCTOR_ALCHEMY_LOOP_TRANSITIONS` to the Fades project path. Keep `looporiginal118.acp`, `t122modeback118.acp` and `t122offback118.acp` beside it and run `swift test --filter alchemyLoopTransitionsAfterReopening`.

**Refusal.** A 600 ms request exceeded the loop length. Conductor refused the whole batch before writing, including the change to the second zone. A fresh native read matched the original.

**Repeat the check.** Use the two-zone fixture and the independent Logic copies `looporiginal118.acp`, `xfshort118.acp` and `xflong118.acp` alongside the project. Set both `CONDUCTOR_ALCHEMY_LOOP_PROJECT` and `CONDUCTOR_ALCHEMY_XFADE_PROJECT` to the full project path using the same capitalization as Logic’s exported sample references. An earlier check failed with different folder capitalization. Run `swift test --filter alchemyLoop`. Save separate bounces as `xfbase.wav`, `xfshort.wav`, `xfshort-back.wav`, `xflong.wav`, `xflong-back.wav` and `xfreset.wav`. Run `python3 Scripts/check-alchemy-loops.py --crossfades FOLDER` to compare them.

## Sample zone loops
**Held note test.** On the Mac mini in Logic Pro 13.0.1, we changed [the first zone’s loop mode](alchemy.md#loop-sample-zones) on the two-zone sampler map below. MIDI note 48 lasted four seconds, well beyond the two-second WAV. The final time in the exported marker tables was 1.5 seconds. Notes 52 and 55 started at 4.5 and 6 seconds in the second zone. We read all three notes back before each solo bounce.

**What changed.** With index 0, both channels were silent from 2.5 to 3.5 seconds. Index 1 sustained the tone at about −24.7 dBFS RMS. Index 2 produced identical audio to 1. Indices 3 and 4 each produced a different waveform starting at 1.485 seconds. Indices 5 and 6 matched 4 exactly. These four waveforms are specific to this map.

**After reopening and reconnecting.** All seven indices retained distinct sound fingerprints. Each independent Logic export matched the predicted edit across 878 parameters. Only the first zone’s `ZnLoopMd` differed from the original when the index changed. Both CAF files stayed byte-identical. Every bounce matched its immediate counterpart exactly and the audio from 4.5 seconds onward matched the original in every case.

**Longer release.** Two additional immediate bounces with `envelope.1.release` raised from 0.5 to 0.72 distinguished indices 1 and 2. Their first differing frame came 440 ms after note-off. The tail overlapped the next note, with differences through 6.766 seconds. Restoring index 1 and release 0.5 reproduced the original fingerprint and PCM exactly. We used this envelope for the second-zone isolation check.

**Invalid edit.** A batch combining index 7 on zone 1 with index 0 on zone 2 failed before writing. A fresh read confirmed both zones still held their original values for that batch.

**Repeat the audio check.** Place the original `baseline.wav` and each pair of immediate and reopened bounces (`loop0.wav`, `loop0-back.wav` through `loop6.wav`, `loop6-back.wav`) in one folder. Run the [loop checker](../../Scripts/check-alchemy-loops.py) on eight-second stereo PCM24 files at 48 kHz.

```sh
python3 Scripts/check-alchemy-loops.py /path/to/bounces
```

## Sample zone fades

**Test map.** The [zone fade example](alchemy.md#fade-sample-zones) uses two generated mono WAVs at 48 kHz with source A morphing off. The first tone covers keys 44–51 at velocities 64–127. The second covers keys 52–60 at velocities 1–96. Both have the same input level. Three notes at velocity 80 produced baseline levels within 0.002 dB of each other. We measured stereo RMS from 100 to 800 ms after each note started.

**Key fades.** With the left width at 7 on the first zone and right width at 8 on the second, mode 1 reduced MIDI notes 48 and 55 by 6.41 and 4.81 dB. Note 52 was unchanged. The reopened PCM matched byte for byte. Switching only the two modes to 0 increased the reductions to 14.58 and 12.25 dB. Note 52 was still unchanged. The second key test was an immediate render.

**Velocity fades.** At velocity 80, a 32-step bottom fade on zone 1 and a 32-step top fade on zone 2 reduced all three notes by 9.03 dB in mode 1. After reopening and reconnecting, all 876 parameters matched the expected state and the PCM matched the immediate bounce exactly. Independent preset exports showed only two changed zone settings. Both exported samples retained identical audio files.

**Edge direction matters.** Logic 13.0.1 uses `ZnFadeT` for the low velocity edge and `ZnFadeB` for the high edge. Setting the opposite edges left the baseline PCM unchanged at velocity 80. With the limits moved to 79 and 81, the intended fades put every note one step inside its edge. The near-silence check rejected that bounce. We excluded it from the passes.

**Validation and reset.** Conductor refused a key fade wider than the zone, a velocity range too narrow for the active fade and mode 2 before writing. We read the unchanged patch after each refusal. Clearing both fades restored the project-local fingerprint and the original PCM.

**Project copies.** Logic copied the source WAVs into the project on save. The new file paths changed the patch fingerprint even though the files matched byte for byte. Read the current fingerprint after reopening before sending another edit.

## Morph crossfade

The [two-source example](alchemy.md#blend-two-sources) uses fixed-phase saw oscillators, hard left and right, at level 0.4 in mode `"2"`. Source A is on the left and B on the right. Sources C and D are off. We sent eight half-second notes at MIDI pitch 48 and velocity 80, one per second, to the soloed track. Conductor checked the MIDI before each eight-second, 48 kHz stereo PCM24 bounce.

**At the centre** (`x = 0.5`, `y = 0.5`), both channels measured 0.2500 of the isolated A level with `morph.ep_crossfade` off and 0.3827 with it on. The increase was 3.698 dB per channel.

**On the A–B edge** (`x = 0.25`, `y = 1`), the left and right ratios were 0.7500 and 0.2500 with the switch off, then 0.9239 and 0.3827 with it on. These measurements match a sine applied to each weight at the tested positions. They do not establish constant total power across the whole square.

**Controls.** With the switch off, the upper-left corner played A alone. The lower-left corner selected an inactive source. The export verifier flagged that file as near silent and all 384,000 stereo frames were zero. It remains excluded from the successful bounces. A numeric switch value submitted with an X change failed before writing. A fresh read confirmed the initialized sound was unchanged.

**Recall.** Both the centre with the switch off and the upper edge with it on matched the original edit after saving, reopening and starting a new relay. The 927 parameters, four routes and sound fingerprint matched, and each pair of bounces contained identical PCM. Returning to the centre with the switch on reproduced the first bounce. The initial centre check used an earlier name for the same native field. The upper-edge check and restoration used the final parameter ID.

The checker compares each channel with the left endpoint from 100 to 250 ms into every note. It requires the same waveform, level ratios within 0.01 dB and identical full PCM for the reopen and restoration pairs.

```sh
python3 Scripts/check-alchemy-morph-blend.py \
  centre-on.wav centre-off.wav centre-reopened.wav left.wav \
  quarter-off.wav quarter-on.wav quarter-reopened.wav restored.wav
```

**Factory verification.** All 456 installed settings contained one `EPXfade` value. Of those, 282 were on and 174 were off. Twenty independent Logic exports matched their installed settings. Toggling only this switch failed the control comparison in all twenty, before checking the full fingerprint. Run `swift test --filter factoryStepsMatchIndependentExports` with the same exports used for [factory readback](#factory-readback).

## Factory performance snapshots
When verifying a factory preset, Conductor compares the eight stored snapshots followed by the current performance. That includes each snapshot’s volume, macros, XY positions and envelope settings. An incorrect stored value can now stop recall even when the active sound matches and no complete sound fingerprint is available.

On the Mac mini, all 456 library presets and two bundled settings had 214 nonblank performance rows. In 304 files both copies of `SnapUpd` were off. Both copies were on in all 169 retained QA files examined, including the Logic 13.0.1 exports used below. Conductor requires that observed state on readback. On the installed side it also removes trailing spaces from labels, as observed on Power Drone and Water Jug Smack Bass. It keeps numeric values and native labels exact.

**Substitution checks.** Power Drone, Water Jug Smack Bass and Dimension Vortex matched their independent exports. Changing each performance row separately failed the bank comparison in all 642 cases. Changing only the final volume row failed the complete control comparison for all three sounds, before checking their sound fingerprints.

**Earlier load and reopen records.** For each of the 44 presets with measured sound fingerprints at the time of that audit, we matched the installed file digest to the original load and checked the sound fingerprint in both sessions. All 13,726 recorded numeric performance values matched the installed banks. Coal Scuttler’s two older records omitted remix rate. This comparison reuses the saved native readings and does not count as a fresh load or audio check.

To repeat the bank and substitution tests, set `CONDUCTOR_ALCHEMY_PERFORMANCE` to a directory containing the three original Logic exports as `powerdrone118.acp`, `jug118.acp` and `vortex118.acp`. Run `swift test --filter AlchemyFactoryPerformanceTests`. This verifies the installed layouts and retained exports. It does not establish live recall of every preset or enable editing of the update flag.

## Performance labels and locks

On the Mac mini, the [performance controls](alchemy.md#name-and-lock-performance-controls) added 52 fields to the fixed-phase envelope test sound. The original 796 parameters, routes, sample identities and fingerprint matched. We saved, reopened and reconnected after each edit. Each independent Logic export contained 216 performance rows, including the section header and blank lines.

- **36 rows changed** when we set eight macro names, four XY captions, four envelope labels and eight snapshot names, then disabled 12 automatic naming switches in the same edit.
- **16 rows changed** when we enabled all eight macro locks, four XY axis locks and four envelope locks.
- **21 rows changed** when we unlocked alternate controls, restored six names and their automatic switches, and set a 26-character snapshot name.
- **32 rows changed** when we restored the remaining settings. All 216 rows matched the original export.

A 27-character name and a multiline name were refused before writing. Fresh reads confirmed the original values, including the lock submitted in the same edit.

The XY captions and positions share native keys. Clearing both Y captions left the current pad positions and all eight sets of snapshot positions unchanged. Each edit and its reopened bounce reproduced the original eight-second stereo PCM byte for byte with the same three MIDI notes. These checks verify stored flags and labels. They do not establish how locks behave during a live drag across the transform pad.

## Map grids and envelope loops

**Initialized grid check.** The [grid example](alchemy.md#modulation) changed the first map from 0 and 0 to 1 and 34. All other 794 parameters matched. The original, edited and reopened bounces measured −25.152, −25.152 and −25.151 dBFS RMS. All peaked at 130 Hz. Both comparisons passed.

**Isolated loop check.** Starting from the initialized grid example, set `source.a.oscillator.phase` to 0. Route `mseg.1` to `master.pan` at depth 0.69. Set times to `[0, 0.125, 0.25]` and levels to `[1, 0, 0]`. Keep loop mode 2 and end point 1. Moving only the start from 1 to 0 raised the right channel’s level relative to the left from 0.252 to 4.589 dB. The edited audio was byte-identical after reopening and reconnecting. Returning the start to 1 reproduced the original PCM byte for byte.

**Refusals.** In the three-point test, Logic’s patch stayed unchanged when Conductor refused X index 30, Y index 7, end point 3 and a reversed range of 2–0. Each response reported `write_attempted: false`. Reusing the instrument reference after the Y refusal returned `stale_target_reference`. Fresh state matched the restored patch.

**Aquatic Resonator.** On the Mac mini, all 19 horizontal and 19 vertical grid indices survived editing, saving, reopening and reconnecting. We changed both axes on 14 maps, then changed X on maps 1–5 and Y on maps 10–14. The second edit left the other 987 parameters unchanged. Two settings returned to zero. An independent Logic export differed from the original in exactly 26 of 145 nonempty envelope and map lines. No curve points moved.

**Loop endpoints.** Three envelopes held four, five and six points. We changed their zero-based loop ranges from 2–2, 0–3 and 3–4 to 0–1, 1–4 and 0–1. All 1,003 parameters matched after reopening, including the six edits. Only the six endpoint rows differed in the independent export. Restoring the original ranges recovered the original sound fingerprint and level within 0.07 dB.

**Two audio comparisons remain open.** The same three MIDI notes and eight-second solo range were verified for every export. All peaks in this table were at 60 Hz. Both flagged pairs exceeded the 15% centroid limit.

| Aquatic Resonator edit | RMS before → reopened (dBFS) | Centroid before → reopened (Hz) | Result |
| --- | --- | --- | --- |
| Both axes | −44.975 → −45.027 | 491.043 → 559.421 | Passed |
| Separate axes | −44.986 → −45.040 | 593.070 → 471.263 | Failed |
| Three envelope loops | −41.254 → −41.190 | 471.088 → 573.985 | Failed |

Two more renders after the separate-axis edit measured 589.547 and 578.363 Hz without another edit or reopen. The cause of the variation is unresolved. The original factory-load test in the [reopened preset table](alchemy-reopened.md) covers a different operation.

## Step count checks

**Sequencer.** On the [additive patch](#additive-effect-slots), we routed sequencer 1 to master pan at depth 0.69. The first four values were 1, 0.2, 0.7 and 0.1, followed by twelve steps at 0.5. We [shortened all four rows](alchemy.md#change-the-number-of-steps) to retain only the first four steps.

The left channel was 7.2 dB louder than the right between 0.5 and 0.6 seconds in the original bounce. It was 4.6 dB louder in the shorter sequence, where the pan movement repeated every half-second. After reopening and reconnecting, all 864 parameters, routes and samples matched. The eight-second renders of the four-step version had identical PCM.

**Arpeggiator.** We inserted `Arp/Bouncing.arp` in pattern 1, set global mode to 1 and kept the first three steps of all nine rows. With the original 16 steps, amplitude moved from 1 to 0.223 to 1 and then 0.234. With three steps, the fourth beat subdivision returned to 1. From 375 to 500 ms the level rose from −41.85 to −35.97 dBFS RMS with the same MIDI. After reopening and reconnecting, all 873 parameters, routes, samples and the three-step PCM matched.

**Independent exports.** Run `swift test --filter resizedStepsMatchIndependentLogicExports` with `CONDUCTOR_ALCHEMY_RESIZE` set to the directory containing the additive starting patch `fxpitch118.acp`, the reopened sequencer `shortseq118.acp` and the reopened arpeggiator `shortarp118.acp`. This comparison uses the installed Bouncing preset.

**Validation.** Swift tests changed the last of 80 pattern records while preserving the first and all unused patterns. They rejected missing rows, unequal lengths, invalid values and attempts to resize the hidden seven-step record. Tests covered one and 128 steps in memory. The live tests covered 16 to four and 16 to three.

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

**Repeat the comparison.** Set `CONDUCTOR_ALCHEMY_RACK_COPIES` to the directory of the twelve independent Logic exports named in `rackRoutingMatchesIndependentExports`. Run `swift test --filter rackRoutingMatchesIndependentExports` with the installed Extreme compressor preset. This compares the complete expected sound at each step. The [factory check](#factory-readback) also rejects substitutions of any of the six routing values.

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

**Repeat at lower volume.** With both Fat switches off and `master.volume` at 0.6, 26 and 17 samples still reached full scale. At 0.2 the edit and reopen passed the [audio comparison](#what-the-audio-checks-measure). They measured −15.532 and −16.174 dBFS RMS and both peaked in the 660 Hz band. Sample peaks reached −0.024 and −0.087 dBFS. That leaves very little headroom. These renders varied between plays, so use the fixed-phase Slapback test above to isolate each switch.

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

## Native section inventory
The [downloadable section inventory](alchemy-section-coverage.csv) compares eight Logic 13.0.1 exports with the Swift parameter bindings. It includes Initialize, Another Time-Lapse, Arp Voyage, Coal Scuttler, Beyond Overdrive Lead and three test sounds covering granular, spectral and four-source additive synthesis. The parser found 1,517 distinct parameter IDs across those exports.

Of 636 distinct section and key pairs, 414 had a direct parameter for every occurrence, 41 varied by occurrence and 181 had no direct binding. **70 need individual review** under [#74](https://github.com/ion-cascade/conductor/issues/74). For current responses, the [saved settings](alchemy.md) check covers 67 values and three presence indicators. It never compares the contents of the two location fields or user data. Editing still needs separate checks, including performance time and octave. The 456 factory banks use `PerNum = 8` and both bundled banks use `PerNum = 7`. Both contain 214 rows. Conductor compares this value exactly. Its editing semantics remain unverified. A missing direct binding does not establish that Logic offers an editable control for that key. The [four source sends](alchemy-source-sends.md) each count once per patch. The other three occurrences are mirrored copies.

**What changes on export?** The [field comparison](alchemy-review.csv) covers all 458 installed files and the [34 pairs of legacy exports](alchemy-legacy-recall.md). It counts a repeated field as one ordered list per file and preserves the original decimal places. A field missing from a file contributes no value.

- Only 8 fields had multiple values across the installed files, including `PerNum` in the two bundled presets. Across the 34 initial exports, Logic set the legacy spectral noise gain flags for sources A, B and C in Old Dreams. All three flags were zero in the other 33 exports.
- Logic added 58 fields in every pair. Ten others kept their installed values. `Quality` changed in all 34 and `GuiMode` changed in five. Neither proves which editor tab is open.
- All 70 fields matched between each initial export and its reopened copy. This does not establish that the fields are writable.

After the two legacy Swift recall tests pass, run `python3 Scripts/check-alchemy-review.py DIRECTORY` on the same Mac and point it to the directory containing both sets of copies. The CSV records how many pairs kept, gained or lost each field. A difference after reopening takes precedence over those categories.

The other 111 keys without direct bindings include ten general metadata keys, fourteen structural keys and three file references. The remaining 84 have specific roles.

- Fifteen [legacy playback flags](#playback-compatibility) must match their saved sections. These values are read-only.
- `ExtraData` records an effect payload. All 1,483 effect instances in the 458 installed files stored `n/a`. Conductor compares these rows on recall.
- The 22 `LegacyMap` rows record [legacy effect slots](#legacy-effect-slots). Conductor checks these references on factory recall.
- Four zone rows store the sample offset and end, plus the two loop indices. The [marker tables](#morph-preset-markers) have two headers for warp and slice points. The six rows are checked on factory recall. Only [eligible simple loops](alchemy.md#move-a-sample-loop) expose an edit to the interior points. Other sample boundaries remain read-only.
- Two copies of `SnapUpd` must agree. The [factory performance check](#factory-performance-snapshots) verifies the value in both sections. Neither copy is a direct editing control.
- Three group fields describe the count, type and logic of the start rules. Conductor compares them during factory verification and checks round robin positions separately.
- Six browser fields record tags, search and column selections. Edits preserve all six. The sound comparison ignores the five search and column fields. For `Attribs`, it recognizes specific tag changes observed on reopen and keeps other tag differences significant.
- Two layout flags distinguish effect formats. Conductor binds the two spectral slots only with a single `LegacySpectralFX = 0` and reports modern additive slots only with a single `NewAdditiveEffects = 1`. Neither flag is an effect selector.
- Seven keys identify the filter version. Five select the main and source filter type lists for Fat. Two select the type tables for the delay filters and determine whether their Fat switches are available. Conductor preserves all seven.
- Twelve slot switches cover slots 5 through 16. These slots were empty across all five racks in all eight exports. Conductor binds a switch when its slot contains an effect.
- Two step counts change through `resize_steps`. Two curve headers describe the point arrays exposed under envelopes and modulation maps.
- Four device voice counts follow the global voice limit. Conductor caps them when reducing the limit and preserves them on source edits.

The comparison counts repeated rows separately. Of 12,641 top-level rows written as `key = value`, 8,263 start a parameter binding. Another 211 bindings start on rows without that syntax. The inventory excludes indented modulation records. These counts measure parser coverage. They do not prove native writes, numeric automation access or the coverage of other layouts.

To repeat the comparison on a Mac, set `CONDUCTOR_ALCHEMY_INVENTORY` to a colon-separated list of local version 166 ACP exports and run `swift test --filter alchemySectionInventory`. Keep stdout separate from build diagnostics. Each `ALCHEMY_FIELD` line gives the section, key, number of directly bound rows and number of other rows. The final CSV column records the review of those counts.

### Playback compatibility

**Performance header.** `read_only_performance` preserves five values from the saved performance bank. All 458 installed entries stored `PerCur = 0`, `PerOctav = 0` and `PerTime = 0.000`. We observed 22 distinct `PerModWl` values. The two bundled entries used `PerNum = 7` and the other 456 used `8`. The wheel setter covers 0–15. Of the 22 values in the library, nine remain read-only. These are 17–19, 21 and 23–27. The other four raw fields remain read-only.

**Modulation wheel.** The first experiment sent live CC1 through a temporary CoreMIDI source. The messages did not change the exported macro values. A second test used a MIDI region in a disposable project so Logic could export the events and render them offline. A test-only MIDI writer seeded the region. The candidate did the patch edits and bounces. The public note writer does not create arbitrary controller sequences.

The input was a 7.8-second note at pitch 60, velocity 81, channel 1 and 120 BPM. CC1 alternated between 0 and 127 three times. CC11 silenced the note at 6.4 seconds and restored it at 7 seconds. The [wheel checker](../../Scripts/check-alchemy-wheel.py) compares each MIDI file with the exact native export, checks the session logs and matches the stereo PCM against the centred and panned controls.

**Eight macro assignments.** Values 0–7 selected macros 1–8 respectively. In each test, only the selected macro modulated source A pan at depth 1. After reopening and reconnecting, all 938 values, routes, the sound fingerprint, the MIDI events and the spectral flags matched. The checker accepted all 16 bounces. Each wheel pulse dropped the left channel by more than 120 dB and raised the right by 3 dB. Both channels returned to centre when CC1 returned to zero.

**Assignment alone.** Leaving macro 1 routed to pan, we assigned the wheel to macro 2. The bounce matched the centred control sample for sample. Returning to macro 1 restored the panned audio exactly. The earlier eight-choice build refused index 8 before writing. A fresh read confirmed the patch was unchanged. Run `python3 Scripts/check-alchemy-wheel.py DIRECTORY` with the private Wheel Probe evidence and NumPy to verify the paired renders and both controls.

**Native wheel sources.** Targets 8–15 drove sources `native.6.8` through `native.6.15` respectively. All 16 bounces matched the panned control sample for sample. Each test used the same MIDI pulses before and after reopening. The initial probe used provisional labels for those IDs. The current API keeps the numeric names. Setting the first XY pad’s horizontal value to 1 produced the centred PCM. Setting the first transform snapshot’s corresponding value to 1 still produced the same centred PCM. Neither edit establishes a link between the panel control and source 8.

**Numeric route checks.** After switching to the numeric names, we repeated targets 8 and 15 through the MCP. Both native sound fingerprints matched the corresponding probes. Both reopened pairs reproduced the same panned PCM. The checker verifies 40 distinct bounces, including the earlier 16 macro bounces, two assignment controls, 16 new source bounces, two static controls and four endpoint retests. Nine observed wheel values remain outside the menu.

**Unsupported assignment.** On the expanded menu, index 16 returned `invalid_params` with no write attempted. A fresh native export matched the snapshot from before the refusal.

**Spectral noise gain.** `read_only_spectral_noise_gain` reports the four native extension flags in A–D order. Of the 458 installed files, 33 stored all four flags. Chiming Bells enabled C. The other 32 stored four zeroes. Conductor compares explicit installed flags exactly. When an older file omits all four, it checks the native layout and uses the full sound fingerprint where available. It never infers a missing flag from the spectral mode.

**Factory check.** Chiming Bells returned wheel index 3 and spectral flags `0, 0, 1, 0` in both independent exports. Its 1,034 values and 28 routes matched after reopening and reconnecting. The [solo comparison](alchemy-reopened.md#mallets) passed. This verifies the saved factory assignment. The separate pan experiment above tested the wheel’s effect on audio.

`read_only_compatibility` reports nine preset flags, two arpeggiator flags, two morph flags and two flags per LFO. Conductor also compares three values per source (`SMorph`, `SIntKSw` and `SPCorMd`). All 456 factory sounds stored the same three values across A–D. Their editing behavior remains under review. The separate `LegLogN` and `LegXfad` rows were absent from 56 factory files. Logic wrote both as `0.000` in the exported copies. Only an authenticated installed file may omit the complete pair. Conductor requires both values in order in native readback.

On the Mac mini, all 458 installed entries passed the layout check, including 1,592 LFO sections. We checked two independent exports each of Arcadia, Carrier Wave Goodbye, Guitar Machine Chaos, Metallic Percussion, Molecular Vibration and Splashy Keys. Changing one value at a time failed all 400 comparisons. This checks saved state. Metallic Percussion’s level difference remains unresolved.

**Power Drone.** The expanded comparison initially rejected the native copy. Logic cleared `LegAdGai` from 1 to 0. Both earlier native reads matched the full measured sound. Changing the exported value back to 1 fails verification.

**Endless Didgeridoo 04.** The first load returned `factory_readback_mismatch`. Both diagnostic exports showed the same change from 1 to 0. Conductor requires the exact installed revision and measured sound for each conversion. Changing either Didgeridoo export back to 1 failed verification. A fresh load matched all 1,019 parameters and 26 routes on reopening. Both solo exports peaked at 30 Hz and differed by 0.025 dB RMS.

**Cloud Chamber.** The first load failed verification. A fresh read and independent exports before and after reopening showed that Logic changed `LegAdGai` from 1 to 0. Both diagnostic renders peaked at 260 Hz. On the corrected build, a fresh load preserved 1,093 parameters and 29 routes after reopening and reconnecting. All 31 compatibility values matched the independent exports. The two new solo bounces differed by 0.196 dB RMS and both peaked at 260 Hz.

### Legacy effect slots

Each of the 458 installed revisions had 22 ordered entries, from `LegacyMap1` to `LegacyMap22`. A value of −1 marks an unused entry. All 1,469 assigned entries pointed to occupied slots in the first rack. In 40 cases the map number minus one differed from the current effect type. Reconstructing the map from type numbers would lose those assignments.

The Mac mini initially accepted a modified map during control comparison. Conductor now checks all 22 rows against the installed revision, including unused entries. The reader rejects missing, duplicate and reordered entries and references to empty slots. It leaves the layout intact during recall.

The updated check rejected 66 modified copies. We changed one entry at a time in Another Time-Lapse, Arp Voyage and Coal Scuttler. Each original still matched exactly one installed revision. To repeat the test with the [saved exports](#factory-readback), set `CONDUCTOR_ALCHEMY_FIXTURES` and run `swift test --filter installedAlchemySelectionAndIndependentReadback`.

## Voice priority and glide

In the Mac mini fixture, one Alchemy track played two chords with overlapping notes. The first chord used MIDI notes 57, 64 and 60 in that order. The second used 60, 53 and 57. The first note was the lowest in one chord and the highest in the other. This distinguished arrival order from pitch order.

**Reproduce the test.** Use a disposable project at 120 BPM. Initialize Alchemy and enable only its four sine oscillators, one per source. Set each source level to 0.5 and set `tune_coarse` to 0.375, 0.5, 0.625 and 0.75 for A through D. The octave separation lets each source be heard independently. Use this `notes` string with `record_sequence` at bar 1.

```text
57,0,3500,72,1;64,1000,2500,72,1;60,2000,1500,72,1;60,4000,3500,72,1;53,5000,2500,72,1;57,6000,1500,72,1
```

Solo the instrument and bounce bars 1–4 as an eight-second stereo WAV, 48 kHz, 24 bits, with no tail. Repeat after saving, reopening and reconnecting. At the default eight global voices, both renders contained all twelve frequencies when each chord was held.

Next enable per-source voices. Give each source one voice and [set its priority](alchemy.md#choose-which-notes-survive-a-chord) as shown below. The table gives the input note each source retained before the octave shift.

| Source | Priority | First chord | Second chord |
| --- | --- | --- | --- |
| A | 0 | 60 | 57 |
| B | 1 | 57 | 60 |
| C | 2 | 57 | 53 |
| D | 3 | 64 | 60 |

Both bounces reproduced these choices. When D alone had three voices, D retained all three notes while A–C kept their individual priorities.

The [WAV checker](../../Scripts/check-alchemy-voices.py) uses Python’s standard library. It checks six windows per channel, including each new note. Every expected sine must be present and their summed tone power must reach at least 95% of the measured power in each window. This ratio can slightly exceed one because of spectral leakage. This is a test for the specified fixture. Verify MIDI, patch state and the reopen separately.

```sh
python3 Scripts/check-alchemy-voices.py poly before.wav reopened.wav
python3 Scripts/check-alchemy-voices.py priority priority.wav priority-reopened.wav
```

**Glide.** We set all sources to one voice, priority 0 and portamento 0.2. Source A used glide mode 0. Sources B–D used mode 1. At 100 ms into the seven-semitone rise, A was still sliding from 110 to 164.8 Hz, with a measured peak near 146 Hz. At the same offset into the four-semitone fall it had reached 131 Hz. B was still moving in both cases, with peaks near 268 and 295 Hz respectively.

Both renders matched the measured rate and time behaviour across four transitions. The trigger indices 0, 1 and 2 persisted on the same patch. This pitch test does not establish how each trigger restarts an envelope or a sample.

### Global voice count readback

A change from eight global voices to one initially returned `native_setting_mismatch`. We read the instrument again before editing. The three requested controls had changed, and a separate native export showed four additional changes. Logic reduced `NmViPho3`, `NmViPho4`, `NmViPad1` and `NmViPad2` from 2, 3, 3 and 8 to 1 each.

Conductor now caps those counts when changing the global limit. Raising the limit leaves lower counts alone. It still compares the full patch after the write and refuses incomplete or ambiguous count sets. Source voice edits leave those rows alone.

**Testing the limit.** A fresh initialized patch on the corrected build passed the change from eight voices to one. Source A alone used a sine wave at level 0.4. We held 33 notes at velocity 60 on channel 1, starting MIDI notes 48 through 79 at 100 ms intervals from time zero, then adding note 80 at 5.5 seconds. All notes ended at 7.5 seconds.

With a single global voice and highest priority, note 79 gave way to note 80. Both bounces measured 784 Hz followed by 830.6 Hz. At 32 global voices with newest priority, notes 48–79 gave way to 49–80. Only the oldest pitch dropped out. Each case survived reopening and reconnecting.

With 32 voices on A and oldest priority, MIDI notes 48–79 stayed audible throughout both measured windows. The recovery below was required for the second bounce. Run the same checker with the matching pair of files for each setting.

```sh
python3 Scripts/check-alchemy-voices.py newest global.wav global-reopened.wav
python3 Scripts/check-alchemy-voices.py oldest source.wav source-recovered.wav
```

### Editor crash and recovery

**[Release blocker #80](https://github.com/ion-cascade/conductor/issues/80).** After reopening the 33-note source test, the MIDI read passed. Logic then aborted while opening the Alchemy window for the patch read. Conductor returned `editor_acquisition_changed`, reported no write and could not restore the UI. The crash stack included an accessibility action, plug-in window creation, SwiftUI layout and an AttributeGraph allocation failure. This request did not scan the Controls table. The cause remains unconfirmed.

The saved fixture reopened unmodified after relaunch. The first QA relay reported an unobserved project. After a relay restart, both tracks were identified. Without repeating the edit, all 33 MIDI notes, 792 parameters, routing and the patch fingerprint matched. The recovered bounce reproduced the original 32 pitches in both channels. Recovery leaves the initial failure open.

**Long-session retest with the 33-note fixture.** The same Logic process opened the saved source A patch twice before the [target resolution change](#detecting-a-host-exit) and twice after it, between 7 hours 49 minutes and 7 hours 54 minutes of uptime. Each pair included a project reopen and fresh relay. The test read the 33 notes before opening the editor. Each closing read reused its open editor at 100% zoom.

The first comparison stopped because the new reader exposes 135 additional fields. All 792 earlier values and the original fingerprint matched. We read the retained editor again and compared all 927 fields, four routes and the original fingerprint across both runs. The corrected build refused the previous instrument reference with `stale_target_reference` and no write before a fresh read.

All four bounces retained the expected first 32 pitches in both channels. Their PCM hashes differed. Logic did not abort. These two successful reopens do not establish the cause of the earlier crash and did not exercise large Controls tables. [#80](https://github.com/ion-cascade/conductor/issues/80) remains open.

### Controls after a layout change

**Delayed reads.** Logic can rebuild its Controls page after a menu selection or slider edit. Before reading those cells again, Conductor checks the row count, the continuous visible range and each requested row. The import mode and formant checkbox must both be visible when read together. The editor skips recentering when the required rows are already inside the page edges. These changes reduce exposure to offscreen cell creation. They do not establish the cause of the earlier crashes.

**Live edit.** In a disposable project on the Mac mini, we imported a 1.5 second, 330 Hz mono WAV at 48 kHz into additive source A with formant analysis off. The editor stayed open and returned to the same 100% layout after import and edit. Only `source.a.additive.level` changed, from 0.7943 to 0.5143. Both channels fell from −23.8585 to −35.1846 dBFS RMS. The first reopened render measured −35.1824 dBFS RMS. All three peaked at 130 Hz with the same three MIDI notes.

**First read refused.** After reopening, Conductor returned `alchemy_sample_mismatch` without writing. Logic’s project analysis matched the pre-close export byte for byte. Two independent exports after reopening matched each other. Five terminal values in the fresh analysis each moved down one Float32 step. All other payload bytes matched. The old comparison allowed at most two changes above 0.5.

**Counted timestamp runs.** For a non-formant additive project companion, the additional check requires the original WAV, managed asset and project copy. It checks the payload duration and up to five single-step decreases after separate counted runs of increasing timestamps on a 256/44,100 second grid. All changed runs must share the same terminal timestamps. Other bytes must match. The fresh analysis hash is reported separately. Explicit preset loads retain their original comparison.

**Reopened read passed after the fix.** A new QA bridge opened the saved project’s editor and matched all 881 parameters, four routes, source digest and sound fingerprint. The separate fresh hash matched both independent exports. A fourth bounce reproduced the first reopened PCM byte for byte. The pre-close and reopened PCM differ. Logic had been running for about 77 minutes, short of the uptime at the previous crash.

For the Mac test, keep the original WAV and managed analysis in place. Save a Logic copy before closing as `visibleedit118.acp`, then two after reopening as `visibleback118.acp` and `visibleagain118.acp` beside the project. Set `CONDUCTOR_ALCHEMY_VISIBLE` to the project’s absolute path and run `swift test --filter 'AlchemyProjectAnalysisTests|delayedControlsRequireTheLivePage'`.

### Opening and closing the editor

**Before Open.** After checking the selected track, Conductor reads the current windows again. If another editor or dialog appeared, the project changed or a known peer disappeared, the request stops before pressing Open. Simulated windows covered a late editor, an unidentified window, a missing project, a missing or replaced peer and a duplicated peer. A help tag alongside the expected project and peer was accepted.

**Open confirmation.** Conductor checks the transport again and verifies the Logic process before and after checking the selected track and windows. A failed accessibility press can still bring up Logic’s preference question. We observed that sequence on the Mac mini. Conductor can continue if it finds the newly presented, focused Controls preference alert with its suppression box unchecked and successfully selects No. A matching editor title alone cannot confirm a failed press. An unconfirmed Open stops without a second press or an attempt to close the window.

**After a write.** Use [the final write to close the editor](alchemy.md#finish-and-check-the-result). This avoids another Save A Copy As operation just to close. Keep the editor open during a series of edits.

**Live check.** With Logic running for over four hours on the Mac mini, we tested four separate final writes. Each began with a read that opened and retained the editor. Saving Dimension Vortex as a user patch, initializing, importing a 330 Hz WAV into sampler A and loading the saved patch each passed readback and closed that editor. Each write returned `editor_opened: false`, `editor_closed: true` and `editor_retained: false`. Window visibility changed intentionally.

The sampler read returned 879 parameters and the original WAV digest. Recall recovered all 3,367 parameters, 40 routes, sample identities and the original sound fingerprint. The immediate and reopened solo PCM both matched the original factory bounce exactly. After reconnecting, the first inspection found both tracks. The temporary WAV and user preset were removed after verifying their hashes.

This test finished at about four hours and 19 minutes of host uptime. The earlier abort occurred at about four hours and 50 minutes. The window check narrows the interval in which a second editor could appear. It does not establish the cause of the abort or resolve the separate Controls table failures.

**Long-running Logic session.** The first build refused Open at 4 hours 51 minutes of uptime when Logic presented its preference question. No patch write was attempted. We selected No, read the existing editor without requesting Open and verified the original sound fingerprint before closing the editor.

The corrected build opened the two-zone sampler editor twice in the same Logic process, at 4 hours 52 minutes and 4 hours 53 minutes. We enabled the 100 ms crossfade on the first zone and saved the project. After reopening and starting a fresh relay, all 969 parameters, four routes, sample digest and sound fingerprint matched. The reopened solo bounce matched all 384,000 stereo frames. Disabling the crossfade restored the original audio exactly. Each edit reused and closed its retained editor.

This session exceeded the previous abort’s uptime. It used a different patch and did not scroll Controls. Both [crash investigations](https://github.com/ion-cascade/conductor/issues/80) remain open.

### Detecting a host exit
**Secret Light host exit ([#80](https://github.com/ion-cascade/conductor/issues/80)).** Logic Pro 13.0.1 aborted on the Mac mini after 10 hours 47 minutes of uptime. The first bounce succeeded. After reopening and reconnecting, the project and tracks were available. Logic exited while opening the editor for `get_alchemy_state`. The main thread shows AttributeGraph table growth, SwiftUI layout, window placement and `CreatePluginWindowFromPlugID`. This identifies the call path. The cause remains unresolved.

Conductor returned `logic_host_exited` with `verified`, `write_attempted`, `safe_to_retry` and `ui_restored` all false. We relaunched Logic with the saved fixture, acknowledged the built-in audio notice and connected a fresh test relay. No load or edit was replayed during recovery. The new references, 1,192 parameters, 42 routes, source identities, sound fingerprint and eight MIDI notes were checked. The two renders peaked at 260 Hz and differed by less than 0.001 dB RMS. This was a recovery test. The crash remains a release blocker.

**Separate Secret Light run.** The fresh Logic process completed initialization, load, save, reopen, reconnect, native readback and both solo bounces without interruption. All 39 compatibility values matched both independent copies. The PCM differed, but both recordings measured −28.491 dBFS RMS to three decimal places and peaked at 260 Hz. The index uses this run for the preset result.

**Exit while restoring the session.** After 6 hours 35 minutes of uptime, Logic aborted while the test harness was restoring the original document. Both Hit Me bounces and the test project close had already finished. The main thread was reading SwiftUI accessibility children when AttributeGraph aborted during table growth. The report does not identify the caller or establish the cause. After relaunch, Logic used built-in audio for the session. The original document reopened unmodified and all 11 file hashes matched. We did not repeat the load. [Issue #80](https://github.com/ion-cascade/conductor/issues/80) remains open.

**Exit during project opening.** After 7 hours 13 minutes of uptime, Logic aborted while handling an Open Documents event for a saved test project. The test harness used Launch Services directly. The relay and slider reader had not started for that visit. The crash report shows an AttributeGraph allocation failure, but it does not establish what caused it. After relaunch, the original project opened unmodified and all 11 file hashes matched. Logic reported a switch to built-in audio.

**If Logic exits during `project.open`.** When Conductor observes the original process exit after Launch Services accepts the open, it reports `logic_host_exited` and discards stale document and dialog state. A matching path from a new process cannot confirm the original open. If verification fails without a confirmed exit, Conductor still drops the old project data. Check which project is open and request fresh references before continuing. Conductor does not retry the open or close a different document.

Mac mini tests used a disposable child process and simulated document replies to exercise exits before verification, during verification and during the fallback path read. They check Conductor’s response to host loss. Preventing the Logic abort remains open under [#80](https://github.com/ion-cascade/conductor/issues/80).

**Process lifetime.** On the Mac mini, a disposable child exited while its process ID was still present. The previous detector reported it as running. The updated detector recognized the exit before the parent collected the child. Both builds recognized the live Logic process. This test isolated a recovery defect without crashing Logic. The cause of the Alchemy abort remains open.

Conductor checks the process ID and start time before acting on the editor. If Logic exits during cleanup, the result reports `logic_host_exited` and `ui_restored: false`. An attempted write remains unverified. Reopen the saved project and read fresh project, track and instrument state before deciding whether to edit again.

**Exit while resolving a track.** A failed project or track lookup could return before Conductor had recorded which Logic process owned the request. Conductor now records the process identity before that lookup and checks it again on failure. A different process cannot take over the operation.

A Mac mini regression used a disposable child process and an unavailable target registry. While the process was alive, the ordinary refusal remained intact. When the process exited immediately after identification, Conductor returned `logic_host_exited` with `write_attempted`, `safe_to_retry` and `ui_restored` all false. The 36 focused dispatch, host and panel checks passed.

**Exit during a refusal.** Conductor records the host before checking the Alchemy slot and checks again after preparing a refusal or an unverified write result. In a Mac mini regression test, a live child process preserved the original refusal. After the child exited, both responses reported the exit and cleared the restoration claim. Only the attempted write retained state B. The test did not force Logic to quit.

**Window visible before process identification.** A Mac mini regression simulated a visible project while the initial process lookup returned no identity. The old poller read the project and returned a session capture. The corrected poller left the cache and reference epoch unchanged and refused inspection until it could identify the host. With the test process identified, the same poller read the fixture on the next refresh. This check covers startup timing. It does not prevent Logic from aborting while constructing the editor.

**Exit during session inspection.** The bridge checks the host again after waiting for the inspection slot, before accepting the session data and after preparing references. When the original process exits during inspection, the bridge retires its references and clears the cached document before returning `logic_host_exited`. The response retains the history of any attempted navigation and cannot claim that the old window was restored.

The Mac mini regression used a disposable child process as the monitored host. It exited during the window check. The previous build returned a capture and retained the old project and track references. The corrected build refused the capture and removed both references and the cached document. In the control case the same window check failed while the process stayed alive. The host monitor kept its bindings. This test did not terminate Logic.

**Live reference checks.** After reopening the two-zone sampler project and starting a fresh test relay, we submitted the old project, track and instrument references one at a time. Each returned `stale_target_reference` with no write attempted. The last check used the new project, track and snapshot with only the old instrument reference. Fresh reads matched all 969 parameters, four routes, sample digest and the original sound fingerprint.

**Exit at file confirmation.** The Mac mini tests used a simulated file panel and a real disposable child process. The original build could still press Open after the child exited during the final media check. If the child exited during a press, the panel could report success or attempt Cancel afterward. These failures occurred in the panel test. We did not crash Logic.

The corrected panel checks the original process and its start time after checking the media, before confirmation, during readback and before cleanup. A changed selection failed before submission. Across patch loads, audio imports and Save A Copy As, an exit during media verification produced zero confirmation presses. An exit during confirmation produced one press whether the panel disappeared or stayed visible. None of the nine cases sent Cancel or Escape after exit. A submitted instrument change remained unverified. Saving a temporary copy for inspection did not count as an instrument change.

**Preset identity during panel acquisition.** Conductor checks the staged preset before opening Logic’s file panel and retains that file revision through confirmation. Previously, a fresh check at panel acquisition could accept a replacement under the same name. Staged and exported presets now use the library’s 8 MiB read limit and must be regular files with a single link. Cleanup checks the temporary folder’s identity before removing it.

On the Mac mini, simulated panels rejected two replacements (identical and changed bytes), an added hard link, a replaced save folder and an occupied destination. Each refusal cancelled the owned panel without submitting it. File tests also rejected a replaced readback and an export one byte over the limit.

The revised file handling also passed live loads and independent readback for [Dancing Horses and Deep and Groovy Overdrive](alchemy-reopened.md#arpeggiated). Both retained their parameters, routes and sound fingerprints after reopening and reconnecting. Both pairs of solo renders passed.

**Before returning an instrument reference.** Conductor now builds the text and structured MCP response before registering a new reference. It checks the response, cancellation and the original Logic process ID and start time again. If the process has exited, Conductor withholds the reference. A write that may have reached Logic remains unverified and must not be replayed automatically.

In the Mac mini test, a disposable child process exited between preparing a 3,400-control response and checking the host. The old PID still answered the process probe. Conductor withheld the reference. A missing PID and an unencodable response also prevented registration. The live process control returned all 3,400 entries. These tests exercise the point where a response is returned without forcing Logic to crash.

**Live check.** Logic had been running for just over four hours. On the [eight-note project](#round-robin-playback), both edits reused the editor opened by the preceding read and closed it after verification. The first changed the order to `[3, 4, 1, 2]`. After saving, reopening and reconnecting through a fresh relay, all three references changed. The 1,018 parameters, four routes, sample identities and sound fingerprint matched. Both channels played 440, 550, 220 and 330 Hz twice. The two renders had identical PCM. Returning to `[4, 1, 2, 3]` restored the earlier reference PCM.

This run ended before the host uptime of the earlier abort. It did not exercise the large Controls table. Both crash paths remain open under [#80](https://github.com/ion-cascade/conductor/issues/80).

To repeat the process check on macOS, run `swift test --filter AlchemyHostTests`. The child exits when its input closes. The test collects it before returning.

### Window access after reconnecting

We reproduced the missing project on the third start of a detached test bridge with the same saved window still open. The startup trust check passed. Six consecutive reads of `AXWindows` across two client connections returned macOS error −25211. The [reconnect guide](remote-bridge.md#check-or-reconnect) explains the new `accessibility_disabled` reason. A missing window or a transient read failure alone does not produce that reason.

With the test launcher kept connected, four independent bridge starts returned the correct project and both tracks on the first inspection. This does not establish why window access failed on the detached launch. The earlier failures on Water Shredder and Echo Back Bass predate the diagnostics.

**Two-zone recall.** Removing the external test WAVs exposed a second failure. Conductor read the first WAV from the project but looked in Music for the next one. The corrected build checked both project copies against Logic’s exported CAFs. After reopening and reconnecting to the same bridge with both external files absent, the first inspection identified both tracks. Both MIDI sequences, all 876 parameters, routes and sample digests matched. The resolved second path changed the fingerprint. The eight-second solo bounce matched the original sampler PCM byte for byte.

### Two-track mix recall

**Random phase.** Three full mixes differed within the first 1.32 seconds and matched exactly thereafter. Two consecutive solos of the untouched control also differed. Subtracting the [sampler solo](#sample-zone-fades) from each mix left the control’s two pitches at 262 and 392 Hz. These mixes failed the exact comparison.

**Fixed phase.** In the same two-track project, we changed only `source.a.oscillator.phase` from 1 to 0 on the control track. It had one active oscillator. Independent Logic exports showed one changed setting, `SVAPhas` on source A. Both MIDI sequences, all 848 control parameters, routes and the edited fingerprint matched after reopening and reconnecting to the same bridge. The immediate, repeat and reopened mixes matched byte for byte across all 384,000 stereo frames. The sampler retained the same project-local media. This isolates the phase setting in this fixture. Conductor leaves the musician’s phase choice intact during a bounce.

Restoring phase to 1 recovered the original control fingerprint and all five MIDI notes. The reset mix differed from the fixed mix only in the first 1.5 seconds.

To repeat the check, use 120 BPM and 960 ticks per quarter note.

1. Load two equal-level, two-second sine waves into the [two-zone map](#sample-zone-fades) with all fades cleared. Use 220 Hz at root key 48 and 330 Hz at root key 55. Play notes 48, 52 and 55 at velocity 80 starting at ticks 0, 4320 and 5760 for 3840, 960 and 960 ticks respectively.
2. On a second initialized Alchemy track, set source A oscillator phase to 0. Place MIDI notes 60 and 67 at ticks 0 and 480 with velocities 72 and 76. Each lasts 432 ticks.
3. Print eight seconds from bar 1 as 48 kHz stereo PCM24. Bounce the sampler solo, then both tracks together twice. Save, reopen, reconnect and print the mix again.

```sh
python3 Scripts/check-alchemy-zone-mix.py solo.wav mix.wav repeat.wav reopened.wav
```

The [checker](../../Scripts/check-alchemy-zone-mix.py) requires the sampler and both control notes in each channel. It also checks the sampler alone against the mix from 1.5 seconds onward. It rejects any PCM difference between mixes, including differences outside the note checks.

### Restart between requests

With no request while Logic was offline, the previous build reused the project and track references after a normal quit and relaunch of the same saved project. The candidate checks the process start time. The same QA relay stayed running across the restart and issued fresh references for the reopened project. Separate edits using the old project, track or instrument reference stopped before writing. The old editor had also been closed before quitting.

Both tracks were present. The solo track matched on all 33 notes, 792 parameters, routing and patch fingerprint. Both bounces retained the first 32 pitches across two windows on each channel. Their levels differed slightly.

The final edit check moved master pan from 0.5 to 0.25. The first request to return to centre was refused before writing because the command registry omitted `close_editor`. After correcting the schema and reconnecting, a fresh read confirmed 0.25. The edit restored 0.5 and the original fingerprint, then closed the same editor without another read request.

This test covered a normal restart. The original crash in a long-running Logic session and the separate Controls table crashes remain open.

### Two-track restart check

We used a disposable copy of the 33-note project. An initial run stopped when Logic reported that its selected audio interface was unavailable. The test bridge shut down before reconnecting. Logic offered built-in audio for that session. We acknowledged the notification without changing the saved audio preferences.

In the repeat run the same private bridge stayed connected during a normal quit and relaunch. The test harness acknowledged the same notification. The first inspection after startup found the same saved project with a new project reference and two new track references. The project epoch advanced from 5 to 7.

Both tracks retained their individual sound fingerprints, 864 parameters and four routes each. All 36 MIDI notes matched. In both channels the three-note solo retained the expected harmonics and the 33-note solo retained pitches 48 through 79 under the 32-voice limit. RMS levels changed by less than 0.002 dB per channel on both tracks. This comparison allows oscillator phase to vary.

**Repeat the comparison.** Keep the two inspections taken immediately before quitting and after reopening. In each of two directories, save the following files from that side of the restart.

- `session.json` contains the structured result of `inspect_session` with the tracks domain.
- `oldest.json` and `oldest-midi.json` contain the native Alchemy and MIDI results for Conductor Control, the 33-note track. Use `control.json` and `control-midi.json` for Conductor Lead, the three-note comparison track. Read the MIDI and patch with the same project and track references.
- `oldest.wav` and `control.wav` are individual solo bounces from bar 1 to bar 5 at 120 BPM, stereo 48 kHz PCM24.

```sh
python3 Scripts/check-alchemy-reconnect.py before after
```

The [checker](../../Scripts/check-alchemy-reconnect.py) verifies the two specific patch fingerprints, notes, routes, parameters and reference changes. It checks both channels of every solo for expected pitches and less than 1 dB of level change. Verify the Logic and bridge process identities separately. A normal relaunch cannot establish recovery from an unexpected crash.

## Pitch bend

On the Mac mini, Logic Pro 13.0.1 played one sustained A3 on an initialized Alchemy track. The wheel moved fully up after two seconds, fully down after four and back to centre after six. A test-only MIDI generator supplied the wheel events. The unmodified candidate handled the Alchemy edits, readback and bounces.

Every bounce started and ended the bend sequence at 220 Hz.

| Range | Up | Down |
| --- | ---: | ---: |
| +2 / −2 | 246.9 Hz | 196 Hz |
| +12 / −5 | 440 Hz | 164.8 Hz |
| +5 / −12 | 293.7 Hz | 110 Hz |

Each row covers two eight-second solo bounces at 48 kHz and 24 bits, one before closing the project and one after reopening and reconnecting. We measured both channels over 900 ms at each position, with a tolerance of 0.5 Hz. The audio files differed slightly in level.

Only the two [pitch bend ranges](alchemy.md#set-the-pitch-bend-range) changed among 757 parameters. The patch fingerprint, routing and MIDI note matched after reopening for each setting. This first check used independent global ranges.

### Global and per-source ranges

The same MIDI fixture drove four additional tests with one source enabled at a time. The global range started at +5/−12. We switched to per-source voice settings, then returned to global settings for the last two rows. Each row shows the measured frequencies before and after saving, reopening and reconnecting.

| Voice | Up | Down |
| --- | ---: | ---: |
| A linked | 440 Hz | 110 Hz |
| B | 293.7 Hz | 196 Hz |
| C | 246.9 Hz | 164.8 Hz |
| D linked | 293.7 Hz | 164.8 Hz |
| Global linked | 440 Hz | 110 Hz |
| Global unlinked | 293.7 Hz | 110 Hz |

All twelve stereo bounces returned to 220 Hz. After each reopen, all 771 parameters, the patch fingerprint, routing and the MIDI note matched. The linked tests set both ranges explicitly and checked the link flag on readback. They do not establish how dragging one control in Logic changes the other.

### Four simultaneous bends

We enabled four sine oscillators on the same MIDI note. The upward and downward ranges were +1/−3 for A, +6/−24 for B, +24/−6 for C and +3/−1 for D. The four frequencies appeared together in both channels.

| Position | Peaks in Hz |
| --- | --- |
| Centre | 220 |
| Full up | 233.1, 261.6, 311.1, 880 |
| Full down | 55, 155.6, 185, 207.7 |
| Return | 220 |

The reopened bounce reproduced the same peaks. The seven supported magnitudes cover the ranges found in the 456 indexed presets. Other intervals remain unverified.

**Refusals.** Linking unequal ranges, editing a source range in global mode and changing a disabled source all stopped before writing. Reusing the first instrument reference also stopped with `stale_target_reference`. Fresh readbacks after each refusal matched the patch before the test.

## Native controls and analysis
**Which controls have edit evidence?** All 564 slider matches in the [slider evidence table](alchemy-slider-evidence.csv) now have a deliberate edit and a matching native slider after reopening. These checks cover the listed controls across multiple patches. They do not prove automation playback by numeric ID, the audible effect of each control or complete coverage of Alchemy’s editor. The remaining work is tracked in [#74](https://github.com/ion-cascade/conductor/issues/74).

[Review the individual slider checks](alchemy-slider-checks.md) for performance, source playback, morphing, filters, arpeggiation and modulation. Each section links to the measured values.

**Offscreen Controls readback.** On the edited Sun Setting in Bora Bora patch, `get_alchemy_state` reported 810 rows. With [a specific row requested](alchemy.md#read-the-controls-view), the MCP returned the same visible pages before and after saving, reopening and reconnecting on the Mac mini. All 1,140 patch parameters and 30 routes matched the saved edit. The original editor layout and first page were restored. The reopen used new project, track and instrument references.

| Request | Observed result |
| --- | --- |
| `include_controls: true` | Rows 0–21 before and after the offscreen reads |
| `controls_row: 203` | Rows 199–221, including all 12 edited pitch correction and sampler values |
| `controls_row: 809` | Rows 787–809, ending with Granular Sync D |
| `controls_row: 810` | Refused with `controls_range` before reopening. No write occurred and the UI was restored. |

The first endpoint test failed because Logic aligned the view to a whole row. Conductor now accounts for that alignment and verifies the actual visible row identities. These tests cover individual pages. They do not establish a safe full-table scan.

**Duplicate row protection.** Conductor rejects a visible row if its accessibility identity also occurs at another table index. A requested page must retain the original table, scrollbar and row identities. The previous range check accepted 10 of 12 synthetic tables with duplicate identities. The revised check refused all 12 before reading cells.

On the Mac mini, Warm Bell Pad exposed 681 rows. Requests for rows 340 and 680 returned rows 336–358 and 658–680. The starting page (0–21) was restored. After reopening and reconnecting, all three pages matched exactly, as did the sound fingerprint and all 1,042 parameters. The out-of-range request for row 681 before reopening returned `controls_range` with no write and confirmed UI restoration. The [separate level comparison](alchemy-reopened.md#mallets) still failed.

**Large tables remain a release blocker.** Logic aborted twice in AttributeGraph during accessibility reads. The first stack involved creating offscreen cells. Paging through visible rows completed one 1,114-row scan, but Logic later aborted while processing a scrollbar change during a different scan. The default Controls request reads one visible page without scrolling. An explicit row request uses the scroll area’s visible rectangle. On the reopened symmetry patch it returned 22 contiguous rows of 703, marked the result incomplete and preserved the 755-parameter snapshot across editor close. Imports and edits now request a visible rectangle from the scroll area instead of writing to the scrollbar. Slider searches for edits stay within the first 320 source rows and require unique matching labels there, enabled controls and the expected prior values. This reduces exposure to table changes. It cannot rule out another host crash. A third crash occurred during the [paired recall test](#paired-formant-synthesis). The three stacks do not establish the underlying cause.

**Source D with rectangle navigation.** A combined import took 105 seconds. Muting A and enabling D’s formant synthesis each took 55 seconds. The 12-slider edit took 49 seconds. At each step only the requested parameters changed. Reopening with a new relay retained all 764 parameters, routing and the packaged analysis digest. Two eight-second stereo bounces measured −48.710 and −48.724 dBFS RMS at 260 Hz, with neither channel silent or clipped. PCM differed. The exact identity check failed at the sample digest because Logic’s fresh analysis export differed from the packaged file. The source digest and snapshot changed too. Conductor reported `prior_analysis_equivalence` as `unverified`.

**Additive symmetry.** With all four oscillators disabled and additive shape mode set to 1, only the four symmetry values changed from 0.5 to 0.1721, 0.2442, 0.3313 and 0.4034. All 755 parameters survived reopening and reconnecting. The baseline and edited bounces measured −20.858 and −21.516 dBFS RMS at 130 Hz. The reopened edit matched the edited PCM exactly. The saved patch also matched after crash recovery. In this configuration the reopened Controls page exposed Additive Symmetry A–D at 1721, 2442, 3313 and 4034 ticks. The bounce demonstrates their combined effect.

A patch contains only the modules it uses. For instance, [Apple documents 16 envelope followers](https://support.apple.com/en-euro/guide/logicpro/lgsid3b6fd41/mac), each with attack, release and scale. The inventory contains 48 corresponding entries. None of the 456 installed files exposed a separate follower section.

**Envelope follower 1.** A route alone lost the settings after reopening. A direct project save showed that Logic also writes a separate follower section. Conductor now creates both in [one edit](alchemy.md#envelope-follower). All 769 parameters, routes and the snapshot matched after reopening and reconnecting. With the same MIDI, the initialized patch measured −25.152 dBFS RMS. The edited patch measured −25.435 before reopening and −25.437 after, both at 130 Hz. The next check covers the full bank.

**All 16 followers.** Logic’s Controls menu exposed nine inputs. Selecting each by name established its native index. Conductor then created 16 routes and set the gain, attack, release and input of every follower. All 64 values and routes matched the independently prepared patch. Changing follower 16’s gain left the other 829 parameters and every route unchanged. All 830 parameters, routes and the snapshot matched after reopening and reconnecting. Both solo renders measured −25.417 dBFS RMS at 130 Hz. This checks the input setting on each follower. The test did not feed separate audio into every input.

**Add+Spec.** The native source A import with formant analysis and the MCP import produced the same analysis file. The saved project retained that file byte for byte. Both engines were enabled, 775 controls and the modulation routes matched after reconnecting, and solo bounces measured −20.731 and −20.730 dBFS RMS at 130 Hz. The fresh export had a different analysis digest. Direct preset loading changed the analysis data.

**Spectral and formant edits.** After a combined import on A, the [eight-control edit](alchemy.md#edit-combined-spectral-and-formant-controls) matched a fresh export and preserved the analysis. We saved the patch, initialized Alchemy and reloaded the preset. Replaying the edits restored the full snapshot. After reopening and reconnecting, the eight independent sliders, all 764 patch parameters, routes and the packaged analysis matched. Both the edited and recalled bounces measured −40.457 dBFS RMS. The reopened bounce measured -40.472 dBFS RMS. The fresh analysis export differed from the packaged file. All three bounces peaked at 260 Hz and passed the paired comparisons.

**[Formant synthesis on B](alchemy.md#enable-formant-synthesis).** We muted A, enabled synthesis on B and changed 12 spectral, formant analysis and formant synthesis sliders. The isolated sound went from −27.022 dBFS RMS at 130 Hz to −49.030 dBFS RMS at 260 Hz. An initial recall stopped when the Controls target check failed. Fresh readback confirmed that B had loaded and A was muted. The switch and slider edits had not run.

The revised build keeps Controls open through the intermediate steps and reads the native patch after each one. Recall from an initialized instrument took 247 seconds against a 300-second deadline. It restored the exact saved snapshot. The recalled bounce measured −49.031 dBFS RMS before reopening and −49.045 after, both at 260 Hz. All 764 parameters, the routes and the packaged analysis matched. The fresh analysis digest differed from the packaged copy. A local client exited during the independent read after reopening. A subsequent read stopped during a view switch. After allowing Logic to rebuild the view and checking window identity throughout, all 12 sliders matched in a fresh scan of 497 controls. The cause of the local client exit remains unknown.

**Two combined sources in one patch.** We imported separate WAVs on A and B using Add+Spec. Adding B preserved A’s controls, WAV and analysis digest, and all routes. The earlier build refused a B mute before writing. The follow-up test below covers native switches. After saving the project, reopening it and reconnecting, all 773 parameters and routing matched. Both packaged hashes matched the original imports. Logic produced a different fresh analysis for each. The reader exposes both pairs under `spectral_analysis_by_source`. It omits the single-source hash fields for the pair and marks prior equivalence unverified.

The isolated lead measured −17.886 and −17.990 dBFS RMS, with spectral centroids of 219.721 and 219.421 Hz. Both eight-second bounces peaked at 130 Hz. The PCM differed. These checks cover project recall.

**Layer controls after reopening.** Muting B left A at −20.730 dBFS RMS. Attempts to mute the last enabled source or adjust B’s spectral level while muted were refused before any write. Restoring B recovered the original snapshot. Muting A left B at −23.230 dBFS RMS. Every switch changed only its requested flag. Both packaged and freshly exported hashes for each layer stayed fixed across the edits.

**Near-silent result.** On B alone, spectral level 0.3222 and formant analysis shift 0.2611 produced a peak of −68.025 dBFS. The bounce failed the near-silence check. Both values survived reopening. Resetting only the shift to 0.5000 brought B back to −23.230 dBFS RMS. This is a measured response on that specific WAV. Keep the near-silence check enabled.

**Smaller shift.** At level 0.6850 and shift 0.5201, the bounces before and after reopening measured −37.114 and −37.115 dBFS RMS, both at 130 Hz. The spectral centroids were 195.453 and 195.460 Hz. All 773 controls, routes and both pairs of analysis hashes matched after reconnecting.

**Earlier level mismatch after restoring the pair.** We reset B’s two sliders and enabled A again. The original 773 parameters, routing, snapshot and both analysis hash pairs matched. Two renders in that session measured −13.571 dBFS RMS, 4.419 dB above the original −17.990. The repeat included a fresh MIDI note check. Reopening the saved project and reconnecting returned the pair to −17.990 without another patch edit. Only two of six pairwise comparisons passed. The switch-only comparison below isolates the trigger. The [project-backed edit](#editing-a-reopened-pair) below replaces this switch path for the tested A+B project.

**Switch-only comparison.** Without any slider changes, switching A off and back on in the same session returned the reference −17.990 dBFS RMS. We then switched A off, saved and reopened. The muted snapshot matched the earlier isolated B state. Turning A on after this reopen gave −13.571 dBFS RMS. The track headers showed Lead soloed and Control unsoloed. A second off/on cycle stayed at −13.571. Both restored snapshots matched the original. Saving with A enabled and reopening restored −17.990 dBFS RMS at 130 Hz, with a 219.422 Hz centroid against the 219.421 Hz reference. The native parameter result cannot verify live output level.

**Custom A+B recall from the original imports.** We saved the unedited pair, initialized the instrument and loaded the preset in one call. Rebuilding both sources took 205.366 seconds. The intermediate A import matched the preset with B removed. All 773 values, routing, snapshot, source digests and preset hash matched after B. The client exited during project reopen. Logic logged the open and the project window matched, so we did not repeat the request. The first isolated relay returned an unobserved project. A fresh relay verified the expected project and both packaged and fresh analysis identities.

The original and recalled pair each measured −17.886 dBFS RMS before reopening and −17.990 after. All four bounces peaked at 130 Hz and all six comparisons passed. This covers rebuilding the original pair. The live level mismatch after switching a dormant layer back on remains open.

**Edited A+B custom recall.** The [four-slider example](alchemy.md#two-combined-sources-in-the-development-build) changed only two controls on each source. Moving the original test preset invalidated its old ID. The candidate refused the stale ID before writing. We verified the file hash and used a fresh listing. During the first edited recall the client exited. A separate read queued behind the original request matched the full saved snapshot. In a separate run from the reopened project, the Mac-local client recorded a verified load response in 249.467 seconds against the 300-second deadline.

| Native slider | After recall | After reopening |
| --- | ---: | ---: |
| Spectral Volume A | 7222 | 7222 |
| Formant Ana Shift A | 5063 | 5063 |
| Spectral Volume B | 6850 | 6850 |
| Formant Ana Shift B | 5201 | 5201 |

Each check read only visible rows in Logic’s Controls view and restored the original page. The independent probe initially read the table too early and one reveal returned an error. We reacquired the visible pages and checked their labels and values. Both recalls matched all 773 parameters, the routing and the original analysis identities. Both reopen checks matched the packaged and fresh identities for each source. The saved bounce and the two recalled bounces measured −22.469 dBFS RMS. The two reopened bounces measured −22.541. All five peaked at 130 Hz with centroids from 225.505 to 226.254 Hz. All ten comparisons passed.

**Edited pair with A muted.** Muting A left the four slider edits intact. Two earlier loads stopped on unconfirmed scrolls. Separate native reads found A alone after the first and the unedited pair after the second. We checked each state before initializing a fresh test. Conductor now checks the requested visible row when Logic fails to acknowledge a scroll. It never repeats the scroll to obtain confirmation. The load returned the saved preset hash, all 773 parameters, both media identities and routing in 297.718 seconds. That leaves little margin inside the 300-second deadline. Reopening and reconnecting retained the parameters and routes, with both packaged and fresh analysis identities checked separately.

**PCM export after recall.** Two exports reported lost project custody while the Save panel closed. Their complete WAV files measured −37.101 and −37.114 dBFS RMS. Both operations remain recorded as uncertain. With a 250 ms pause after pressing Save, two new exports verified on either side of a further reopen and reconnect. The MIDI notes matched before each export. The original save and those two verified exports measured −37.101, −37.115 and −37.114 dBFS RMS at 130 Hz. All three comparisons passed. This checks playback with A muted. Enabling it after reopening remains a separate open problem.

### Paired formant synthesis

**Project reopen passed. The earlier rebuild failed.** Starting with the four-slider pair, enabling formant synthesis on B changed only that switch. The preset was saved. A third PCM export lost custody after Save despite the 250 ms delay. We replaced the delay with a read-only check for a complete PCM container matching the requested format. The driver then checks project custody, Save panel closure and the output again. The previous three uncertain exports remain recorded as failures.

With that change, two fresh exports verified before and after reopening and reconnecting. The MIDI notes matched both times. All 773 parameters, routes and both pairs of analysis identities matched the expected state. The renders measured −22.887 and −22.923 dBFS RMS at 130 Hz. The centroid moved from 230.161 to 229.031 Hz.

**Earlier Controls replay failed.** We initialized a disposable instance and loaded the saved preset once. Logic Pro 13.0.1 quit during the operation. Conductor reported `combined_view` after 108.555 seconds, with a write attempted and no confirmation of restoration. We stopped the isolated relay and did not repeat the load. The main thread aborted in AttributeGraph while SwiftUI was updating a view. This stack shows neither a specific accessibility request nor evidence that the formant switch caused the crash. Restricting reads to visible rows has not established safe recall. The original project was closed during testing. Its 11 file hashes matched after restoration.

### Native paired recall

The candidate now loads the saved setting once, without paging through the Controls table. Before initialization it records the two source identities from the reopened project. A fresh export after Load must match the requested patch with only the verified media paths substituted. Original WAVs, packaged copies, managed analyses and the fresh analysis identities are checked separately. Missing prior evidence stops the paired load before any import. For recall in another project, use the [separate transfer workflow](#transfer-between-projects-on-one-mac).

| Saved variation | Load and readback | Recalled RMS | Reopened RMS | Comparisons |
| --- | ---: | ---: | ---: | ---: |
| B formant synthesis on | 20.403 s | −22.923 dBFS | −22.923 dBFS | 6/6 |
| A muted | 20.679 s | −37.114 dBFS | −37.115 dBFS | 10/10 |
| Both active after A was muted | 20.690 s | −22.541 dBFS | −22.541 dBFS | 6/6 |

All three presets retained 773 parameters, routing, the expected project snapshot and both pairs of analysis hashes. Each test read the MIDI notes before exporting, reopened the project, reconnected and exported again. The comparisons include the earlier verified reference bounces. The B synthesis test used the same saved preset as the failed Controls replay. An independent manual Load and Save A Copy As also reproduced both fresh analysis hashes.

**Lost reference.** We initialized from the reopened pair, then deliberately read the empty instance again. Load refused with `paired_analysis_reference_required` and `write_attempted: false`. A fresh read confirmed the unchanged 755-parameter initialized snapshot. We discarded the blank test state and verified all 773 parameters after reopening the saved project.

### Transfer between projects on one Mac

**Save after reopening.** Conductor now saves the two original managed analyses with their original WAV references and stores the comparison data in a macOS extended attribute on the new preset. The checksum covers the saved preset bytes and the comparison data. It detects changes and does not authenticate the file. The [transfer steps](alchemy.md#two-combined-sources-in-the-development-build) require the original media to remain available.

In an independent Load and Save A Copy As, Logic changed the embedded WAV paths when the project changed. The complete analysis payloads after the path terminators matched the earlier reopened exports for both layers. The candidate checks the entire payload for each source, both original analyses, the decoded WAV data and the requested patch. It continues to report distinct packaged and fresh hashes.

| Test | Load and readback | Immediate RMS | Reopened RMS | Audio comparisons |
| --- | ---: | ---: | ---: | ---: |
| B formant synthesis, first implementation | 20.483 s | −22.923 dBFS | −22.923 dBFS | 6/6 |
| Original A+B, checksum-bound implementation | 20.630 s | −17.990 dBFS | −17.991 dBFS | 6/6 |

Each destination was a separate initialized test project with an empty Alchemy media folder. Before each transfer, an older preset without the comparison data was refused without writing. The initialized snapshot stayed unchanged. The new preset retained all 773 parameters and routing after reopening and reconnecting. Both hash-named analysis files in each destination matched the original managed files. Each bounce followed a MIDI note check. The comparisons include earlier verified reference audio.

Focused Swift tests also rejected damaged or transplanted metadata, a changed payload, swapped inputs, replaced PCM and an invalid or linked package copy. This covers the tested A+B configuration on one Mac. Copying a preset to a different computer or moving its media has not been qualified.

### Editing a reopened pair

The same file-based approach now handles a switch or slider edit on a reopened combined pair. Conductor substitutes the two validated originals and their managed analyses into the edited patch. Before loading it checks that substituting the project paths again reproduces the exact requested snapshot. This avoids feeding a rewritten analysis back into Logic. The independent export must match the full projected snapshot and both source digests.

| Edit | Seconds | Reference RMS | Immediate RMS | Reopened RMS |
| --- | ---: | ---: | ---: | ---: |
| Mute A on the edited pair | 20.513 | −37.115 | −37.115 | −37.114 |
| Enable A after reopening | 20.487 | −22.541 | −22.541 | −22.541 |
| Reset all four sliders | 20.486 | −17.990 | −17.990 | −17.991 |
| Mute A on the original pair | 20.354 | −23.230 | −23.230 | −23.230 |
| Enable A after reopening | 20.695 | −17.990 | −17.990 | −17.990 |

Levels are in dBFS. All 15 comparisons passed with the same MIDI. One client exited after receiving the verified edit and before receiving the editor close result. A fresh read confirmed the snapshot without repeating the edit. The final test reproduced the conditions of the earlier 4.419 dB jump. Both renders matched the original level. This does not qualify other projects, other source combinations or the initial Controls import.

### Single-source checks

**All four sources.** Each test used one combined import on the named source. For B–D we muted A to isolate the imported audio. On each source all 12 spectral and formant sliders matched the requested values in Logic’s Controls view after reopening and reconnecting. Each reopened patch retained all 764 parameters, routing and the original packaged analysis. This measures each source separately. Simultaneous analyses remain unverified.

| Source | Before reopen (dBFS RMS) | After reopen (dBFS RMS) | Peak frequency |
| --- | ---: | ---: | ---: |
| A | −48.824 | −48.839 | 260 Hz |
| B, recalled preset | −49.031 | −49.045 | 260 Hz |
| C | −49.065 | −49.078 | 260 Hz |
| D | −48.710 | −48.724 | 260 Hz |

During C’s setup, the local client exited before reporting the mute result. An independent read confirmed only A’s enabled flag had changed. The test continued from that state without repeating the mute. The later switch, slider change, reopen and render each returned independently.

**Combined patch recall.** Conductor saved the unedited source A import, initialized the instrument, then rebuilt the sound from the saved preset’s original WAV. The full snapshot and source and analysis digests matched before the project closed. After reopening and reconnecting, the project still contained the original analysis and all 775 parameters and routes matched. The three solo bounces measured −20.731, −20.731 and −20.730 dBFS RMS at 130 Hz. Logic’s fresh export still differed from the packaged analysis. Conductor reports that difference. Edited combined patches remain open.

**Sources B–D.** Enabling the target in Controls exposes its named file picker. Each import retained its own source assignment, all 775 parameters and the original packaged analysis after reopening. A fresh export still had a different digest. The initialized oscillator on A continued playing alongside the imported source. The levels below are RMS in dBFS before and after reopening.

| Sound | Levels | Result |
| --- | --- | --- |
| A + B | −18.295 → −18.883 | Passed |
| A + C | −19.000 → −19.941 | Passed |
| A + D | −21.327 → −19.162 | Failed |
| D alone | −20.730 → −20.730 | Passed |

**Second display.** The first additive picker trial reported uncertainty when the panel closed. A fresh read confirmed the import. After moving the settling interval ahead of the target check, a fresh import verified the same snapshot, routing and analysis as the earlier drag. All 775 controls matched across reopening and reconnecting. Bounces measured −20.597 and −20.596 dBFS RMS at 130 Hz.

**Layer variation.** On D, the saved and recalled snapshots and digests matched. The original layered bounce measured −19.481 dBFS RMS. Three more exports of the unchanged reopened layer spanned 2.39 dB. Only 6 of 15 layered pairs passed. Disabling A through the native Controls view changed only one parameter. All ten comparisons among five isolated D renders passed, including a reopen. The MCP then switched A on and off. Both resulting snapshots matched the independent native checks. The D-only pair after the MCP edit also measured −20.730 dBFS RMS at 130 Hz across reopening. The random-phase layer still fails the level check.

**Fixed phase.** With the original A+D snapshot restored, the MCP set only `source.a.oscillator.phase` from 1 to 0 in Logic’s Controls view. The other 774 parameters, routes, source digests and both analysis digests stayed unchanged. The edited state matched after saving, reopening and reconnecting. Three renders on each side of the reopen measured −18.212 dBFS RMS at 130 Hz. All 15 pairs passed the same level and spectral checks. The PCM hashes differed. A separate edited preset test follows.

**Edited combined preset.** We saved a combined import on D with A’s VA phase set to zero and A muted. After initialization the MCP rebuilt D, restored the phase and muted A. The full snapshot, 775 parameters, routes and media identities matched. The muted bounces measured −20.731 dBFS RMS before and after recall. Bringing A back recovered the earlier active snapshot. Both active renders measured −18.237 dBFS RMS, then −18.212 after reopening and reconnecting. All three active comparisons passed at 130 Hz. The packaged analysis matched. A fresh spectral export still differed.

During setup, a stale preset ID was refused before any change. Two interrupted source activations left D enabled without loading media. A later picker lost confirmation after submission. A separate read identified the imported patch. The candidate now distinguishes a busy Accessibility read from a confirmed focus change and never repeats a submission.

**Editor recovery.** Starting in Controls, Logic’s own Initialize Setting changed eight label flags. Conductor now performs the reset in the graphical editor and returns to Controls. The initialized snapshot matched exactly. Saving or editing the changed analysis was refused without creating a preset or changing the patch. The separate A switch leaves the analysis in place and checks both digests.

**Earlier full scan.** Before viewport limits, a separate live read returned all 470 rows of the test patch unchanged after reopening and reconnecting. Native sliders independently confirmed the edited noise tuning, FX send and two morph coordinates after reopening. The paired bounces measured −24.974 and −24.975 dBFS RMS at 130 Hz.

**Arp Voyage.** The first isolated pair peaked at 260 and 130 Hz. Both contained the fundamental and its second harmonic. In the first bounce the 130 Hz bin sat 0.62 dB below the 260 Hz bin. A fresh factory load matched the prior snapshot and all 687 originally reported values. The new build exposed 139 additional controls. All 826 values, routes and the sound fingerprint matched across reopening and reconnecting. Five solo exports before and five after peaked at 130 Hz. All 25 cross-session comparisons passed. The earlier peak shift remains unexplained.

[Apple’s import guide](https://support.apple.com/en-am/guide/logicpro/lgsi440c233a/mac) describes the import browser. A drop onto an individual synthesis engine cannot establish support for combined analysis. If Logic rewrites a spectral asset, keep the original. Read the new identity separately and compare audio before relying on the result.

[Return to the development guide](alchemy.md)
