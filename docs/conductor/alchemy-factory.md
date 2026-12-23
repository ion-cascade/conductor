# Alchemy factory presets

**398 of 458 presets passed both native and audio checks.** Each preset counts once, even when we tested both views.

- **382** passed both checks in Editor.
- **16** passed both checks only in [Controls view](alchemy-controls-recall.md).
- **55** kept the saved patch in Editor but failed the audio comparison.
- **5** changed in Editor with no passing Controls result.
- **0** still need individual tests.

Use Find to look up a preset, or choose a category. The Mac mini ran Logic Pro 13.0.1. The labels v and M give the installed file version and morph mode.

[Arpeggiated](#arpeggiated) · [Bass](#bass) · [Brass](#brass) · [Drums](#drums) · [Guitars](#guitars) · [Keyboard](#keyboard) · [Mallets](#mallets) · [Pad](#pad) · [Rhythmic](#rhythmic) · [Soundscapes](#soundscapes) · [Synth](#synth) · [Vocals](#vocals) · [Woodwinds](#woodwinds) · [Bundled](#bundled)

**Reopen** shows [native state](alchemy-reopened.md). Changed and its audio result refer to the original Editor test. The Controls result comes from a separate audio comparison with the instance kept in Controls. Match means the sound fingerprint was preserved. Analog Glide Lead uses a snapshot. Pending means only the [library checks](alchemy-qualification.md#factory-readback) are recorded here. [Factory coverage](https://github.com/ion-cascade/conductor/issues/73) remains open.

**Audio** covers the factory sound. Solo, Mix and Retest indicate passing comparisons. A mix can include other tracks. Exact means identical samples. See the [comparison rules](alchemy-qualification.md#what-the-audio-checks-measure), [edit failures](alchemy-qualification.md#master-pan-and-modulation) and [open release checks](https://github.com/ion-cascade/conductor/issues/78). When Logic changed a [loop crossfade](alchemy-qualification.md#factory-loop-crossfades) on reopening, Conductor blocks Editor recall. Use Controls only where the row says Controls passed.

## Arpeggiated

| Preset | Reopen · Audio |
| --- | --- |
| `Acoustic Cascades` · v166 · M2 | Match · Solo |
| `Analog Glide Arpeggiation` · v166 · M2 | Match · Solo |
| `Angle Of Elevation` · v166 · M2 | Match · Solo |
| `Another Time-Lapse` · v166 · M2 | Match · Mix |
| `Antique Oriental` · v166 · M2 | Match · Solo |
| `Arp Psychedelic Chord` · v166 · M2 | [Changed](alchemy-controls-recall.md#arp-psychedelic-chord) · Not rendered · [Controls failed](alchemy-controls-recall.md#arp-psychedelic-chord) (dominant frequency) |
| `Arp Voyage` · v166 · M2 | Match · Retest |
| `Chained Mail` · v166 · M2 | Match · Solo |
| `Chimes Of Our Life` · v166 · M2 | Match · Solo |
| `Coal Scuttler` · v166 · M2 | Match · Mix |
| `Cutie Pie` · v166 · M2 | Match · Solo |
| `Dancing Horses` · v166 · M2 | Match · Solo |
| `Deep and Groovy Overdrive` · v166 · M2 | Match · Solo |
| `Destination` · v166 · M2 | Match · Solo |
| `Dimension Vortex` · v166 · M2 | Match · Solo |
| `Distant Reflection` · v166 · M2 | Match · [Failed](alchemy-reopened.md#arpeggiated) |
| `Down The Road` · v166 · M2 | Match · Solo |
| `Dowsing Rod` · v166 · M2 | Match · Solo |
| `Ehh Ihh Ahh Ohh` · v166 · M2 | Match · Solo |
| `Fast Bass Patterns` · v166 · M2 | Match · Solo |
| `Fractal Chimes` · v166 · M2 | Match · Solo |
| `Gamelan Jam` · v166 · M2 | Match · Solo |
| `Ha-Ha Vocals` · v166 · M2 | Match · Solo |
| `Happy Splashes` · v166 · M2 | Match · Solo |
| `Having A Splashing Time` · v166 · M2 | Match · Solo |
| `Ice Arps` · v166 · M2 | Match · Solo |
| `Light Glider` · v162 · M2 | Match · Retest |
| `Meanwhile Motif` · v166 · M2 | Match · Solo |
| `Percussion Hit Loops` · v163 · M2 | Match · Mix |
| `Power Chords` · v166 · M3 | Match · Solo |
| `Rain In Heaven` · v166 · M2 | Match · Solo |
| `Rain on Windscreen` · v163 · M2 | Match · Solo |
| `River Silk` · v166 · M2 | Match · Solo |
| `Seahorse` · v166 · M2 | Match · Solo |
| `Secret Light` · v163 · M2 | Match · Solo |
| `Shifting Pattern Machine` · v166 · M2 | Match · Solo |
| `Split Personality` · v166 · M2 | Match · Solo |
| `Spring Splash` · v166 · M2 | Match · Solo |
| `Square Bell Patterns` · v166 · M2 | Match · [Failed](alchemy-reopened.md#arpeggiated) |
| `Staccato Arps` · v163 · M0 | Match · Solo |
| `Ta Ta Arps` · v163 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Exact · [Controls passed](alchemy-controls-recall.md) |
| `The Rhythms` · v166 · M3 | Match · [Failed](alchemy-reopened.md#arpeggiated) |
| `Tools Of Construction` · v166 · M2 | Match · [Failed](alchemy-reopened.md#arpeggiated) |

## Bass

| Preset | Reopen · Audio |
| --- | --- |
| `Analog Glide Lead` · v166 · M2 | Snapshot · Retest |
| `Aquifer Blockage` · v166 · M2 | Match · Solo |
| `Bamboo Slurp` · v166 · M2 | Match · Solo |
| `Blacksmith` · v166 · M2 | Match · Solo |
| `Brawler` · v162 · M2 | Match · Solo |
| `Crypt Bass` · v166 · M2 | Match · Solo |
| `Deep Jab` · v166 · M2 | Match · Solo |
| `Disturbed Drone` · v166 · M2 | Match · Solo |
| `Echo Back Bass` · v166 · M2 | Match · Solo |
| `Finders Keepers` · v166 · M2 | Match · Solo |
| `Hydro Sub` · v166 · M2 | Match · [Failed](alchemy-reopened.md#bass) |
| `Hypnotizing Lead` · v166 · M2 | Match · Solo |
| `Industrial Fluids` · v166 · M2 | Match · Solo |
| `Iron Conqueror` · v166 · M2 | Match · Solo |
| `Jug Bass` · v166 · M2 | Match · Solo |
| `Liquid Buzz` · v166 · M2 | Match · Solo |
| `Liquid Glide Bass` · v166 · M2 | Match · Solo |
| `Old Vinyl Piano Mallet` · v166 · M3 | [Changed](alchemy-qualification.md#morph-preset-markers) · Exact · [Controls passed](alchemy-controls-recall.md) |
| `Power Drone` · v163 · M2 | Match · Solo |
| `Rainy Tape Bass` · v166 · M2 | Match · Solo |
| `Scrapyard Bass` · v166 · M2 | Match · [Failed](alchemy-reopened.md#bass) |
| `Snapdragon` · v166 · M2 | Match · Solo |
| `Steam Reese` · v166 · M2 | Match · Solo |
| `Tinkling Party Dress` · v166 · M2 | Match · Solo |
| `Water Creature Bass` · v166 · M2 | Match · Solo |
| `Water Jug Smack Bass` · v163 · M2 | Match · Solo |
| `Water Shredder` · v166 · M2 | Match · Solo |
| `Wow Bass` · v166 · M2 | Match · Solo |

## Brass

| Preset | Reopen · Audio |
| --- | --- |
| `Brass Section` · v162 · M2 | Match · Mix |
| `Byzantium Reeds` · v166 · M2 | Match · Solo |
| `Jazz Club Trumpet` · v166 · M2 | Match · Solo |
| `Mountain Reeds` · v166 · M2 | Match · [Failed](alchemy-reopened.md#brass) |
| `Short Vox Brass` · v166 · M2 | Match · Solo |
| `Trumpet Fusion` · v166 · M2 | Match · Solo |

## Drums

| Preset | Reopen · Audio |
| --- | --- |
| `Age Of Steam Kit` · v166 · M2 | Match · Solo |
| `Buzz Gong` · v166 · M2 | Match · Solo |
| `Cymbal FX Kit` · v166 · M2 | Match · Solo |
| `Deep Hit` · v166 · M2 | Match · Solo |
| `Delay Percussion` · v166 · M2 | Match · Solo |
| `Dirty Quantum Water Jug` · v166 · M2 | Match · Solo |
| `Explore Top Drawer` · v166 · M2 | Match · Solo |
| `Gesture Drums` · v166 · M2 | Match · Mix |
| `Ice Fractures Kit` · v166 · M2 | Match · Solo |
| `Icelandic Choir SFX Kit` · v166 · M2 | Match · Solo |
| `Knocking Percussion` · v163 · M2 | Match · Solo |
| `Longevity` · v166 · M2 | Match · [Failed](alchemy-reopened.md#drums) |
| `Low Long Drums` · v166 · M2 | Match · Solo |
| `Massive Gong` · v166 · M2 | Match · Solo |
| `Metallic Impact` · v166 · M2 | Match · Solo |
| `Metallic Percussion` · v162 · M2 | Match · [Failed](alchemy-reopened.md#drums) |
| `Pebble Snare` · v163 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Quicksilver Multi SFX` · v163 · M2 | Match · Solo |
| `Rock Kicks` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Rock Percussion` · v166 · M2 | Match · Solo |
| `Seaweed Glitch Kit` · v163 · M2 | Match · Solo |
| `Snap Snare` · v166 · M2 | Match · Solo |
| `Splash Snare` · v166 · M2 | Match · Solo |
| `Steam Machine Kit` · v166 · M2 | Match · Solo |
| `Thunder Drum Kit` · v166 · M2 | Match · Solo |
| `Tin Can Hit` · v166 · M2 | Match · Solo |
| `Travelling Gong` · v166 · M2 | Match · Solo |
| `Tremolo Snare` · v166 · M2 | Match · Solo |
| `Trompong` · v166 · M2 | Match · Solo |
| `Underground Reservoir Tank FX Kit` · v166 · M2 | Match · Solo |
| `Warning Bell` · v166 · M2 | Match · Solo |
| `Water Jug Drums` · v166 · M2 | Match · Solo |
| `Whip Kit` · v166 · M2 | Match · Solo |
| `Woosh Snaps` · v166 · M2 | Match · [Failed](alchemy-reopened.md#drums) |

## Guitars

| Preset | Reopen · Audio |
| --- | --- |
| `80s Dream Guitar` · v166 · M2 | Match · Retest |
| `Ambient Guitar` · v166 · M2 | Match · Solo |
| `Beyond Overdrive Lead` · v163 · M2 | Match · Solo |
| `Black Overdrive` · v166 · M2 | Match · Solo |
| `British Overdrive` · v166 · M2 | Match · Solo |
| `Chorus Shimmers` · v166 · M2 | Match · Solo |
| `Chorused Glisters` · v166 · M2 | Match · Solo |
| `Crystal Steel` · v166 · M2 | Match · Solo |
| `Distorted Tremolo` · v166 · M2 | Match · Solo |
| `Dream and Mirage` · v166 · M2 | Match · Solo |
| `Dreamtime Pluck` · v166 · M2 | Match · Solo |
| `Freshman Burns` · v166 · M2 | Match · Solo |
| `Granular Tremolo Chorus` · v166 · M2 | Match · Solo |
| `Harmonic Heaven` · v166 · M2 | Match · Solo |
| `Harmonies` · v166 · M2 | Match · Solo |
| `Hybrid Guitar Piano` · v163 · M2 | Match · Solo |
| `Mirror Guitar` · v163 · M2 | Match · Solo |
| `Monet's Garden` · v166 · M2 | Match · Solo |
| `Multi String Pluck` · v166 · M2 | Match · Solo |
| `Octave Strums` · v166 · M2 | Match · Solo |
| `Oriental Nights` · v166 · M2 | Match · Solo |
| `Plucked Into Echoes` · v166 · M3 | Match · Solo |
| `Plucked Then Bowed Guitar` · v166 · M5 | Match · Solo |
| `Reversed Guitar` · v166 · M2 | Match · Solo |
| `Strange Stringed Thing` · v166 · M3 | Match · Solo |
| `Struck Metal Drum` · v166 · M2 | Match · Solo |
| `Transformed Guitar` · v166 · M2 | Match · Solo |

## Keyboard

| Preset | Reopen · Audio |
| --- | --- |
| `Aquatic Mallets` · v166 · M2 | Match · Mix |
| `Fractal Strum` · v166 · M2 | Match · [Failed](alchemy-reopened.md#keyboard) |
| `Groundwater` · v166 · M2 | Match · Solo |
| `Ice Piano` · v166 · M2 | Match · Solo |
| `Ice Water Keys` · v166 · M2 | Match · Solo |
| `Magical Box` · v166 · M2 | Match · Solo |
| `Moon Water Keys` · v166 · M2 | Match · Solo |
| `Musical Box` · v166 · M2 | Match · Solo |
| `Old Dreams` · v163 · M2 | Match · Solo |
| `Pluck Me` · v166 · M2 | Match · Solo |
| `Raining Electric Piano` · v166 · M2 | Match · Solo |
| `Reservoir Rhodes` · v166 · M0 | Match · Solo |
| `River Spray` · v163 · M2 | Match · Solo |
| `Servo-Assisted` · v166 · M2 | Match · [Failed](alchemy-reopened.md#keyboard) |
| `Splashy Keys` · v162 · M2 | Match · Solo |
| `Steampunk Piano` · v166 · M2 | Match · Solo |
| `Strings Of Distant Lands` · v166 · M2 | Match · Solo |
| `Sun Setting in Bora Bora` · v166 · M2 | Match · Solo |
| `Sweet Bell` · v166 · M2 | Match · Solo |
| `The Wonder` · v166 · M2 | Match · Solo |
| `Tin Piano` · v166 · M2 | Match · Solo |
| `Water Jug Clockwork` · v166 · M2 | Match · Solo |
| `Water Keys` · v166 · M2 | Match · [Failed](alchemy-reopened.md#keyboard) |
| `Watery Electric Piano` · v166 · M2 | Match · Solo |

## Mallets

| Preset | Reopen · Audio |
| --- | --- |
| `Balinese Dawn` · v166 · M2 | Match · Mix |
| `Baroque` · v166 · M2 | Match · Solo |
| `Bellophon` · v166 · M2 | Match · [Failed](alchemy-reopened.md#mallets) |
| `Bendy Bowl` · v166 · M2 | Match · Solo |
| `Caught In A Deep Thought` · v166 · M2 | Match · Solo |
| `Chiming Bells` · v166 · M2 | Match · Solo |
| `Chrysalis` · v166 · M1 | Match · [Failed](alchemy-reopened.md#mallets) |
| `Clockwork Piano` · v166 · M2 | Match · Solo |
| `Dreamy Bells` · v166 · M2 | Match · Solo |
| `Droplet Harp` · v166 · M2 | Match · Solo |
| `Dulcimer Wash` · v166 · M2 | Match · Solo |
| `Echo Chimes` · v166 · M2 | Match · Solo |
| `Filter Synth` · v166 · M2 | Match · Solo |
| `Gothic Bells` · v166 · M2 | Match · [Failed](alchemy-reopened.md#mallets) |
| `Lonely Beacon` · v166 · M2 | Match · Solo |
| `Magic Lantern` · v166 · M2 | Match · Solo |
| `Mallet Sticks` · v166 · M2 | Match · Solo |
| `Metallic Bell Atmosphere` · v166 · M2 | Match · Solo |
| `Oil Can Keys` · v166 · M2 | Match · Solo |
| `Pizzicato Wet Cave` · v166 · M2 | Match · Solo |
| `Prismatic Bell` · v166 · M3 | Match · Solo |
| `Raufarholshellir Crystals` · v166 · M2 | Match · [Failed](alchemy-reopened.md#mallets) |
| `Rusty Water Contraption` · v166 · M2 | Match · Solo |
| `Scarlett Bell` · v166 · M2 | Match · Solo |
| `Trembles` · v166 · M2 | Match · Solo |
| `Tuned Gongs` · v166 · M2 | Match · Solo |
| `Warm Bell Pad` · v166 · M2 | Match · [Failed](alchemy-reopened.md#mallets) |
| `Water Drop Sticks` · v166 · M2 | Match · Solo |
| `Watery Bells` · v166 · M2 | Match · [Failed](alchemy-reopened.md#mallets) |
| `Woodblock Space` · v166 · M2 | Match · Solo |

## Pad

| Preset | Reopen · Audio |
| --- | --- |
| `90s Luscious Pad` · v166 · M3 | Match · Solo |
| `Abstracted Possibilities` · v166 · M2 | Match · Solo |
| `Altruistic Deception` · v166 · M2 | Match · Solo |
| `Aquaponics` · v166 · M2 | Match · Solo |
| `Aquatic Symphony` · v166 · M2 | Match · Solo |
| `Aquatic Undertow` · v166 · M2 | Match · Solo |
| `Artificial` · v166 · M2 | Match · Solo |
| `Ashes Of Time` · v166 · M2 | Match · Solo |
| `At the Beach` · v166 · M2 | Match · Solo |
| `Atlantean Bells` · v166 · M2 | Match · Solo |
| `Beneath The Waves` · v166 · M2 | Match · Solo |
| `Carrier Wave Goodbye` · v162 · M2 | Match · Solo |
| `Catalyst` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Cirrus Clouds` · v166 · M2 | Match · Solo |
| `Cistern Strings` · v166 · M2 | Match · Solo |
| `Cloud Chamber` · v163 · M2 | Match · Solo |
| `Darkness Beyond` · v166 · M2 | Match · Solo |
| `Distant Ocean Pad` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Ebb and Flow` · v166 · M3 | Match · Solo |
| `Emerging From Ice` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `False Identity` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Fathers` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Flickering Light Waves` · v166 · M2 | Match · Solo |
| `Fractal Wind` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Futuristic` · v166 · M2 | Match · Solo |
| `Glassy Sheen Pad` · v166 · M2 | Match · Solo |
| `Gliding Through Space` · v163 · M2 | Match · Solo |
| `Glorious Sunrise` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Grey Worlds` · v166 · M2 | Match · Solo |
| `High Tension` · v166 · M2 | Match · Solo |
| `Icarus` · v166 · M3 | Match · Solo |
| `Ice Cutter` · v166 · M2 | Match · Solo |
| `Jupiter Red` · v166 · M2 | Match · Solo |
| `Klystron` · v166 · M2 | Match · Solo |
| `Living History` · v166 · M3 | Match · Solo |
| `Luscious Ambient Patterns` · v166 · M2 | Match · Solo |
| `Moving Through Clouds` · v166 · M2 | Match · Solo |
| `Noisy Organic Pad` · v166 · M2 | Match · Solo |
| `Ocean Dawning` · v166 · M2 | Match · Solo |
| `Oceanic Gliss Pad` · v163 · M2 | Match · Solo |
| `Oceanic Interference` · v166 · M3 | Match · Solo |
| `Oculus Euchronia` · v166 · M2 | Match · Solo |
| `Open Wormhole` · v166 · M2 | Match · Solo |
| `Orbital Engines` · v163 · M2 | Match · Solo |
| `Positronic Consciousness` · v163 · M2 | Match · Solo |
| `Retrotronics` · v166 · M2 | Match · Solo |
| `Rippling Chaos` · v166 · M2 | Match · Solo |
| `Simple Space` · v166 · M2 | Match · Solo |
| `Siren Ensemble` · v166 · M2 | Match · Solo |
| `Siren's Call` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Slow Space Drift` · v166 · M2 | Match · Solo |
| `Space Sentinel` · v166 · M2 | Match · Solo |
| `Space Walk` · v166 · M2 | Match · Solo |
| `Sparse Beauty` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Steam Choir` · v166 · M2 | Match · Solo |
| `Sympathetic` · v166 · M2 | Match · Solo |
| `Tesla Waves` · v166 · M2 | Match · Solo |
| `The Cave` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `The Retreat` · v166 · M3 | Match · Solo |
| `Those Insects` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Through the Void` · v166 · M3 | Match · Solo |
| `Vortex Distortion` · v166 · M2 | Match · Solo |
| `Water Comb` · v166 · M2 | Match · [Failed](alchemy-reopened.md#pad) |
| `Whistle Birth` · v166 · M2 | Match · Solo |
| `Winds Of Change` · v166 · M2 | Match · Solo |

## Rhythmic

| Preset | Reopen · Audio |
| --- | --- |
| `Andromeda Probe` · v166 · M2 | Match · Solo |
| `Artificial Brain` · v166 · M2 | Match · Solo |
| `At The Ruins` · v166 · M2 | Match · Solo |
| `Awaking` · v166 · M2 | Match · Solo |
| `Beautiful Layered Lead` · v166 · M2 | Match · Solo |
| `Bizarre Bits` · v166 · M2 | Match · Solo |
| `Broken Pawnshop Guitar` · v163 · M2 | Match · Solo |
| `Buss Bar` · v166 · M2 | Match · Solo |
| `C64 Multiplexer` · v166 · M2 | Match · Solo |
| `Clock Organ` · v166 · M2 | Match · Solo |
| `Clockwork Grooves` · v166 · M3 | Match · Solo |
| `Clockwork Guitar` · v166 · M2 | Match · Solo |
| `Coming Battle` · v166 · M2 | Match · Solo |
| `Contrapuntal` · v166 · M2 | Match · Solo |
| `Corroded Mechanism` · v166 · M2 | Match · Solo |
| `Daylight Transformation` · v166 · M2 | Match · Solo |
| `Deep Air Patterns` · v166 · M2 | Match · Solo |
| `Differential Red` · v166 · M2 | Match · Solo |
| `Endless Strummer` · v166 · M2 | [Changed](alchemy-controls-recall.md#endless-strummer) · Not rendered · [Controls passed](alchemy-controls-recall.md) |
| `Grunge Rider` · v166 · M2 | Match · Solo |
| `Guitar Machine Chaos` · v162 · M2 | Match · Solo |
| `Hammer And Tongs` · v166 · M2 | Match · Solo |
| `Hawser Grunge` · v166 · M2 | Match · Solo |
| `Hold Me` · v166 · M2 | Match · Solo |
| `Impact Atmosphere` · v166 · M2 | Match · Solo |
| `Impact Suspense` · v166 · M2 | Match · Solo |
| `Jug Kalimba` · v166 · M2 | Match · Solo |
| `Liquid Chaos` · v162 · M3 | Match · [Failed](alchemy-reopened.md#rhythmic) |
| `Marching Forward` · v166 · M2 | Match · [Failed](alchemy-reopened.md#rhythmic) |
| `Messages From Space` · v166 · M2 | Match · Solo |
| `Microscopic Wave Machine` · v166 · M2 | Match · Solo |
| `Molecular Vibration` · v162 · M2 | Match · Solo |
| `Mud Flats` · v166 · M2 | Match · [Failed](alchemy-reopened.md#rhythmic) |
| `Random Phrase` · v166 · M2 | Match · [Failed](alchemy-reopened.md#rhythmic) |
| `Robotic Groove` · v166 · M2 | Match · Solo |
| `Sequential Acoustic Morphs` · v166 · M3 | [Changed](alchemy-qualification.md#morph-preset-markers) · Exact · [Controls passed](alchemy-controls-recall.md) |
| `Sequential Acoustics` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Exact · [Controls passed](alchemy-controls-recall.md) |
| `Spring Boing` · v166 · M2 | Match · Solo |
| `Steam Pressure` · v166 · M2 | Match · Solo |
| `Strange Geology` · v166 · M2 | Match · Solo |
| `Streaming Strummer` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Exact · [Controls passed](alchemy-controls-recall.md) |
| `Stutter Mechanoid` · v166 · M2 | Match · Solo |
| `Suspense` · v166 · M2 | Match · Solo |
| `Techno Tock` · v166 · M2 | Match · Solo |
| `Thumping Loop` · v166 · M2 | Match · Solo |
| `Traveller In Time` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Tribal House Atmosphere` · v166 · M2 | Match · [Failed](alchemy-reopened.md#rhythmic) |
| `Unstoppable Loop` · v166 · M3 | Match · Solo |
| `Vocoder Jangle` · v166 · M2 | Match · Solo |
| `War Of The Drums` · v163 · M2 | Match · Solo |
| `Water Gear` · v166 · M2 | Match · [Failed](alchemy-reopened.md#rhythmic) |
| `Wishing Well` · v166 · M2 | Match · Solo |

## Soundscapes

| Preset | Reopen · Audio |
| --- | --- |
| `Air and Water` · v166 · M2 | Match · Solo |
| `Alien Swarm` · v166 · M2 | Match · Solo |
| `Blow Hole` · v166 · M2 | Match · Solo |
| `Chantress` · v166 · M2 | Match · Solo |
| `Cold Sweat` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Contemporary Villain` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls failed](alchemy-controls-recall.md#contemporary-villain) (level) |
| `Crypt Crawlers` · v166 · M2 | Match · Solo |
| `Crystal Shards` · v166 · M2 | Match · Solo |
| `Deep Space Drone` · v166 · M2 | Match · Solo |
| `Demon Flange` · v166 · M2 | Match · Solo |
| `Dissonant Voices` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Distant Battle Horn` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Drifting Embers` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Dust of Yesteryear` · v166 · M3 | Match · Solo |
| `Endless Optimism` · v166 · M2 | Match · Solo |
| `Europa X-12` · v166 · M2 | Match · Solo |
| `Flying Through Clouds` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Glass Grumbles` · v166 · M2 | Match · Solo |
| `Hit Me` · v166 · M2 | Match · Solo |
| `Hush Voices` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Kaleidoscope Skies` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Let Her Go` · v166 · M2 | Match · Solo |
| `Metal Pipes` · v166 · M2 | Match · Solo |
| `Nitrogen Port` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · [Failed](alchemy-qualification.md#factory-loop-crossfades) · [Controls failed](alchemy-controls-recall.md#nitrogen-port) (near silence) |
| `Obscured Voices` · v166 · M2 | Match · Solo |
| `Organic Android` · v163 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · [Failed](alchemy-qualification.md#factory-loop-crossfades) · [Controls passed](alchemy-controls-recall.md) |
| `Persian Shack` · v166 · M2 | Match · Solo |
| `Ring Mod Atmosphere` · v166 · M2 | Match · Solo |
| `Scorch Marks` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Sleeping In The Hive` · v166 · M2 | Match · Solo |
| `Song of the Sea` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Subterranean Dream` · v166 · M2 | Match · [Failed](alchemy-reopened.md#soundscapes) |
| `Uncertain Voices` · v166 · M2 | Match · Solo |
| `Voice Of Sun` · v166 · M2 | Match · Solo |
| `Water Reflects Light` · v166 · M2 | Match · Solo |
| `Waves of Enlightenment` · v166 · M3 | Match · Solo |
| `Weather Pipes` · v166 · M3 | Match · Solo |
| `Whispered Dreams` · v166 · M2 | Match · Solo |

## Synth

| Preset | Reopen · Audio |
| --- | --- |
| `Amphibian` · v166 · M2 | Match · Solo |
| `Aqua Mallet` · v166 · M2 | Match · Solo |
| `Aqua Zither` · v166 · M2 | Match · Solo |
| `Aquatic Resonator` · v166 · M2 | Match · Solo |
| `Breath of Inspiration` · v166 · M2 | Match · Solo |
| `Chordal Perks` · v166 · M2 | Match · Solo |
| `Eastern Dream Vox` · v166 · M2 | Match · Solo |
| `Gliding Synth Lead` · v166 · M2 | Match · Solo |
| `Glowing Synth Lead` · v166 · M2 | Match · Solo |
| `Guitar Vox` · v166 · M2 | Match · Solo |
| `Melodious Vowel Piano-Duo` · v163 · M2 | Match · [Failed](alchemy-reopened.md#synth) |
| `Mystic Stringed Pluck` · v166 · M2 | Match · [Failed](alchemy-reopened.md#synth) |
| `Piranha Echo Lead` · v163 · M2 | Match · Solo |
| `Plastic Pizzicato` · v166 · M2 | Match · Solo |
| `Rainy Day Requiem` · v163 · M2 | Match · Solo |
| `Rainy Paradise` · v166 · M2 | Match · Solo |
| `Restrained Lead` · v166 · M2 | Match · Solo |
| `Sharp Start Synth` · v166 · M2 | Match · Solo |
| `Swampy Lead` · v166 · M2 | Match · Solo |
| `Synth String Section` · v166 · M2 | Match · Solo |
| `The Wet Wall` · v166 · M2 | Match · Solo |
| `Thunder Line` · v163 · M2 | Match · Solo |
| `Water Helicopter` · v163 · M2 | Match · Solo |
| `Watery Keys Falloff` · v166 · M2 | Match · Solo |
| `Wet Bar` · v166 · M2 | Match · Solo |

## Vocals

| Preset | Reopen · Audio |
| --- | --- |
| `Ah Breezes` · v162 · M2 | Match · Solo |
| `Alchemists Choir` · v166 · M2 | Match · Solo |
| `Amanda Ee-Aa Morph` · v162 · M2 | Match · Solo |
| `Anastacia Phrase Morphs` · v166 · M3 | Match · Solo |
| `Angelic Host` · v166 · M2 | Match · Solo |
| `Arcadia` · v162 · M2 | Match · Solo |
| `Art Duo` · v166 · M2 | Match · Solo |
| `Art Shimmer` · v162 · M3 | Match · Solo |
| `Bell Vox` · v163 · M2 | Match · Solo |
| `Call To Prayer` · v166 · M2 | Match · Solo |
| `Celtic Fairy` · v166 · M2 | Match · Solo |
| `Choir Of Darkness` · v166 · M2 | Match · Solo |
| `Choir-Female-Ee` · v166 · M2 | Match · Solo |
| `Choir-Female-Eh` · v166 · M2 | Match · Solo |
| `Choir-Female-Mm` · v166 · M2 | Match · Solo |
| `Choir-Female-Mm-Oo-Ah-Eh` · v166 · M2 | Match · Solo |
| `Choir-Female-Oh` · v166 · M2 | Match · Solo |
| `Choir-Female-Oo` · v166 · M2 | Match · Solo |
| `Choir-Male-Ee` · v166 · M2 | Match · Solo |
| `Choir-Male-Eh` · v166 · M2 | Match · Solo |
| `Choir-Male-Mm` · v166 · M2 | Match · Solo |
| `Choir-Male-Oh` · v166 · M2 | Match · Solo |
| `Choir-Male-Oo` · v166 · M2 | Match · Solo |
| `Choir-Mixed-Ee` · v166 · M2 | Match · Solo |
| `Choir-Mixed-Mm` · v166 · M2 | Match · Solo |
| `Choir-Mixed-Oh` · v166 · M2 | Match · Solo |
| `Choral Mist` · v166 · M2 | Match · Solo |
| `Chordal Vox` · v166 · M2 | Match · Solo |
| `Crow Girls` · v166 · M3 | Match · Solo |
| `Disjointed` · v166 · M2 | Match · [Failed](alchemy-reopened.md#vocals) |
| `Drifting Choir` · v162 · M2 | Match · [Failed](alchemy-reopened.md#vocals) |
| `Epilogue` · v166 · M2 | Match · Solo |
| `Female Choir` · v166 · M2 | Match · Solo |
| `Female Choir Morph` · v166 · M2 | Match · Solo |
| `Floating Dreams` · v166 · M2 | Match · Solo |
| `Ghosted` · v166 · M2 | Match · Solo |
| `Girls Choir 01` · v166 · M2 | Match · Solo |
| `Girls Choir 02` · v166 · M2 | Match · Solo |
| `Girls Choir Phrase Morph` · v166 · M2 | Match · Solo |
| `Girls Choir-Aa` · v166 · M2 | Match · Solo |
| `Girls Choir-AyEeAhOh` · v166 · M2 | Match · Solo |
| `Girls Choir-Ee` · v166 · M2 | Match · Solo |
| `Girls Choir-Eh` · v166 · M2 | Match · Solo |
| `Girls Choir-Mm` · v166 · M2 | Match · Solo |
| `Girls Choir-Morph Cloud` · v166 · M2 | Match · Solo |
| `Girls Choir-Oh` · v166 · M2 | Match · Solo |
| `Girls Choir-Oo` · v166 · M2 | Match · Solo |
| `Girls Choir-Staccato-Aa` · v166 · M2 | Match · Solo |
| `Girls Choir-Staccato-Da` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Girls Choir-Staccato-Ee` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Girls Choir-Staccato-La` · v166 · M2 | Match · Solo |
| `Girls Choir-Staccato-Oh` · v166 · M2 | Match · Solo |
| `Girls Choir-Staccato-Pa` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Girls Choir-Staccato-Ta` · v166 · M2 | Match · Solo |
| `Intimate Weavers` · v166 · M2 | Match · Solo |
| `LaLa Chorus` · v166 · M2 | Match · Solo |
| `Land Of Snow And Ice` · v166 · M2 | Match · Solo |
| `Lonely Dreams` · v166 · M2 | Match · [Failed](alchemy-reopened.md#vocals) |
| `Mournful` · v166 · M2 | Match · Solo |
| `Only Twilight` · v166 · M2 | Match · [Failed](alchemy-reopened.md#vocals) |
| `Pagan Assembly` · v166 · M2 | Match · Solo |
| `Radiant Cosmos` · v166 · M2 | Match · Solo |
| `Random Vowels` · v166 · M0 | Match · [Failed](alchemy-reopened.md#vocals) |
| `Rotating Vowels` · v166 · M2 | Match · Solo |
| `Scanners` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Serpent Singers` · v166 · M2 | Match · Solo |
| `Slavic Lands` · v166 · M2 | Match · [Failed](alchemy-reopened.md#vocals) |
| `Sound Cloud` · v166 · M2 | Match · Solo |
| `The Sad Choir` · v166 · M2 | [Changed](alchemy-controls-recall.md#the-sad-choir) · Not rendered · [Controls failed](alchemy-controls-recall.md#the-sad-choir) (level) |
| `Vocal Percussion` · v166 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · [Failed](alchemy-qualification.md#factory-loop-crossfades) · [Controls failed](alchemy-controls-recall.md#vocal-percussion) (dominant frequency) |

## Woodwinds

| Preset | Reopen · Audio |
| --- | --- |
| `Calliope Echoes` · v166 · M2 | Match · Solo |
| `Dream Flutes` · v166 · M2 | Match · Solo |
| `Emerald River` · v166 · M2 | Match · Solo |
| `Endless Didgeridoo 01` · v162 · M2 | Match · Solo |
| `Endless Didgeridoo 02` · v166 · M2 | Match · Solo |
| `Endless Didgeridoo 03` · v162 · M2 | Match · Solo |
| `Endless Didgeridoo 04` · v162 · M2 | Match · Solo |
| `Endless Didgeridoo 05` · v166 · M2 | Match · Solo |
| `Flute Hold` · v166 · M2 | Match · Solo |
| `Flute Noise` · v166 · M2 | Match · Solo |
| `Flute Phonics` · v166 · M2 | Match · Solo |
| `Nightfall` · v166 · M2 | Match · Solo |
| `Space Pan Flute` · v163 · M2 | [Changed](alchemy-qualification.md#factory-loop-crossfades) · Solo · [Controls passed](alchemy-controls-recall.md) |
| `Sweet Flute Pad` · v166 · M2 | Match · [Failed](alchemy-reopened.md#woodwinds) |

## Bundled

| Preset | Reopen · Audio |
| --- | --- |
| `#default` · v166 · M2 | Match · Solo |
| `#init` · v166 · M2 | Match · Solo |

On the qualification Mac, run `python3 Scripts/check-alchemy-coverage.py --installed` to compare the index with the installed library. Add `--render` to print the updated page.
