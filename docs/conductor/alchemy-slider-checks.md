# Alchemy slider checks

Use the [slider evidence table](alchemy-slider-evidence.csv) to look up a Logic ID or patch parameter. An **Edited** entry requires an intentional change and a matching native slider after reopening. **Value only** means the values agreed without that test.

These checks use Logic Pro 13.0.1 on the Mac mini. [Return to qualification and host limitations](alchemy-qualification.md#native-controls-and-analysis).

## Performance controls

**[Performance controls](alchemy-performance-readback.csv).** The first edit changed the saved patch but left all 16 sliders at zero. Assigning distinct values to each bank showed that Logic reads the last bank for live controls. After correcting the mapping, eight macros, four XY axes and four envelope values matched immediately and after reopening. A separate transform move from (0, 1) to (1, 0) changed both coordinates and `PerCur` from 0 to 7. The 16 sliders stayed unchanged. Both bounce pairs passed the audio comparison. These tests establish persistence. The separate pan test below checks the sound of one routed macro.

**Macro 1 to source A pan.** With oscillator phase fixed and route depth at 1, both channels measured −26.743 dBFS RMS at macro value 0. Changing only the macro to 1 produced a silent left channel and −23.743 dBFS RMS on the right. Each eight-second stereo render repeated byte for byte after reopening and reconnecting. The factory checker rejects silent channels. This test required silence on the left at full pan.

## Automation inventory

The [original inventory](alchemy-automation.csv) lists 564 IDs from a patch with A–D enabled and 16 LFOs, AHDSR envelopes, sequencers and envelope followers each. Its 1,265 parameters included 11 trailing fields now excluded from editing. All 564 candidates belonged to active slots or other sections. Of those, 384 matched a unique same-name slider on the 0–10,000 scale and 180 had only a patch value. In the evidence table, `automation` refers to this inventory. Other names refer to the corresponding `alchemy-*-readback.csv` files below. Sequencer 16 attack and hold appear in two edit tests and count once each. We changed all 195 mapped LFO, AHDSR and sequencer values for slots 2–16 in two edits. All 195 matched independent sliders after reopening and reconnecting. The remaining 1,070 patch values and all 22 routes stayed unchanged. Other matches at default values can be coincidental. The inventory does not prove that every parameter can be edited.

## Source controls

**[Source pan and tuning](alchemy-tuning-readback.csv).** On source A, Logic showed 25% left, +12 semitones and +50 cents before and after reopening. Both edited renders had identical PCM, with the left channel 3.16 dB louder. Across eight notes the dominant frequency rose from 130.813 Hz in the retained neutral render to 269.404 Hz. The measured shift was 0.72 cents above the displayed 1,250 cents. The two tuning changes were tested together.

**Sources B–D.** With all four oscillators at fixed phase, a separate test changed nine pan and tuning values on B–D. An independent probe revealed one page and read twelve visible sliders. All nine edits matched and A retained its three defaults. Both reads restored the original page and editor. The reopened render matched byte for byte. This test did not traverse the entire table.

**[Granular playback and sends](alchemy-playback-readback.csv).** On Chorused Glisters, all twelve Position, Speed and FX Send sliders matched their edited values on A–D immediately and after reopening. The other 1,530 parameters, all routes and the sample digests stayed unchanged. With the same eight notes, the dominant frequency moved from 390 Hz in the retained factory render to 590 Hz. Both edited renders matched byte for byte at −33.804 dBFS RMS. These edits were tested together.

**[Morph and filters](alchemy-morph-filter-readback.csv).** With all four oscillators enabled at fixed phase, we unlocked morphing and enabled the second filter. We assigned distinct values to ten morph sliders and nine filter sliders. One visible page confirmed all nineteen values before and after reopening. Both eight-second renders had identical PCM. This test checks the settings together. It does not isolate the audible effect of each morph axis.

**Source controls and sequencer limits.** The [second test](alchemy-source-readback.csv) matched 50 edited values against independent sliders after reopening and reconnecting. It added 44 matches for volume, noise level and three filters’ cutoff, resonance and drive on each source, bringing the total to 428. Distinct edits resolved repeated filter names by source letter. The initialized patch had one active sequencer. Expanding to 16 kept the extra seven-step record hidden. Slot 16 attack and hold matched 4,271 and 6,219. All 920 parameters and routes survived reopening. Both eight-second renders measured −22.139 dBFS RMS at 130 Hz. An earlier edit to disabled filters was refused with the snapshot unchanged.

**Additive and noise controls.** With both engines enabled on all four sources, 20 additional sliders matched distinct edits to additive volume, partial count, pitch variation and the two noise filters. Logic labels high-pass as Low Cut and low-pass as High Cut. The exported patch retained all four additive symmetry edits, but Controls showed only VA symmetry. All 920 parameters and routes matched after reopening, with both renders at −22.722 dBFS RMS and 130 Hz.

**Granular map.** Source A held two samples split at MIDI keys 51 and 52. B, C and D held one sample each. Each successive import left the other sources’ values, file identities and routes intact. All 32 distinct granular edits matched Logic’s sliders after reopening and reconnecting. The 800 parameters, five zones and four source digests matched. Renders measured −21.089 and −20.837 dBFS RMS, both at 130 Hz.

**Granular recall.** After saving the patch and initializing Alchemy, loading the saved preset restored the exact snapshot. Reopening and reconnecting preserved all 800 parameters, the routes and the sample identities. The recalled sound measured −20.376 before reopening and −21.019 dBFS RMS after, both at 130 Hz. The original and final renders differed by 0.070 dB in RMS level.

The [engine comparisons](alchemy-engine-readback.csv) include four granular density controls already counted in the first inventory. The [arpeggiator test](alchemy-arp-readback.csv) added 36 independent slider matches. Counting each Logic ID once gives **564 slider matches**, including [these spectral and formant controls](alchemy-analysis-readback.csv). The [four additive symmetry comparisons](alchemy-symmetry-readback.csv) complete the inventory. These are independent value comparisons across different patches. They do not establish direct automation by numeric ID.

## Arpeggiator and modulation

**Arpeggiator patterns.** Logic rounded source D’s active pattern from 0.2328 to 0.2. Fresh readback found no other difference. With valid positions on A–D, all 755 parameters and routes matched across reopening and reconnecting. The two eight-second WAV files were byte-identical at −24.686 dBFS RMS and 130 Hz. The corrected build returned 16 choices per bank and rejected 0.2328 with `write_attempted: false`. A fresh native export confirmed the same snapshot.

**Sequencer and multi-stage envelope routing.** Using the [route examples](alchemy.md#route-a-sequencer-or-multi-stage-envelope), both slot 1 routes to master pan retained 755 parameters and the same routing after reopening and reconnecting. With the same MIDI and a fixed oscillator phase, the right channel exceeded the left by 1.174 dB before and after reopening. Changing only the sequencer’s 16 values from 0.25 to 0.75 raised that difference to 3.391 dB. Replacing the route with the multi-stage envelope gave 8.312 dB before and after reopening. Lowering only the three envelope levels from 0.75 to 0.25 reduced the difference to 2.371 dB.

**Four-source audio.** The two bounces of the 195-value edit with all four oscillators at 100% random phase failed the level check (−17.976 and −21.291 dBFS RMS). With only the four phases set to zero, the paired bounces passed after reopening at −13.413 dBFS RMS and 130 Hz. That edit changes the sound. No phase adjustments are made automatically.
