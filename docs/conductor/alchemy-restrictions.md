# Historical restrictions in Conductor 1.19

[Conductor 1.20](alchemy-variation.md) qualified these 61 revisions. The restrictions below apply to 1.19.

Conductor 1.19 lists all 458 factory presets in the tested Logic Pro 13.0.1 installation. It can load [397 verified revisions](alchemy-factory.md). The 61 below remain restricted. Check the installed revision and load policy with `list_alchemy_presets` before initializing an instrument. To keep working, choose a verified preset or keep your existing sound.

**Why a load can be refused.** For 56 presets the native settings matched after reopening, but the audio fell outside the original limits. For the five marked **Crossfade**, opening Editor can clear a loop crossfade. Keeping Controls view preserved the flag in testing, but the audio still failed. Avoid opening those sounds in Editor on an original project. Neither view is approved for those five.

## Find a restricted preset

Each name appears once. The last column links to its primary 1.20.0 investigation. The [five crossfade cases](https://github.com/ion-cascade/conductor/issues/91) overlap these groups.

| Preset | Native result | Audio check | Issue |
|---|---|---|---|
| Analog Glide Lead | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Arp Psychedelic Chord | Crossfade | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Bellophon | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Catalyst | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Chrysalis | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Cold Sweat | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Contemporary Villain | Crossfade | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Disjointed | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Dissonant Voices | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Distant Battle Horn | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Distant Ocean Pad | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Distant Reflection | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Drifting Choir | Matched | Near silence | [#90](https://github.com/ion-cascade/conductor/issues/90) |
| Drifting Embers | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Emerging From Ice | Matched | Near silence | [#90](https://github.com/ion-cascade/conductor/issues/90) |
| False Identity | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Fathers | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Flying Through Clouds | Matched | Level, Dominant frequency | [#89](https://github.com/ion-cascade/conductor/issues/89) |
| Fractal Strum | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Fractal Wind | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Glorious Sunrise | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Gothic Bells | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Hush Voices | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Hydro Sub | Matched | Spectral centroid | [#88](https://github.com/ion-cascade/conductor/issues/88) |
| Kaleidoscope Skies | Matched | Dominant frequency, Spectral centroid | [#89](https://github.com/ion-cascade/conductor/issues/89) |
| Liquid Chaos | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Lonely Dreams | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Longevity | Matched | Level, Spectral centroid | [#89](https://github.com/ion-cascade/conductor/issues/89) |
| Marching Forward | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Melodious Vowel Piano-Duo | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Metallic Percussion | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Mountain Reeds | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Mud Flats | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Mystic Stringed Pluck | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Nitrogen Port | Crossfade | Near silence | [#90](https://github.com/ion-cascade/conductor/issues/90) |
| Only Twilight | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Random Phrase | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Random Vowels | Matched | Spectral centroid | [#88](https://github.com/ion-cascade/conductor/issues/88) |
| Raufarholshellir Crystals | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Scorch Marks | Matched | Level, Spectral centroid | [#89](https://github.com/ion-cascade/conductor/issues/89) |
| Scrapyard Bass | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Servo-Assisted | Matched | Spectral centroid | [#88](https://github.com/ion-cascade/conductor/issues/88) |
| Siren's Call | Matched | Near silence | [#90](https://github.com/ion-cascade/conductor/issues/90) |
| Slavic Lands | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Song of the Sea | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Sparse Beauty | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Square Bell Patterns | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Subterranean Dream | Matched | Dominant frequency, Spectral centroid | [#89](https://github.com/ion-cascade/conductor/issues/89) |
| Sweet Flute Pad | Matched | Spectral centroid | [#88](https://github.com/ion-cascade/conductor/issues/88) |
| The Cave | Matched | Level, Spectral centroid | [#89](https://github.com/ion-cascade/conductor/issues/89) |
| The Rhythms | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| The Sad Choir | Crossfade | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Tools Of Construction | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Tribal House Atmosphere | Matched | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Vocal Percussion | Crossfade | Dominant frequency | [#87](https://github.com/ion-cascade/conductor/issues/87) |
| Warm Bell Pad | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Water Comb | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Water Gear | Matched | Spectral centroid | [#88](https://github.com/ion-cascade/conductor/issues/88) |
| Water Keys | Matched | Spectral centroid | [#88](https://github.com/ion-cascade/conductor/issues/88) |
| Watery Bells | Matched | Level | [#86](https://github.com/ion-cascade/conductor/issues/86) |
| Woosh Snaps | Matched | Level, Dominant frequency | [#89](https://github.com/ion-cascade/conductor/issues/89) |

## How to interpret these results

The audio checks compare the same MIDI before and after saving, reopening and reconnecting. They require a level difference below 1 dB, a dominant frequency change no greater than 10 Hz and a spectral centroid change below 15% relative to the reopened render. Each output must peak above −60 dBFS with a rounded silent fraction below 0.98.

A failure can occur even when the audio is identical. Drifting Choir peaked at −67.865 dBFS on both sides. Other presets varied during uninterrupted playback. Changing gain, lengthening notes or keeping only a successful first pair would invalidate the comparison.

[Original measurements](alchemy-qualification.md) · [Controls recall](alchemy-controls-recall.md) · [Follow-up plan](https://github.com/ion-cascade/conductor/issues/73#issuecomment-8105398489)
