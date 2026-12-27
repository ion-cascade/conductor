<p align="center">
  <img src="docs/assets/conductor-banner.svg" alt="Ion Cascade Conductor" width="1280" />
</p>

<p align="center">
  <strong>A native MCP server for Apple Logic Pro, maintained by Ion Cascade.</strong>
</p>

<p align="center">
  <a href="https://github.com/ion-cascade/conductor/releases/latest"><img src="https://img.shields.io/github/v/release/ion-cascade/conductor?label=latest%20release" alt="Latest Conductor release" /></a>
</p>

<p align="center">
  <a href="https://github.com/ion-cascade/conductor/releases/latest">Download latest release</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="docs/conductor/compatibility.md">Compatibility</a> ·
  <a href="docs/API.md">API reference</a>
</p>

Conductor connects an MCP client to your live Logic Pro session on a Mac. It reads tracks, regions, Mixer strips and inserts, applies supported edits, and verifies the results against Logic or the resulting files. The optional SSH relay lets a client on another computer control the same Mac session.

## Get started

1. Download the versioned source archive and `SHA256SUMS` from the [latest GitHub release](https://github.com/ion-cascade/conductor/releases/latest).
2. Verify and extract the archive, then run `./Scripts/install.sh` on the Mac that runs Logic. The installer builds Conductor with Apple’s Swift toolchain and keeps the previous installed release available for rollback. [Install, update and roll back](docs/conductor/install.md)
3. Start the bridge in Mac Terminal and connect your MCP client locally or over SSH. [Connect an MCP client](docs/conductor/remote-bridge.md)
4. Open a disposable Logic project in the foreground. Read `logic://system/health`, `logic://project/info` and `logic://tracks` to check that the server sees the project and tracks you expect.

Use the [compatibility matrix](docs/conductor/compatibility.md) to check the tested setup and the requirements for each workflow. The [latest release notes](https://github.com/ion-cascade/conductor/releases/latest) link to the source archive, checksums and native qualification receipt.

## Alchemy qualification for 1.20.0

**Unreleased.** The [candidate index](docs/conductor/alchemy-factory.md) covers all 458 factory revisions on the test Mac. We carried forward 397 passes and verified 57 more. Disjointed, Kaleidoscope Skies, Nitrogen Port and Raufarholshellir Crystals remain browse-only. See the [measurements and release criteria](docs/conductor/alchemy-variation.md).

## Alchemy in Conductor 1.19

[Find a factory preset](https://github.com/ion-cascade/conductor/blob/v1.19.0/docs/conductor/alchemy-factory.md) before initializing the instrument. Of 458 settings on the tested Mac, **397 passed** native readback and audio checks. Use Editor for 381 and [Controls view](docs/conductor/alchemy-controls-recall.md) for the other 16. You can browse the [61 restricted presets](docs/conductor/alchemy-restrictions.md), but Conductor will refuse to load them.

**Save a project copy first.** Logic Pro 13.0.1 can quit during project opening, editor access or large Controls reads. If it quits, reopen the saved copy, reconnect and read the instrument again. Conductor rejects stale references and never automatically repeats an interrupted write.

### What changed

- [Shape a sound](docs/conductor/alchemy.md) with granular and additive modes on sources A–D and check both morph controls after reopening.
- [Import samples](docs/conductor/alchemy-119.md#import-modes-on-the-mac-mini) and verify the media, zone mapping and selected instrument before committing an edit.
- [Identify Browse, Simple and Advanced](docs/conductor/alchemy-119.md#reading-the-alchemy-tab) from native readback, including when editors share the same dimensions.

[Mac mini results and recovery](docs/conductor/compatibility.md#alchemy-in-119) · [1.20.0 factory qualification](https://github.com/ion-cascade/conductor/milestone/25)

## Workflows

| Area | What you can do |
| --- | --- |
| Transport and session | Read the open project and visible tracks. Play, stop and locate an exact musical position. |
| Arrangement | Scan Arrange viewports for offscreen audio or MIDI regions, then move or trim a bound region. Set audio-region gain and standard linear fades. |
| Track automation | Create and edit supported Volume and absolute Pan points, move a Volume point, or shape a flat segment by inserting one control point. |
| MIDI | Import and export track MIDI. Edit an existing note’s pitch, start, length and velocity, or change an existing Expression (CC11) event. |
| Composition | Read whole-bar Chord Track events, change a supported chord quality, and change which chords a Keyboard Player region follows. |
| Live Loops | Read a bounded grid and launch or stop one referenced, selected cell. |
| Notation | Read one selected MIDI region in the Score Editor and export verified single-part MusicXML. |
| Browser | Search visible instrument patches and load an exact result onto the selected software instrument track. |
| Alchemy | [Build and recall a sound](docs/conductor/alchemy.md) from presets, samples or an initialized patch. Edit sources, filters, modulation and effects. [Check preset availability](docs/conductor/alchemy-factory.md) and [Logic recovery steps](docs/conductor/compatibility.md#alchemy-in-118). |
| Retro Synth | Read, initialize and edit 22 qualified Retro Synth Analog controls with snapshot guards. [Start a sound-design exercise](docs/conductor/retro-synth.md). |
| Mixer and inserts | Adjust a referenced strip. Read Channel EQ, apply supported Compressor presets and sidechains, bypass occupied inserts, and edit qualified mono Gain levels and Gain automation. |
| Render and delivery | Bounce an exact stereo or qualified 5.1 PCM range, export a bounded Dolby Atmos ADM BWF project, or deliver aligned stems with receipt verification and resume. |
| Stem Splitter and Step Sequencer | Separate audio into stems or individual drum kit pieces, or read and edit batches of Drum Machine Designer steps. |
| Audio analysis | Read an audio file’s format, levels and spectral measurements. |

[Workflow examples and command requirements](docs/API.md) · [Command parameters](docs/COMMAND-PARAMETERS.md)

## Read back your changes

| Result | What it means |
| --- | --- |
| **A — verified** | Logic or an independent file check confirmed the requested result. |
| **B — unverified** | An action may have taken effect. Inspect the current project before sending it again. |
| **C — refused or failed** | A requirement failed. Check the returned error and whether a write was attempted. |

Acquire a fresh reference after reopening or changing the project. For track and insert operations, use the reference returned by the current inventory. Track lists can report partial coverage when tracks are hidden, stacks are collapsed or the Arrange viewport is incomplete.

## Development

Build the source with `swift build -c release`. Run bridge tests with `python3 -m unittest discover -s tools -p 'test_*.py' -v`. Native acceptance uses a disposable Logic project and independent state or file readback. [Development notes](docs/conductor/development.md) · [Report an issue](https://github.com/ion-cascade/conductor/issues)

## Maintained by Ion Cascade

Ion Cascade maintains the full Conductor server, including native controls, project state, verification, export and the remote bridge. Conductor builds on the work of MongLong0214 and Kolton Jacobs and retains the upstream history and MIT licence. [Ion Cascade](https://github.com/ion-cascade) · [Attribution](NOTICE.md) · [MIT licence](LICENSE)
