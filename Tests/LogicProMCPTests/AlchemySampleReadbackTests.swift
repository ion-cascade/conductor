#if DEBUG
import AVFoundation
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySampleReadbackTests {
    private typealias Readback = AlchemySampleReadback

    /// Build a synthetic document with all typed controls. No bundled preset
    /// or recorded sample is needed to run these tests.
    private func patch(source: String, zone: String, second: String = "") throws -> AlchemyPatch {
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
            rows += ["<source>", "SFile = " + original, "ZnNum = 1"]
            values("SOn SVAOn SNsOn SAdOn SGrOn SGrMode SAdMode SKeyTrk SStereo SF1On SF2On SF3On", "0")
            values("SVAShpe", "Alchemy/Libraries/WaveOsc/Basic/Sine.raw")
            values("SAmp SPan STunCrs STunFin SFilMix SPos SStrtch SVAVol SVASym SVAPhas SVAUnis SVANOsc SVASync")
            values("SNsVol SNsHp SNsLp SAdVol SAdSym SAdPVar SAdNOsc SAdPtch SAdAmp SAdPan")
            values("SGrVol SGrSize SGrDens SGrRTim SGrRPan SGrTaps SGrSpac SSampVl")
            values("SF1Cut SF1Res SF1Drv SF2Cut SF2Res SF2Drv SF3Cut SF3Res SF3Drv")
            rows += ["<zone>", "ZnFile = " + reference]
        }
        rows += ["<modulators>", "LfoNum = 1", "AhdNum = 1", "<lfo>"]
        values("LfoBiPol LfoSync", "0")
        values("LfoRate LfoAttck LfoDelay LfoPhase")
        rows += ["<ahdsr>", "AhdSync = 0"]
        values("AhdAttck AhdHold AhdDecay AhdSustn AhdRelse")
        rows += ["<extensions>", "Unmapped = keep", ""]
        return try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
    }

    private func fixture(_ run: (URL, URL, URL, URL) throws -> Void) throws {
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

    private func audio(_ url: URL, frames: Int = 35_000, channels: UInt32 = 2,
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
            try changed.apply(changes: ["source.a.level": 0.3])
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
#endif
