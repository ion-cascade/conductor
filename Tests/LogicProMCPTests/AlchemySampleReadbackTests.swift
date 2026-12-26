#if DEBUG
import AVFoundation
import Darwin
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySampleReadbackTests {
    private typealias Readback = AlchemySampleReadback

    /// Build a synthetic document with all typed controls. No bundled preset
    /// or recorded sample is needed to run these tests.
    func patch(source: String, zone: String, second: String = "") throws -> AlchemyPatch {
        var rows = ["<alchemypreset>", "Version = 166", "Name = Test", "Product = Alchemy", "<perform>"]
        func values(_ keys: String, _ value: String = "0.0000") {
            for name in keys.split(separator: " ") { rows.append("\(name) = \(value)") }
        }
        values("_RemixX _RemixY", "0.000")
        values("_XyPad1x _XyPad1y _XyPad2x _XyPad2y", "")
        for _ in 0..<9 {
            values("_Contrl1 _Contrl2 _Contrl3 _Contrl4 _Contrl5 _Contrl6 _Contrl7 _Contrl8", "0.000")
            values("_XyPad1x _XyPad1y _XyPad2x _XyPad2y _EnvAtt _EnvDec _EnvSust _EnvRel PerVol", "0.000")
        }
        rows.append("<filters>")
        values("F1On F2On F1Type F2Type", "0")
        values("F1Cut F1Res F1Drive F1FxMix F2Cut F2Res F2Drive F2FxMix FSerMix")
        rows.append("<master>")
        values("Volume Amp Pan TuneCrs TuneFine")
        rows += ["<morph>", "Opaque = unchanged"]
        values("MorAll MorLinMd MorLock S1MorOn S2MorOn S3MorOn S4MorOn", "0")
        values("MorAllX MorAllY")
        for (original, reference) in [(source, zone), (second, second), ("", ""), ("", "")] {
            rows += ["<source>", "SFile = " + original, "ZnNum = 1", "GpNum = 1", "SSpOn = 0"]
            values("SOn SVAOn SNsOn SAdOn SGrOn SGrMode SAdMode SKeyTrk SStereo SF1On SF2On SF3On", "0")
            values("SVAShpe", "Alchemy/Libraries/WaveOsc/Basic/Sine.raw")
            values("SAmp SPan STunCrs STunFin SFilMix SPos SStrtch SVAVol SVASym SVAPhas SVAUnis SVANOsc SVASync")
            values("SNsVol SNsHp SNsLp SAdVol SAdSym SAdPVar SAdNOsc SAdPtch SAdAmp SAdPan")
            values("SGrVol SGrSize SGrDens SGrRTim SGrRPan SGrTaps SGrSpac SSampVl")
            values("SF1Cut SF1Res SF1Drv SF2Cut SF2Res SF2Drv SF3Cut SF3Res SF3Drv")
            rows += ["<zone>", "ZnFile = " + reference, "ZnSmpOff = 0", "ZnSmpEnd = 0", "ZnLoopS = 1", "ZnLoopE = 2"]
        }
        rows += ["<modulators>", "LfoNum = 1", "AhdNum = 1", "<lfo>"]
        values("LfoBiPol LfoSync", "0")
        values("LfoRate LfoAttck LfoDelay LfoPhase")
        rows += ["<ahdsr>", "AhdSync = 0"]
        values("AhdAttck AhdHold AhdDecay AhdSustn AhdRelse")
        rows += ["<extensions>", "Unmapped = keep", ""]
        return try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
    }

    @Test func uncertainReadbackDistinguishesPriorOpaqueAndMediaChanges() throws {
        let disabled = try patch(source: "/private/fixture.wav", zone: "fixture.wav")
        var lines = disabled.lines
        let sourceA = try #require(lines.firstIndex(of: "SOn = 0"))
        lines[sourceA] = "SOn = 1"
        let prior = try AlchemyPatch(data: Data(lines.joined(separator: disabled.newline).utf8))
        var expected = prior
        try expected.apply(changes: ["source.a.pan": 0.277])
        let stale = Readback.SettingMismatch(before: prior, expected: expected, actual: prior,
                                            expectedDigest: nil, observedDigest: nil)
        #expect(stale.observed == stale.prior)
        #expect(stale.observed != stale.predicted)
        #expect(!stale.fieldsMatch && stale.samplesMatch)
        let text = expected.lines.joined(separator: expected.newline)
        let changed = try AlchemyPatch(data: Data(text.replacingOccurrences(
            of: "Opaque = unchanged", with: "Opaque = revised").utf8))
        let opaque = Readback.SettingMismatch(before: prior, expected: expected, actual: changed,
                                              expectedDigest: nil, observedDigest: nil)
        #expect(opaque.observed != opaque.prior && opaque.observed != opaque.predicted)
        #expect(opaque.fieldsMatch && opaque.samplesMatch)
        let media = Readback.SettingMismatch(before: prior, expected: expected, actual: expected,
                                             expectedDigest: "expected", observedDigest: nil)
        #expect(media.observed == media.predicted)
        #expect(media.fieldsMatch && !media.samplesMatch)
        let json = try JSONSerialization.data(withJSONObject: media.report)
        #expect(!String(decoding: json, as: UTF8.self).contains("fixture.wav"))
        #expect(media.report["sample_digest_matches"] as? Bool == false)
        #expect(media.report["observed_sound_fingerprint"] as? String == expected.soundFingerprint)
    }

    func fixture(_ run: (URL, URL, URL, URL) throws -> Void) throws {
        let manager = FileManager.default
        let temp = try #require(realpath(manager.temporaryDirectory.path, nil))
        defer { free(temp) }
        let root = URL(fileURLWithPath: String(cString: temp), isDirectory: true)
            .appendingPathComponent("SampleReadback-" + UUID().uuidString, isDirectory: true)
        let original = root.appendingPathComponent("Music/Tone.wav")
        let exported = root.appendingPathComponent("Fresh/Copy.acp")
        let companion = root.appendingPathComponent("Fresh/Copy/Tone.caf")
        try manager.createDirectory(at: original.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        try manager.createDirectory(at: companion.deletingLastPathComponent(), withIntermediateDirectories: true)
        try audio(original)
        try run(root, original, exported, companion)
    }

    func audio(_ url: URL, frames: Int = 35_000, channels: UInt32 = 2,
                       rate: Double = 48_000, changed: Bool = false, alac: Bool = false) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
        var settings = format.settings
        if alac {
            settings = [
                AVFormatIDKey: kAudioFormatAppleLossless, AVEncoderBitDepthHintKey: 16,
                AVSampleRateKey: rate, AVNumberOfChannelsKey: channels,
            ]
        }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = buffer.frameCapacity
        let output = try #require(buffer.floatChannelData)
        for channel in 0..<Int(channels) {
            for i in 0..<frames {
                output[channel][i] = Float((i + channel) % 64 - 32) / 128
            }
        }
        if changed { output[Int(channels) - 1][frames - 1] += 0.125 }
        try file.write(from: buffer)
    }

    @Test func identicalReplacementRequiresFreshSelectionBeforeLoading() throws {
        try fixture { home, original, _, _ in
            let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
            let other = original.deletingLastPathComponent().appendingPathComponent("Second.wav")
            try audio(other)
            let first = try library.sample(path: original.path)
            let second = try library.sample(path: other.path)
            try second.data.write(to: other, options: .atomic)
            let fresh = try library.sample(path: other.path)
            #expect(second.sha256 == fresh.sha256)
            #expect(second.revision != fresh.revision)
            var calls = 0
            #expect(throws: Readback.Failure.identity) {
                try AlchemySampleExpectation.withVerifiedInputs([first, second][...]) { calls += 1 }
            }
            #expect(throws: Readback.Failure.identity) {
                _ = try Readback.AdditiveInput(second, project: nil, library: library)
            }
            #expect(calls == 0)
            try AlchemySampleExpectation.withVerifiedInputs([first, fresh][...]) { calls += 1 }
            _ = try Readback.AdditiveInput(fresh, project: nil, library: library)
            #expect(calls == 1)
        }
    }

    @Test func fullKeyboardVerifiesLastCompanionAndRetainsAllInputRevisions() throws {
        try fixture { home, original, export, first in
            let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
            var samples = [try library.sample(path: original.path)]
            try audio(first)
            var rows = try patch(source: original.path, zone: first.path).lines
            let count = try #require(rows.firstIndex(of: "ZnNum = 1"))
            let zone = try #require(rows.firstIndex(of: "<zone>"))
            rows[count] = "ZnNum = 128"
            var mapped = [String]()
            for key in 1...127 {
                let url = home.appendingPathComponent("Music/Key-\(key).wav")
                let copy = first.deletingLastPathComponent().appendingPathComponent("Key-\(key).caf")
                try audio(url, frames: 512 + key)
                try audio(copy, frames: 512 + key)
                samples.append(try library.sample(path: url.path))
                mapped += ["<zone>", "ZnFile = " + copy.path]
            }
            rows.insert(contentsOf: mapped, at: zone + 6)
            let native = try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
            try native.data.write(to: export)
            let read = try AlchemySampleExpectation.withVerifiedInputs(samples[...]) {
                try Readback.observe(native, exportedAt: export, home: home)
            }
            #expect(read.patch.samplePaths == [original.path] + samples.map { $0.url.path })
            let end = samples[127]
            #expect(throws: Readback.Failure.identity) {
                try AlchemySampleExpectation.withVerifiedInputs(samples[...]) {
                    try end.data.write(to: end.url, options: .atomic)
                }
            }
            let last = first.deletingLastPathComponent().appendingPathComponent("Key-127.caf")
            try FileManager.default.removeItem(at: last)
            try audio(last, frames: 639, changed: true)
            #expect(throws: Readback.Failure.mismatch) {
                try Readback.observe(native, exportedAt: export, home: home)
            }
        }
    }

    @Test func everyZoneCompanionMustMatchItsIndependentOriginal() throws {
        try fixture { home, original, export, first in
            let second = first.deletingLastPathComponent().appendingPathComponent("High.caf")
            let other = home.appendingPathComponent("Music/High.wav")
            try audio(first)
            try audio(second, changed: true)
            try audio(other, changed: true)
            let base = try patch(source: original.path, zone: first.path)
            var rows = base.lines
            let count = try #require(rows.firstIndex(of: "ZnNum = 1"))
            let zone = try #require(rows.firstIndex(of: "<zone>"))
            rows[count] = "ZnNum = 2"
            rows.insert(contentsOf: ["<zone>", "ZnFile = " + second.path], at: zone + 6)
            let native = try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
            try native.data.write(to: export)
            let read = try Readback.observe(native, exportedAt: export, home: home)
            #expect(read.patch.samplePaths == [original.path, original.path, other.path])
            try FileManager.default.removeItem(at: second)
            try audio(second)
            #expect(throws: Readback.Failure.mismatch) {
                try Readback.observe(native, exportedAt: export, home: home)
            }
        }
    }

    @Test func consolidationRequiresBoundPackageAndCompleteAudio() throws {
        try fixture { home, original, _, _ in
            let project = home.appendingPathComponent("Work/Case.logicx", isDirectory: true)
            let peer = home.appendingPathComponent("Work/Other.logicx", isDirectory: true)
            let local = project.appendingPathComponent("Media/Alchemy Samples/Tone.wav")
            try FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: original, to: local)
            let expected = try patch(source: original.path, zone: original.path)
            let localPatch = try patch(source: local.path, zone: local.path)
            let digest = try Readback.observe(expected, exportedAt: nil, home: home).sampleDigest
            #expect(throws: Readback.Failure.path) {
                try Readback.observe(localPatch, exportedAt: nil, home: home, project: peer)
            }
            let current = try Readback.observe(localPatch, exportedAt: nil, home: home, project: project)
            #expect(Readback.matches(current, expected: expected, digest: digest, project: project))
            #expect(!Readback.matches(current, expected: expected, digest: digest, project: peer))
            var changed = expected
            try changed.apply(changes: ["master.volume": 0.3])
            #expect(!Readback.matches(current, expected: changed, digest: digest, project: project))
            try audio(local, changed: true)
            let replaced = try Readback.observe(localPatch, exportedAt: nil, home: home, project: project)
            #expect(!Readback.matches(replaced, expected: expected, digest: digest, project: project))
        }
    }

    @Test func nativeLosslessCompanionBecomesAStableOriginalAfterExportRemoval() throws {
        try fixture { home, original, exported, companion in
            try audio(companion, alac: true)
            let prepared = try patch(source: original.path, zone: original.path)
            let read = try patch(source: "~/Music/Tone.wav", zone: "~/Fresh/Copy/Tone.caf")
            try read.data.write(to: exported)
            let native = try Readback.observe(read, exportedAt: exported, home: home)
            let verified = native.patch
            #expect(native.sampleDigest?.count == 64)
            #expect(native.sourceDigests.keys.sorted() == ["a"])
            #expect(verified.data == prepared.data)
            #expect(verified.snapshot == prepared.snapshot)
            try FileManager.default.removeItem(at: exported.deletingLastPathComponent())
            let reopened = try Readback.observe(verified, exportedAt: nil, home: home)
            #expect(reopened.patch.samplePaths == [original.path, original.path])
            #expect(reopened.patch.snapshot == prepared.snapshot)
            #expect(reopened.sourceDigests == native.sourceDigests)
            #expect(reopened.sampleDigest == native.sampleDigest)
        }
    }

    @Test func mismatchedLaterChannelFrameRateLengthOrChannelsRefuse() throws {
        try fixture { home, original, exported, companion in
            let read = try patch(source: original.path, zone: companion.path)
            try read.data.write(to: exported)
            for i in 0..<4 {
                try audio(companion, frames: i == 0 ? 34_999 : 35_000, channels: i == 1 ? 1 : 2,
                          rate: i == 2 ? 44_100 : 48_000, changed: i == 3)
                #expect(throws: Readback.Failure.mismatch) {
                    try Readback.canonical(read, exportedAt: exported, home: home)
                }
                try FileManager.default.removeItem(at: companion)
            }
        }
    }

    @Test func onlyTheBoundExportCanAuthorizeItsOwnCompanion() throws {
        try fixture { home, original, exported, companion in
            try audio(companion)
            let read = try patch(source: original.path, zone: companion.path)
            #expect(throws: Readback.Failure.self) {
                try Readback.canonical(read, exportedAt: nil, home: home)
            }
            let unrelated = exported.deletingLastPathComponent().appendingPathComponent("Other.acp")
            try read.data.write(to: unrelated)
            #expect(throws: Readback.Failure.self) {
                try Readback.canonical(read, exportedAt: unrelated, home: home)
            }
            try Data("a different export".utf8).write(to: exported)
            #expect(throws: Readback.Failure.identity) {
                try Readback.canonical(read, exportedAt: exported, home: home)
            }
        }
    }

    @Test func missingSourceAndUnsafeOriginalOrCompanionPathsRefuse() throws {
        try fixture { home, original, exported, companion in
            let manager = FileManager.default
            let alias = original.deletingLastPathComponent().appendingPathComponent("Alias.wav")
            try manager.createSymbolicLink(at: alias, withDestinationURL: original)
            let parentAlias = home.appendingPathComponent("Music/Alias", isDirectory: true)
            try manager.createSymbolicLink(at: parentAlias, withDestinationURL: original.deletingLastPathComponent())
            for raw in ["~/Music/Missing.wav", alias.path, "~/Music/Alias/Tone.wav", "~/Music/../Music/Tone.wav",
                        "Music/Tone.wav", "/dev/null", "~/Music/Tone.aaz", "~/Music/.hidden.wav"] {
                let invalid = try patch(source: raw, zone: raw)
                #expect(throws: Readback.Failure.self) {
                    try Readback.canonical(invalid, exportedAt: nil, home: home)
                }
            }
            let read = try patch(source: original.path, zone: companion.path)
            try read.data.write(to: exported)
            let outside = home.appendingPathComponent("Fresh/Outside.caf")
            try audio(outside)
            try manager.createSymbolicLink(at: companion, withDestinationURL: outside)
            #expect(throws: Readback.Failure.path) {
                try Readback.canonical(read, exportedAt: exported, home: home)
            }
            try manager.removeItem(at: companion)
            try manager.moveItem(at: outside, to: companion)
            try manager.removeItem(at: original)
            #expect(throws: Readback.Failure.path) {
                try Readback.canonical(read, exportedAt: exported, home: home)
            }
        }
    }

    @Test func consolidatedZonesRequireMatchingPackageMembers() throws {
        try fixture { home, original, exported, companion in
            let manager = FileManager.default
            let project = home.appendingPathComponent("Test.logicx", isDirectory: true)
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            try manager.createDirectory(at: media, withIntermediateDirectories: true)
            let first = media.appendingPathComponent("Tone.wav")
            let second = media.appendingPathComponent("High.wav")
            let high = companion.deletingLastPathComponent().appendingPathComponent("High.caf")
            try manager.moveItem(at: original, to: first)
            try audio(companion)
            try audio(second, changed: true)
            try audio(high, changed: true)
            var rows = try patch(source: first.path, zone: companion.path).lines
            let count = try #require(rows.firstIndex(of: "ZnNum = 1"))
            let start = try #require(rows.firstIndex(of: "<zone>"))
            rows[count] = "ZnNum = 2"
            var extra = Array(rows[start..<(start + 6)])
            extra[1] = "ZnFile = " + high.path
            rows.insert(contentsOf: extra, at: start + 6)
            let read = try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
            try read.data.write(to: exported)
            func observe() throws -> AlchemyPatch {
                try Readback.canonical(read, exportedAt: exported, home: home, project: project)
            }
            let observed = try observe()
            #expect(observed.samplePaths == [first.path, first.path, second.path])
            let external = home.appendingPathComponent("Music/High.wav")
            try manager.moveItem(at: second, to: external)
            #expect(throws: Readback.Failure.path) { try observe() }
            try audio(second)
            #expect(throws: Readback.Failure.mismatch) { try observe() }
        }
    }

    @Test func sourceIdentityIsIndependentAndAllReferencedFilesAreChecked() throws {
        try fixture { home, original, exported, companion in
            let other = home.appendingPathComponent("Music/Logic Pro Library.bundle/Samples/Alchemy Samples/Other.wav")
            try FileManager.default.createDirectory(at: other.deletingLastPathComponent(), withIntermediateDirectories: true)
            try audio(other, changed: true)
            try audio(companion)
            let read = try patch(source: original.path, zone: companion.path, second: other.path)
            try read.data.write(to: exported)
            let verified = try Readback.canonical(read, exportedAt: exported, home: home)
            #expect(verified.samplePaths == [original.path, original.path, other.path, other.path])
            let cross = try patch(source: other.path, zone: companion.path, second: original.path)
            try cross.data.write(to: exported)
            #expect(throws: Readback.Failure.mismatch) {
                try Readback.canonical(cross, exportedAt: exported, home: home)
            }
            try FileManager.default.removeItem(at: other)
            #expect(throws: Readback.Failure.path) {
                try Readback.canonical(verified, exportedAt: nil, home: home)
            }
        }
    }

    @Test func laterReplacementInvalidatesPreviouslyDecodedSource() throws {
        try fixture { _, original, _, _ in
            let decoder = Readback.Decoder()
            _ = try decoder.audio(original)
            try FileManager.default.removeItem(at: original)
            try audio(original)
            #expect(throws: Readback.Failure.identity) { try decoder.renew() }
        }
    }

    @Test func aSecondOrUnparsedFileAssignmentCannotEvadeTheReader() throws {
        let dry = try patch(source: "", zone: "")
        for extra in ["SFile = ", " sfile=~/Music/Unknown.wav", "ZnFile = ~/Music/Unknown.wav"] {
            let text = String(decoding: dry.data, as: UTF8.self)
                .replacingOccurrences(of: "<source>", with: "<source>\r\n" + extra)
            let invalid = try AlchemyPatch(data: Data(text.utf8))
            #expect(throws: Readback.Failure.layout) {
                try Readback.canonical(invalid, exportedAt: nil)
            }
        }
    }

    @Test func zoneBeforeFirstSourceCannotHideAFileInADryPreset() throws {
        let dry = try patch(source: "", zone: "")
        let text = String(decoding: dry.data, as: UTF8.self).replacingOccurrences(
            of: "<filters>", with: "<zone>\r\nZnFile = ~/Music/Orphan.wav\r\n<filters>"
        )
        let orphan = try AlchemyPatch(data: Data(text.utf8))
        #expect(orphan.samplePaths.isEmpty)
        #expect(throws: Readback.Failure.layout) {
            try Readback.canonical(orphan, exportedAt: nil)
        }
    }

    @Test func replacingOneSourceInPlaceChangesItsAudioIdentityEvenWithTheSamePaths() throws {
        try fixture { home, original, _, _ in
            let other = home.appendingPathComponent("Music/Other.wav")
            try audio(other)
            let input = try patch(source: original.path, zone: original.path, second: other.path)
            let first = try Readback.observe(input, exportedAt: nil, home: home)
            try FileManager.default.removeItem(at: original)
            try audio(original, changed: true)
            let second = try Readback.observe(input, exportedAt: nil, home: home)
            #expect(first.patch.snapshot == second.patch.snapshot)
            #expect(first.sampleDigest != second.sampleDigest)
            #expect(first.sourceDigests["a"] != second.sourceDigests["a"])
            #expect(first.sourceDigests["b"] != nil)
            #expect(first.sourceDigests["b"] == second.sourceDigests["b"])
            let swapped = try patch(source: other.path, zone: other.path, second: original.path)
            let moved = try Readback.observe(swapped, exportedAt: nil, home: home)
            #expect(second.sampleDigest != moved.sampleDigest)
        }
    }

    @Test func additiveDragRequiresOrdinaryMusicOrTheBoundProjectSample() throws {
        try fixture { home, original, _, _ in
            let library = AlchemyLibrary(home: home, resources: home)
            let project = home.appendingPathComponent("Music/Bound.logicx", isDirectory: true)
            let other = home.appendingPathComponent("Music/Other.logicx", isDirectory: true)
            let file = other.appendingPathComponent("Media/Alchemy Samples/Tone.wav")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: original, to: file)
            let copied = try library.sample(path: file.path)
            var attempts = [String]()
            func drag(_ input: Readback.AdditiveInput) { attempts.append(input.sample.url.path) }
            #expect(throws: Readback.Failure.path) {
                try drag(Readback.AdditiveInput(copied, project: project, library: library))
            }
            #expect(attempts.isEmpty)
            let normal = try library.sample(path: original.path)
            try drag(Readback.AdditiveInput(normal, project: project, library: library))
            try drag(Readback.AdditiveInput(copied, project: other, library: library))
            #expect(attempts == [original.path, file.path])
        }
    }

    @Test func precisionLossIsRejectedBeforeLoad() throws {
        try fixture { home, original, _, _ in
            let input = try patch(source: original.path, zone: original.path)
            for (type, depth) in [(1, 32), (3, 64)] {
                var wav = Data("RIFF".utf8)
                func put(_ word: Int, bytes: Int) {
                    for i in 0..<bytes { wav.append(UInt8(truncatingIfNeeded: word >> (8 * i))) }
                }
                let stride = depth / 8
                let length = 128 * stride
                put(36 + length, bytes: 4)
                wav.append(contentsOf: "WAVEfmt ".utf8)
                put(16, bytes: 4)
                put(type, bytes: 2)
                put(1, bytes: 2)
                put(48_000, bytes: 4)
                put(48_000 * stride, bytes: 4)
                put(stride, bytes: 2)
                put(depth, bytes: 2)
                wav.append(contentsOf: "data".utf8)
                put(length, bytes: 4)
                wav.append(Data(count: length))
                try wav.write(to: original)
                #expect(throws: Readback.Failure.audio) {
                    try Readback.observe(input, exportedAt: nil, home: home)
                }
                let revision = try #require(AlchemyAnalysisFile.revision(of: original))
                let selected = AlchemyLibrary.Sample(url: original, revision: revision, data: wav,
                    sha256: AlchemyLibrary.digest(wav), sampleRate: 48_000, channels: 1, frames: 128)
                let library = AlchemyLibrary(home: home, resources: home)
                var attempts = 0
                func drag(_ input: Readback.AdditiveInput) { attempts += 1 }
                #expect(throws: Readback.Failure.audio) {
                    try drag(Readback.AdditiveInput(selected, project: nil, library: library))
                }
                #expect(attempts == 0)
            }
        }
    }

    @Test(arguments: [false, true])
    func zoneLayoutMustBeCompleteBeforeResolvingAudio(withMedia: Bool) throws {
        let path = withMedia ? "/private/unresolved.wav" : ""
        let input = try patch(source: path, zone: path)
        let original = String(decoding: input.data, as: UTF8.self)
        for (key, value) in [
            ("<zone>", "<other>\r\n<zone>"),
            ("ZnNum = 1", "ZnNum = 1\r\n znnum=0"),
            ("ZnNum = 1", "ZnNum = 01"),
            ("ZnNum = 1", "ZnNum = 2"),
            ("ZnNum = 1", ""),
            ("ZnFile = " + path, ""),
            ("SFile = " + path, ""),
        ] {
            let text = original.replacingOccurrences(of: key, with: value)
            let broken = try AlchemyPatch(data: Data(text.utf8))
            #expect(throws: Readback.Failure.layout) {
                try Readback.observe(broken, exportedAt: nil)
            }
        }
    }

    @Test func sampleFreePresetIsUnchanged() throws {
        let dry = try patch(source: "", zone: "")
        let verified = try Readback.canonical(dry, exportedAt: nil)
        #expect(verified.data == dry.data)
        #expect(try Readback.sampleDigest(verified) == nil)
        #expect(try Readback.observe(verified, exportedAt: nil).sourceDigests.isEmpty)
    }
}

extension AlchemySampleReadbackTests {
    private func additive(_ zone: URL, second: String = "") throws -> AlchemyPatch {
        var rows = try patch(source: "~/Music/Tone.wav", zone: zone.path, second: second).lines
        for key in ["SOn", "SAdOn", "SAdMode"] {
            let index = try #require(rows.firstIndex(of: key + " = 0"))
            rows[index] = key + " = 1"
        }
        return try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
    }

    private func analysis(_ source: String = "~/Music/Tone.wav") -> Data {
        var bytes = Data([0x41, 0x41, 0x5a, 0x14])
        bytes.append(contentsOf: source.utf8)
        bytes.append(0)
        bytes.append(Data(repeating: 0x57, count: 4096))
        return bytes
    }

    private func analysisFolder(_ home: URL) -> URL {
        home.appendingPathComponent("Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/Analysis",
                                    isDirectory: true)
    }

    @Test func granularImportRejectsOneOrTwoAnalysisOwnersBeforeChangingThePatch() throws {
        try fixture { home, original, _, _ in
            let dry = try patch(source: "", zone: "")
            var control = dry
            try control.importSample(url: original, frames: 35_000, source: "c", mode: "granular")
            #expect(control.samplePaths == [original.path, original.path])

            let folder = analysisFolder(home)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var rows = dry.lines
            for ordinal in 1...2 {
                var bytes = analysis()
                bytes.append(UInt8(ordinal))
                let stored = folder.appendingPathComponent(AlchemyLibrary.digest(bytes) + ".aaz")
                try bytes.write(to: stored)
                let section = try #require(dry.sections.first { $0.kind == "source" && $0.ordinal == ordinal })
                let zone = try #require(dry.sections.first { $0.kind == "zone" && $0.ordinal == ordinal })
                for key in ["SOn", "SAdOn", "SAdMode"] {
                    let index = try #require(section.fields[key]?.first)
                    rows[index] = key + " = 1"
                }
                let sourceIndex = try #require(section.fields["SFile"]?.first)
                let zoneIndex = try #require(zone.fields["ZnFile"]?.first)
                rows[sourceIndex] = "SFile = " + original.path
                rows[zoneIndex] = "ZnFile = " + stored.path
                let combined = try AlchemyPatch(data: Data(rows.joined(separator: dry.newline).utf8))
                let observed = try Readback.observe(combined, exportedAt: nil, home: home)
                #expect(observed.sourceDigests.count == ordinal)
                #expect(!observed.patch.hasLayeredSpectralAnalysis)
                #expect(!observed.patch.acceptsAnalysis(source: "a", spectral: false, combined: false))
                #expect(!observed.patch.acceptsAnalysis(source: "c", spectral: true, combined: false))
                #expect(!observed.patch.acceptsAnalysis(source: "c", spectral: false, combined: true))
                #expect(!observed.patch.acceptsAnalysis(source: "c", spectral: false, combined: false))
                var candidate = observed.patch
                #expect(throws: AlchemyPatch.Failure.unavailable("mixed_analysis")) {
                    try candidate.importSample(url: original, frames: 35_000, source: "c", mode: "granular")
                }
                #expect(candidate.data == combined.data)
            }
        }
    }

    private func checkPortableProject(home: URL, requested: AlchemyPatch, proof: AlchemyPortablePair) throws {
        let fm = FileManager.default
        let project = home.appendingPathComponent("Other.logicx", isDirectory: true)
        let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
        try fm.createDirectory(at: media, withIntermediateDirectories: true)
        let export = home.appendingPathComponent("Fresh/Copy.acp")
        var replay = requested
        var ordinal = 0
        try replay.remapSamples { path in
            guard path.hasSuffix(".aaz") else { return path }
            let key = ordinal == 0 ? "A" : "B"
            ordinal += 1
            let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let suffix = requested.fields["source.\(key.lowercased()).formant.analysis.enabled"]?.text == "0" ? "-AS.aaz" : "-ASF.aaz"
            let file = home.appendingPathComponent("Fresh/Copy/Copy" + key + "0000-" + stem + suffix)
            var payload = analysis()
            payload.append(UInt8(ordinal + 2))
            try payload.write(to: file)
            return file.path
        }
        try replay.data.write(to: export)
        func read() throws -> Readback.Observation {
            try Readback.observe(replay, exportedAt: export, home: home, project: project)
        }
        let measured = try read()
        try proof.verify(measured, project: project)
        let stored = URL(fileURLWithPath: requested.samplePaths[1])
        // A newly transferred pair may have no project companion yet.
        // A prior measurement cannot substitute for the managed file.
        let original = try Data(contentsOf: stored)
        try fm.removeItem(at: stored)
        #expect(throws: Readback.Failure.self) { try proof.verify(measured, project: project) }
        try original.write(to: stored)
        try proof.verify(measured, project: project)
        // An initial transfer can lack both copies. Once observed on disk,
        // each saved companion must survive through the last verification.
        for index in [1, 3] {
            let managed = URL(fileURLWithPath: requested.samplePaths[index])
            let file = media.appendingPathComponent(managed.lastPathComponent)
            try fm.copyItem(at: managed, to: file)
            let saved = try read()
            #expect(saved.companions.retains(measured.companions))
            let pair = try #require(Readback.ProjectPair(saved, project: project))
            try proof.verify(saved, project: project)
            try fm.removeItem(at: file)
            let missing = try read()
            #expect(!missing.companions.retains(saved.companions))
            #expect(throws: Readback.Failure.identity) { try proof.verify(saved, project: project) }
            #expect(throws: Readback.Failure.identity) { try pair.verify(missing, snapshot: saved.patch.snapshot) }
            try fm.copyItem(at: managed, to: file)
            try proof.verify(saved, project: project)
            try pair.verify(read(), snapshot: saved.patch.snapshot)
        }
        let copy = media.appendingPathComponent(stored.lastPathComponent)
        try Data([0]).write(to: copy)
        #expect(throws: Readback.Failure.self) { try read() }
        try fm.removeItem(at: copy)
        try fm.createSymbolicLink(at: copy, withDestinationURL: stored)
        #expect(throws: Readback.Failure.self) { try read() }
    }

    // Each source may keep its external WAV or use a project copy.
    // The analysis suffix must follow the engine settings, not that location.
    @Test(arguments: [
        (["-SF.aaz", "-SF.aaz"], ["a", "b"]),
        (["-ASF.aaz", "-ASF.aaz"], ["a", "b"]),
        (["-AS.aaz", "-AS.aaz"], []),
        (["-ASF.aaz", "-ASF.aaz"], []),
        (["-AS.aaz", "-ASF.aaz"], ["b"]),
        (["-ASF.aaz", "-AS.aaz"], ["a"]),
        (["-AS.aaz", "-ASF.aaz"], []),
        (["-ASF.aaz", "-AS.aaz"], [])
    ] as [([String], [String])])
    func spectralReadBindsEachLayerAndRefusesPartialRetention(endings: [String], copied: [String]) throws {
        let combined = endings[0] != "-SF.aaz"
        let hasCopy = !copied.isEmpty
        try fixture { home, original, exported, _ in
            let fm = FileManager.default
            let project = home.appendingPathComponent("Example.logicx", isDirectory: true)
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            let managed = analysisFolder(home)
            for folder in [media, managed] {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            let copy = media.appendingPathComponent("Tone.wav")
            if hasCopy { try fm.copyItem(at: original, to: copy) }
            let template = try patch(source: "", zone: "")
            let dry = try AlchemyPatch(data: Data(template.lines.map { line in
                if combined && line == "SSpOn = 0" {
                    return ["SSpOn = 0", "SSpMode = 1", "SFmtAOn = 1"].joined(separator: template.newline)
                }
                return line
            }.joined(separator: template.newline).utf8))
            var rows = dry.lines
            var expected = [String: Readback.SpectralIdentity]()
            for (ordinal, key) in [(1, "a"), (2, "b")] {
                let ending = endings[ordinal - 1]
                let wav = copied.contains(key) ? copy : original
                let suffix = key.uppercased() + "0000-Tone" + ending
                let zone = home.appendingPathComponent("Fresh/Copy/Copy" + suffix)
                var packaged = analysis()
                packaged.append(UInt8(ordinal))
                var fresh = analysis(wav.path)
                fresh.append(UInt8(ordinal + 2))
                let digest = AlchemyLibrary.digest(packaged)
                try packaged.write(to: managed.appendingPathComponent(digest + ".aaz"))
                try packaged.write(to: media.appendingPathComponent("#init" + suffix))
                try fresh.write(to: zone)
                expected[key] = .init(packaged: digest, fresh: AlchemyLibrary.digest(fresh))
                let synth = try #require(dry.sections.first { $0.kind == "source" && $0.ordinal == ordinal })
                let slot = try #require(dry.sections.first { $0.kind == "zone" && $0.ordinal == ordinal })
                if ending == "-AS.aaz" {
                    let flag = try #require(synth.fields["SFmtAOn"]?.first)
                    rows[flag] = "SFmtAOn = 0"
                }
                for field in ["SSpOn", "SOn", "SFile"] + (combined ? ["SAdMode", "SAdOn"] : []) {
                    let index = try #require(synth.fields[field]?.first)
                    rows[index] = field + " = " + (field == "SFile" ? wav.path : "1")
                }
                let index = try #require(slot.fields["ZnFile"]?.first)
                rows[index] = "ZnFile = " + zone.path
            }
            let native = try AlchemyPatch(data: Data(rows.joined(separator: dry.newline).utf8))
            try native.data.write(to: exported)
            let result = try Readback.observe(native, exportedAt: exported, home: home, project: project)
            #expect(result.spectralIdentities == expected)
            #expect(result.patch.hasLayeredSpectralAnalysis)
            #expect(!result.patch.acceptsAnalysis(source: "c", spectral: false, combined: true))
            #expect(result.needsRetention)
            #expect(throws: Readback.Failure.layout) { try result.retainForWrite(candidate: result.patch, project: project, home: home) }
            #expect(try fm.contentsOfDirectory(atPath: managed.path).count == 2)
            let companion = media.appendingPathComponent("#initB0000-Tone" + endings[1])
            if combined {
                let pair = try #require(Readback.ProjectPair(result, project: project))
                var requested = result.patch
                let stored = try ["a", "b"].map { key in
                    managed.appendingPathComponent(try #require(expected[key]).packaged + ".aaz").path
                }
                var index = 0
                try requested.remapSamples { path in
                    if path.hasSuffix(".wav") { return original.path }
                    defer { index += 1 }
                    return stored[index]
                }
                let canonical = try Readback.observe(requested, exportedAt: nil, home: home)
                let proof = try AlchemyPortablePair(original: canonical, measured: result, project: project)
                try proof.requireOriginal(canonical)
                try proof.verify(result, project: project)
                let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
                let saved = try library.save(name: "Portable", data: requested.data, pair: proof)
                let savedData = try AlchemyLibrary.renamed(requested.data, to: "Portable")
                #expect(saved.data == savedData)
                #expect(try AlchemyPortablePair.read(library.load(id: saved.id)) == proof)
                let unbound = try library.save(name: "Plain", data: requested.data)
                #expect(try AlchemyPortablePair.read(unbound) == nil)
                let attribute = "com.ioncascade.conductor.alchemy-pair-v1"
                let count = getxattr(saved.url.path, attribute, nil, 0, 0, 0)
                try #require(count > 64 && count <= 1024)
                var bytes = Data(count: count)
                let read = bytes.withUnsafeMutableBytes { getxattr(saved.url.path, attribute, $0.baseAddress, $0.count, 0, 0) }
                try #require(read == count)
                func replaceProof(at url: URL) throws -> AlchemyLibrary.Preset {
                    let rc = bytes.withUnsafeBytes { setxattr(url.path, attribute, $0.baseAddress, $0.count, 0, 0) }
                    try #require(rc == 0)
                    let item = try #require(library.catalog().first { $0.url == url })
                    return try library.load(id: item.id)
                }
                let transplanted = try replaceProof(at: unbound.url)
                #expect(throws: AlchemyLibrary.Failure.self) { try AlchemyPortablePair.read(transplanted) }
                bytes[0] ^= 1
                let damaged = try replaceProof(at: saved.url)
                #expect(throws: AlchemyLibrary.Failure.self) { try AlchemyPortablePair.read(damaged) }
                try checkPortableProject(home: home, requested: requested, proof: proof)
                try native.data.write(to: exported)
                let restored = try pair.originalPatch(for: result.patch, project: project)
                #expect(restored.snapshot == requested.snapshot)
                #expect(throws: Readback.Failure.self) { try pair.originalPatch(for: requested, project: project) }
                let snapshot = try pair.projectedSnapshot(requested, project: project)
                #expect(snapshot == result.patch.snapshot)
                try pair.verify(result, snapshot: snapshot)
                // The unchanged #init companion must not stand in for a
                // missing or replaced managed analysis in either slot.
                for path in stored {
                    let file = URL(fileURLWithPath: path)
                    let bytes = try Data(contentsOf: file)
                    try fm.removeItem(at: file)
                    #expect(throws: Readback.Failure.self) { try pair.projectedSnapshot(requested, project: project) }
                    #expect(throws: Readback.Failure.self) { try pair.verify(result, snapshot: snapshot) }
                    var replacement = bytes
                    replacement[replacement.count - 1] ^= 1
                    try replacement.write(to: file)
                    #expect(throws: Readback.Failure.identity) { try pair.originalPatch(for: result.patch, project: project) }
                    try bytes.write(to: file)
                    #expect(try pair.projectedSnapshot(requested, project: project) == snapshot)
                }
                #expect(throws: Readback.Failure.self) { try pair.verify(result, snapshot: requested.snapshot) }
                #expect(throws: Readback.Failure.self) { try pair.projectedSnapshot(requested, project: nil) }
                var swapped = requested
                try swapped.remapSamples { path in path == stored[0] ? stored[1] : path }
                #expect(throws: Readback.Failure.self) { try pair.projectedSnapshot(swapped, project: project) }
                let second = home.appendingPathComponent("Fresh/Copy/CopyB0000-Tone" + endings[1])
                var changed = try Data(contentsOf: second)
                changed[changed.count - 1] ^= 1
                try changed.write(to: second)
                let other = try Readback.observe(native, exportedAt: exported, home: home, project: project)
                #expect(throws: Readback.Failure.self) { try pair.verify(other, snapshot: other.patch.snapshot) }
                #expect(throws: Readback.Failure.self) { try proof.verify(other, project: project) }
                // Even replacing both WAVs with the same different sound
                // cannot change the PCM bound to the prior observation.
                let priorPCM = try Data(contentsOf: original)
                try fm.removeItem(at: original)
                if hasCopy { try fm.removeItem(at: copy) }
                try audio(original, changed: true)
                if hasCopy { try fm.copyItem(at: original, to: copy) }
                #expect(throws: Readback.Failure.self) { try pair.projectedSnapshot(requested, project: project) }
                #expect(throws: Readback.Failure.identity) { try pair.verify(result, snapshot: snapshot) }
                let changedPCM = try Readback.observe(requested, exportedAt: nil, home: home)
                #expect(throws: Readback.Failure.self) { try proof.requireOriginal(changedPCM) }
                try priorPCM.write(to: original)
                if hasCopy { try priorPCM.write(to: copy) }
                #expect(try pair.projectedSnapshot(requested, project: project) == snapshot)
                if !copied.contains("b") {
                    // A hash-named copy must not mask a replaced named source.
                    let originalB = URL(fileURLWithPath: stored[1])
                    try fm.copyItem(at: originalB, to: media.appendingPathComponent(originalB.lastPathComponent))
                }
                try Data().write(to: companion)
                #expect(throws: Readback.Failure.self) { try pair.verify(result, snapshot: snapshot) }
                #expect(throws: Readback.Failure.self) { try pair.projectedSnapshot(requested, project: project) }
            } else {
                #expect(Readback.ProjectPair(result, project: project) == nil)
            }
            try fm.removeItem(at: companion)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(native, exportedAt: exported, home: home, project: project)
            }
        }
    }

    @Test(arguments: [true, false], [true, false])
    func spectralExternalWAVDistinguishesNewAnalysis(combined: Bool, formant: Bool) throws {
        try fixture { home, _, exported, _ in
            let fm = FileManager.default
            let suffix = (combined ? "-AS" : "-S") + (formant ? "F.aaz" : ".aaz")
            let zone = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone" + suffix)
            var rows = try patch(source: "~/Music/Tone.wav", zone: zone.path).lines
            for key in ["SSpOn", "SOn"] + (combined ? ["SAdMode", "SAdOn"] : []) {
                let i = try #require(rows.firstIndex(of: key + " = 0"))
                rows[i] = key + " = 1"
            }
            let start = try #require(rows.firstIndex(of: "SSpOn = 1"))
            rows.insert(formant ? "SFmtAOn = 1" : "SFmtAOn = 0", at: start)
            if combined {
                rows.insert("SSpMode = 1", at: start)
            } else {
                rows.insert(contentsOf: ["SSpMode = 0", "SAdEfT1 = 2", "SAdEP1 = 1.0000",
                                         "SAdEP2 = 0.0000", "GpName = Group 1"], at: start)
            }
            let native = try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
            let project = home.appendingPathComponent("External.logicx", isDirectory: true)
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            let companion = media.appendingPathComponent("#initA0000-Tone" + suffix)
            try native.data.write(to: exported)
            try analysis().write(to: zone)
            let before = try Readback.observe(native, exportedAt: exported, home: home, project: project, publishingAnalysisFor: ["a"])
            let unsaved = try Readback.observe(native, exportedAt: exported, home: home, project: project)
            #expect(unsaved.sampleDigest == before.sampleDigest)
            var fresh = analysis()
            fresh[fresh.count - 1] ^= 1
            try fresh.write(to: zone)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(native, exportedAt: exported, home: home, project: project)
            }
            try fm.createDirectory(at: media, withIntermediateDirectories: true)
            try analysis().write(to: companion)
            try analysis().write(to: zone)
            let exact = try Readback.observe(native, exportedAt: exported, home: home, project: project)
            #expect(exact.spectralIdentities.isEmpty)
            #expect(!exact.needsRetention)
            #expect(exact.sampleDigest == before.sampleDigest)
            try fresh.write(to: zone)
            let reopened = try Readback.observe(native, exportedAt: exported, home: home, project: project)
            #expect(reopened.needsRetention)
            #expect(reopened.spectralIdentities["a"]?.packaged == AlchemyLibrary.digest(analysis()))
            #expect(reopened.spectralIdentities["a"]?.fresh == AlchemyLibrary.digest(fresh))
            #expect(reopened.sampleDigest != before.sampleDigest)
            #expect(!Readback.matches(reopened, expected: before.patch, digest: before.sampleDigest, project: project))
            let destination = try #require(reopened.patch.samplePaths.last)
            let digest = AlchemyLibrary.digest(analysis())
            #expect(Readback.ProjectPair(reopened, project: project) == nil)
            #expect(throws: Readback.Failure.self) {
                try Readback.ProjectPair.combinedOriginal(reopened, project: project, digest: AlchemyLibrary.digest(fresh))
            }
            #expect(throws: Readback.Failure.identity) {
                try Readback.spectralOriginal(reopened, project: project, digest: AlchemyLibrary.digest(fresh))
            }
            if combined {
                #expect(throws: Readback.Failure.identity) {
                    try Readback.spectralOriginal(reopened, project: project, digest: digest)
                }
            } else {
                let restored = try Readback.spectralOriginal(reopened, project: project, digest: digest)
                #expect(restored.snapshot == before.patch.snapshot)
                #expect(restored.snapshot != reopened.patch.snapshot)
                let original = try Readback.observe(restored, exportedAt: nil, home: home)
                let proof = try AlchemyPortablePair(spectral: original, measured: reopened, project: project, digest: digest)
                try proof.requireSpectralOriginal(original)
                #expect(throws: Readback.Failure.identity) { try proof.requireOriginal(original) }
                #expect(throws: Readback.Failure.identity) { try proof.requireSpectralOriginal(reopened) }
                let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
                let saved = try library.save(name: "Spectral", data: restored.data, pair: proof)
                #expect(try AlchemyPortablePair.read(library.load(id: saved.id)) == proof)
                #expect(throws: Readback.Failure.self) {
                    try Readback.spectralOriginal(reopened, project: nil, digest: digest)
                }
                try fresh.write(to: companion)
                #expect(throws: Readback.Failure.self) {
                    try Readback.spectralOriginal(reopened, project: project, digest: digest)
                }
                try analysis().write(to: companion)
            }
            if combined {
                let saved = try Readback.ProjectPair.combinedOriginal(reopened, project: project, digest: digest)
                #expect(saved.snapshot == before.patch.snapshot)
                #expect(saved.snapshot != reopened.patch.snapshot)
                #expect(throws: Readback.Failure.self) {
                    try Readback.ProjectPair.combinedOriginal(reopened, project: nil, digest: digest)
                }
                try fresh.write(to: companion)
                #expect(throws: Readback.Failure.self) {
                    try Readback.ProjectPair.combinedOriginal(reopened, project: project, digest: digest)
                }
                try analysis().write(to: companion)
            } else {
                #expect(throws: Readback.Failure.self) {
                    try Readback.ProjectPair.combinedOriginal(reopened, project: project, digest: digest)
                }
            }
            if combined {
                #expect(throws: Readback.Failure.layout) {
                    try reopened.retainForWrite(candidate: reopened.patch, project: project, home: home)
                }
                #expect(!fm.fileExists(atPath: destination))
            } else {
                var valid = reopened.patch
                try valid.apply(changes: ["master.pan": 0.2])
                try reopened.retainForWrite(candidate: valid, project: project, home: home)
                #expect(try Data(contentsOf: URL(fileURLWithPath: destination)) == fresh)
            }
            try analysis("~/Music/Other.wav").write(to: companion)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(native, exportedAt: exported, home: home, project: project)
            }
        }
    }

    @Test func spectralReadReportsNewIdentityWithoutInstallingOrEquatingIt() throws {
        try fixture { home, original, exported, _ in
            let fm = FileManager.default
            let zone = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-SF.aaz")
            var initial = try patch(source: "~/Music/Tone.wav", zone: zone.path).lines
            for key in ["SSpOn", "SOn"] {
                let index = try #require(initial.firstIndex(of: key + " = 0"))
                initial[index] = key + " = 1"
            }
            var native = try AlchemyPatch(data: Data(initial.joined(separator: "\r\n").utf8))
            try native.data.write(to: exported)
            try analysis().write(to: zone)
            let before = try Readback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            let project = home.appendingPathComponent("Example.logicx", isDirectory: true)
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            try fm.createDirectory(at: media, withIntermediateDirectories: true)
            let wav = media.appendingPathComponent("Tone.wav")
            try fm.copyItem(at: original, to: wav)
            try analysis().write(to: media.appendingPathComponent("#initA0000-Tone-SF.aaz"))
            try native.remapSamples { $0.hasSuffix(".wav") ? wav.path : $0 }
            try native.data.write(to: exported)
            var fresh = analysis(wav.path)
            fresh[fresh.count - 1] ^= 1
            try fresh.write(to: zone)
            let current = try Readback.observe(native, exportedAt: exported, home: home, project: project)
            #expect(current.needsRetention)
            #expect(!current.patch.hasLayeredSpectralAnalysis)
            #expect(current.spectralIdentities["a"]?.packaged == AlchemyLibrary.digest(analysis()))
            #expect(current.spectralIdentities["a"]?.fresh == AlchemyLibrary.digest(fresh))
            #expect(current.sampleDigest != before.sampleDigest)
            #expect(!Readback.matches(current, expected: before.patch, digest: before.sampleDigest, project: project))
            let destination = try #require(current.patch.samplePaths.last)
            #expect(!fm.fileExists(atPath: destination))
            var disabled = current.patch
            try disabled.apply(changes: ["source.a.enabled": false])
            #expect(throws: Readback.Failure.layout) {
                try current.retainForWrite(candidate: disabled, project: project, home: home)
            }
            #expect(!fm.fileExists(atPath: destination))
            try fm.removeItem(at: wav)
            #expect(throws: (any Error).self) {
                try current.retainForWrite(candidate: current.patch, project: project, home: home)
            }
            #expect(!fm.fileExists(atPath: destination))
            try audio(wav, changed: true)
            #expect(throws: Readback.Failure.identity) {
                try current.retainForWrite(candidate: current.patch, project: project, home: home)
            }
            #expect(!fm.fileExists(atPath: destination))
            try fm.removeItem(at: wav)
            try fm.copyItem(at: original, to: wav)
            try current.retainForWrite(candidate: current.patch, project: project, home: home)
            #expect(try Data(contentsOf: URL(fileURLWithPath: destination)) == fresh)

            // Retaining an export must not suppress the distinction on
            // reconnect or allow it to replace missing project media.
            let retained = try Readback.observe(native, exportedAt: exported, home: home, project: project)
            #expect(!retained.needsRetention)
            #expect(retained.spectralIdentities["a"]?.fresh == current.spectralIdentities["a"]?.fresh)
            #expect(retained.spectralIdentities["a"]?.packaged == current.spectralIdentities["a"]?.packaged)
            #expect(retained.sampleDigest == current.sampleDigest)
            #expect(!Readback.matches(retained, expected: before.patch, digest: before.sampleDigest, project: project))
            let companion = media.appendingPathComponent("#initA0000-Tone-SF.aaz")
            var changed = analysis()
            changed[changed.count - 1] ^= 2
            try changed.write(to: companion)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(native, exportedAt: exported, home: home, project: project)
            }
            try fm.removeItem(at: companion)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(native, exportedAt: exported, home: home, project: project)
            }
        }
    }

    @Test func projectRecallRequiresPublishedAnalysisIdenticalPCMAndVerifiedPayload() throws {
        try fixture { home, original, exported, _ in
            let fm = FileManager.default
            let zone = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let native = try additive(zone)
            try native.data.write(to: exported)
            try analysis().write(to: zone)
            let before = try Readback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            let project = home.appendingPathComponent("Test.logicx", isDirectory: true)
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            try fm.createDirectory(at: media, withIntermediateDirectories: true)
            let wav = media.appendingPathComponent("Tone.wav")
            try fm.copyItem(at: original, to: wav)
            let package = media.appendingPathComponent("#initA0000-Tone-AF.aaz")
            try analysis().write(to: package)
            var recalled = native
            try recalled.remapSamples { $0.hasSuffix(".wav") ? wav.path : $0 }
            try recalled.data.write(to: exported)
            var bytes = analysis(wav.path)
            try bytes.write(to: zone)
            func read() throws -> Readback.Observation {
                try Readback.observe(recalled, exportedAt: exported, home: home, project: project)
            }
            #expect(try read().sampleDigest == before.sampleDigest)
            #expect(try read().patch.snapshot == before.patch.snapshot)
            bytes[bytes.count - 1] ^= 1
            try bytes.write(to: zone)
            #expect(throws: Readback.Failure.self) { try read() }
            try analysis(wav.path).write(to: zone)
            try fm.removeItem(at: wav)
            try audio(wav, changed: true)
            #expect(throws: Readback.Failure.self) { try read() }
        }
    }

    @Test func externalWAVRequiresOneBoundPresetCompanionAndExactManagedOriginal() throws {
        try fixture { home, _, exported, _ in
            let fm = FileManager.default
            let project = home.appendingPathComponent("Layers.logicx", isDirectory: true)
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            try fm.createDirectory(at: media, withIntermediateDirectories: true)
            let package = media.appendingPathComponent("Custom PairA0000-Tone-AF.aaz")
            let zone = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let native = try additive(zone)
            try native.data.write(to: exported)
            func payload(_ level: Float) -> Data {
                var bytes = analysis()
                let start = Float(35000.0 / 48000 + 0.014)
                for v in [start, start + 0.000010, 0.0001, level] {
                    var value = v.bitPattern.littleEndian
                    withUnsafeBytes(of: &value) { bytes.append(contentsOf: $0) }
                }
                bytes.append(0)
                return bytes
            }
            let bytes = payload(0.75)
            try bytes.write(to: zone)
            let before = try Readback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            let managed = URL(fileURLWithPath: try #require(before.patch.samplePaths.last))
            // A missing exact managed copy cannot be repaired by the reader.
            try fm.removeItem(at: managed)
            try bytes.write(to: package)
            func read() throws -> Readback.Observation {
                try Readback.observe(native, exportedAt: exported, home: home, project: project)
            }
            #expect(throws: Readback.Failure.self) { try read() }
            try bytes.write(to: managed)
            let fresh = payload(Float(0.75).nextDown)
            try fresh.write(to: zone)
            let recovered = try read()
            #expect(recovered.patch.snapshot == before.patch.snapshot)
            #expect(recovered.sourceDigests == before.sourceDigests)
            #expect(!fm.fileExists(atPath: analysisFolder(home).appendingPathComponent(AlchemyLibrary.digest(fresh) + ".aaz").path))
            // Another project may already have published the re-encoded
            // export. Its presence must not change this project's identity.
            let unrelated = analysisFolder(home).appendingPathComponent(AlchemyLibrary.digest(fresh) + ".aaz")
            try fresh.write(to: unrelated)
            let cached = try read()
            #expect(cached.patch.snapshot == before.patch.snapshot)
            #expect(cached.sourceDigests == before.sourceDigests)
            #expect(cached.additiveExports == ["a": AlchemyLibrary.digest(fresh)])
            #expect(cached.additiveExports == recovered.additiveExports)
            #expect(before.additiveExports.isEmpty)
            try fm.removeItem(at: managed)
            #expect(throws: Readback.Failure.self) { try read() }
            try bytes.write(to: managed)
            var changed = fresh
            changed[changed.count - 1] ^= 1
            try changed.write(to: zone)
            try changed.write(to: analysisFolder(home).appendingPathComponent(AlchemyLibrary.digest(changed) + ".aaz"))
            #expect(throws: Readback.Failure.mismatch) { try read() }
            try fresh.write(to: zone)
            let duplicate = media.appendingPathComponent("OtherA0000-Tone-AF.aaz")
            try bytes.write(to: duplicate)
            #expect(throws: Readback.Failure.layout) { try read() }
            try fm.removeItem(at: duplicate)
            try fm.removeItem(at: package)
            try fm.createSymbolicLink(at: package, withDestinationURL: managed)
            #expect(throws: Readback.Failure.self) { try read() }
        }
    }

    @Test func additiveCompanionMustAgreeWithNativeFormantFlag() throws {
        try fixture { home, _, exported, _ in
            for suffix in ["-A.aaz", "-AF.aaz"] {
                let companion = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone" + suffix)
                try analysis().write(to: companion)
                let native = try additive(companion)
                let index = try #require(native.lines.firstIndex(of: "SAdMode = 1"))
                for flag in ["0", "1", "2"] {
                    var rows = native.lines
                    rows.insert("SFmtAOn = " + flag, at: index)
                    if flag == "2" {
                        #expect(throws: AlchemyPatch.Failure.self) {
                            try AlchemyPatch(data: Data(rows.joined(separator: native.newline).utf8))
                        }
                        continue
                    }
                    let patch = try AlchemyPatch(data: Data(rows.joined(separator: native.newline).utf8))
                    try patch.data.write(to: exported)
                    if flag == (suffix == "-A.aaz" ? "0" : "1") {
                        let observed = try Readback.observe(patch, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
                        #expect(observed.sourceDigests.count == 1)
                    } else {
                        #expect(throws: Readback.Failure.self) {
                            try Readback.observe(patch, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
                        }
                    }
                }
            }
        }
    }

    @Test func additiveCompanionRequiresExplicitPublicationAndSurvivesExportRemoval() throws {
        try fixture { home, original, exported, _ in
            let manager = FileManager.default
            let companion = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let native = try additive(companion)
            let bytes = analysis()
            try bytes.write(to: companion)
            try native.data.write(to: exported)
            let folder = analysisFolder(home)
            let stored = folder.appendingPathComponent(AlchemyLibrary.digest(bytes) + ".aaz")
            for target: Set<String> in [[], ["b"], ["A"], ["a", "b"]] {
                #expect(throws: Readback.Failure.self) {
                    try Readback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: target)
                }
            }
            #expect(!manager.fileExists(atPath: folder.path))
            let result = try Readback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            #expect(result.patch.samplePaths == [original.path, stored.path])
            #expect(try Data(contentsOf: stored) == bytes)
            #expect(result.sourceDigests.keys.sorted() == ["a"])
            let ordinary = try Readback.observe(native, exportedAt: exported, home: home)
            #expect(result.sampleDigest == ordinary.sampleDigest)
            try manager.removeItem(at: exported.deletingLastPathComponent())
            let recalled = try Readback.observe(result.patch, exportedAt: nil, home: home)
            #expect(recalled.sourceDigests == result.sourceDigests)
            #expect(recalled.sampleDigest == result.sampleDigest)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(result.patch, exportedAt: nil, home: home, publishingAnalysisFor: ["a"])
            }
            try manager.removeItem(at: original)
            try audio(original, changed: true)
            let replaced = try Readback.observe(result.patch, exportedAt: nil, home: home)
            #expect(replaced.sourceDigests["a"] != result.sourceDigests["a"])
            #expect(replaced.sampleDigest != result.sampleDigest)
            try manager.removeItem(at: original)
            #expect(throws: Readback.Failure.path) {
                try Readback.observe(result.patch, exportedAt: nil, home: home)
            }
        }
    }

    @Test func managedReloadKeepsExactAnalysisIdentityEvenForOneBitDifferences() throws {
        try fixture { home, _, exported, _ in
            let original = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let bytes = analysis()
            try bytes.write(to: original)
            let input = try additive(original)
            try input.data.write(to: exported)
            let first = try Readback.observe(input, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            let hash = AlchemyLibrary.digest(bytes)
            let next = home.appendingPathComponent("Fresh/Copy/CopyA0000-\(hash)-AF.aaz")
            var different = bytes
            different[123] ^= 1
            try different.write(to: next)
            let reload = try additive(next)
            try reload.data.write(to: exported)
            #expect(throws: Readback.Failure.self) {
                try Readback.observe(reload, exportedAt: exported, home: home)
            }
            let changed = try Readback.observe(reload, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            #expect(changed.sampleDigest != first.sampleDigest)
            #expect(changed.sourceDigests["a"] != first.sourceDigests["a"])
            let prior = analysisFolder(home).appendingPathComponent(hash + ".aaz")
            #expect(try Data(contentsOf: prior) == bytes)
            let fresh = try Readback.observe(reload, exportedAt: exported, home: home)
            #expect(fresh.sampleDigest == changed.sampleDigest)
            try different.write(to: prior)
            #expect(throws: Readback.Failure.identity) {
                try Readback.observe(first.patch, exportedAt: nil, home: home)
            }
            try input.data.write(to: exported)
            #expect(throws: Readback.Failure.identity) {
                try Readback.observe(input, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            }
            #expect(try Data(contentsOf: prior) == different)
        }
    }

    @Test func malformedUnboundOrUnverifiedAnalysisNeverPublishes() throws {
        try fixture { home, _, exported, _ in
            let good = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let native = try additive(good)
            try native.data.write(to: exported)
            var wrong = analysis()
            wrong[0] = 0
            let invalid = [Data(), wrong, analysis("~/Music/Other.wav"), Data(analysis().dropLast(4096))]
            for bytes in invalid {
                try bytes.write(to: good)
                #expect(throws: Readback.Failure.self) {
                    try Readback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
                }
            }
            for name in ["CopyB0000-Tone-AF.aaz", "CopyA0000-Other-AF.aaz", "CopyA0001-Tone-AF.aaz"] {
                let zone = good.deletingLastPathComponent().appendingPathComponent(name)
                try analysis().write(to: zone)
                let invalid = try additive(zone)
                try invalid.data.write(to: exported)
                #expect(throws: Readback.Failure.path) {
                    try Readback.observe(invalid, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
                }
            }
            try analysis().write(to: good)
            let missing = try additive(good, second: "~/Music/Missing.wav")
            try missing.data.write(to: exported)
            #expect(throws: Readback.Failure.path) {
                try Readback.observe(missing, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            }
            #expect(!FileManager.default.fileExists(atPath: analysisFolder(home).path))
        }
    }

    @Test func analysisPublicationRejectsSymlinksAndHardLinks() throws {
        try fixture { home, _, exported, _ in
            let manager = FileManager.default
            let native = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let input = try additive(native)
            try input.data.write(to: exported)
            let outside = home.appendingPathComponent("Music/Other.aaz")
            try analysis().write(to: outside)
            for link in [false, true] {
                if link {
                    try manager.linkItem(at: outside, to: native)
                } else {
                    try manager.createSymbolicLink(at: native, withDestinationURL: outside)
                }
                #expect(throws: Readback.Failure.path) {
                    try Readback.observe(input, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
                }
                try manager.removeItem(at: native)
            }
            try analysis().write(to: native)
            let folder = analysisFolder(home)
            try manager.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.createSymbolicLink(at: folder, withDestinationURL: outside.deletingLastPathComponent())
            #expect(throws: Readback.Failure.path) {
                try Readback.observe(input, exportedAt: exported, home: home, publishingAnalysisFor: ["a"])
            }
            let destination = folder.appendingPathComponent(AlchemyLibrary.digest(analysis()) + ".aaz")
            #expect(!manager.fileExists(atPath: destination.path))
        }
    }
}
#endif
