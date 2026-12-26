import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyPatchAnalysisTests {
    private typealias Analysis = AlchemyPatch.AdditiveAnalysis

    private var asset: String {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/Analysis")
        return directory.appendingPathComponent(String(repeating: "c1", count: 32) + ".aaz").path
    }

    private var sample: AlchemyLibrary.Sample {
        .init(url: URL(fileURLWithPath: "/Users/test/Music/isolated.wav"),
              revision: "fixture", data: Data(), sha256: "", sampleRate: 48_000, channels: 1, frames: 96_000)
    }

    // Only the fields and framing required by the analysis transition. An
    // unknown setting, a control on the target, and a second source are peers.
    private var original: [String] {
        [
            "Filter = 0.1234", "<source>", "SOn = 0", "SStereo = 1", "SFile = ",
            "SAdOn = 0", "SAdMode = 0", "SAdEfT1 = 2", "SVAOn = 1", "SAdPVar = 0.0000",
            "SAdEP1 = 1.0000", "SAdEP2 = 0.0000", "SFmtAOn = 0", "GpName = Group",
            "ZnNum = 1", "GpNum = 1", "SAmp = 0.7500", "<zone>", "ZnFile = ",
            "ZnLoopMd = 1", "ZnKey = 60", "ZnTunFin = 0.500", "ZnWarpMk = 4 1",
            "original warp", "other warp", "ZnSlceMk = 4 1", "original slice", "other slice",
            "<source>", "SOn = 1", "SVASync = 0.1024",
        ]
    }

    private var observed: [String] {
        let marks = "0.0000000000000000\t0.0000000000000000\t0.0000000000000000\t2.0000000000000000\t"
        return [
            "Filter = 0.1234", "<source>", "SOn = 1", "SStereo = 0", "SFile = \(sample.url.path)",
            "SAdOn = 1", "SAdMode = 1", "SAdEfT1 = 1", "SVAOn = 0", "SAdPVar = 1.0000",
            "SAdEP1 = 0.5000", "SAdEP2 = 0.5000", "SFmtAOn = 1", "GpName = Group 1",
            "ZnNum = 1", "GpNum = 1", "SAmp = 0.7500", "<zone>", "ZnFile = \(asset)",
            "ZnLoopMd = 0", "ZnKey = 60", "ZnTunFin = 0.502", "ZnWarpMk = 4 1",
            marks, "other warp", "ZnSlceMk = 4 1", marks, "other slice",
            "<source>", "SOn = 1", "SVASync = 0.1024",
        ]
    }

    private func restores(_ lines: [String], combined: Bool = false, formant: Bool = true) -> Bool {
        func section(_ kind: String, _ rows: [String], _ range: Range<Int>) -> AlchemyPatch.Section {
            var fields: [String: [Int]] = [:]
            for i in range {
                let key = rows[i].components(separatedBy: " = ")[0]
                fields[key, default: []].append(i)
            }
            return .init(kind: kind, ordinal: 1, range: range, fields: fields)
        }
        var before = original
        var lines = lines
        let extra = combined ? 2 : 0
        if combined {
            before.insert(contentsOf: ["SSpOn = 0", "SSpMode = 0"], at: 17)
            lines.insert(contentsOf: ["SSpOn = 1", "SSpMode = 1"], at: 17)
        }
        return Analysis.restoringBaseline(
            lines: lines, synth: section("source", lines, 2..<(17 + extra)), zone: section("zone", lines, (18 + extra)..<(28 + extra)),
            baseline: before, priorSynth: section("source", before, 2..<(17 + extra)), priorZone: section("zone", before, (18 + extra)..<(28 + extra)),
            sample: sample, combined: combined, formant: formant
        ) == before
    }

    @Test func analysisMustMatchTheSelectedFormantState() {
        var off = observed
        off[12] = "SFmtAOn = 0"
        #expect(restores(off, formant: false))
        #expect(restores(off, combined: true, formant: false))
        #expect(!restores(observed, combined: true, formant: false))
        #expect(!restores(off))
        #expect(!restores(observed, formant: false))
        off[12] = "SFmtAOn = 2"
        #expect(!restores(off, formant: false))
    }

    @Test func combinedRequiresBothEnginesAndFormant() {
        #expect(restores(observed, combined: true))
        for index in [5, 6, 12] {
            var mutation = observed
            mutation[index] = mutation[index].replacingOccurrences(of: " = 1", with: " = 0")
            #expect(!restores(mutation, combined: true))
        }
    }

    @Test func restoresOnlyTheObservedAnalysisDelta() {
        #expect(restores(observed))
        for index in [0, 16, 24, 27, 29, 30] {
            var mutation = observed
            mutation[index] += " changed"
            #expect(!restores(mutation))
        }
    }

    @Test func wrongEngineOrFileCannotQualify() {
        for (index, wrong) in [
            (2, "SOn = 0"), (3, "SStereo = 1"), (4, "SFile = /tmp/isolated.wav"),
            (4, "SFile = /tmp/Example.logicx/Media/Alchemy Samples/isolated.wav"),
            (5, "SAdOn = 0"), (6, "SAdMode = 0"), (8, "SVAOn = 1"), (14, "ZnNum = 2"),
            (18, "ZnFile = /tmp/ordinary.caf"), (18, "ZnFile = /tmp/" + asset),
            (18, "ZnFile = " + asset.replacingOccurrences(of: ".aaz", with: "G.aaz")),
            (18, "ZnFile = " + asset.replacingOccurrences(of: "Analysis/", with: "Analysis/../")),
        ] {
            var mutation = observed
            mutation[index] = wrong
            #expect(!restores(mutation))
        }
    }

    @Test func malformedPitchAndUnrelatedTimingRefuse() {
        for (index, wrong) in [
            (19, "ZnLoopMd = 1"), (20, "ZnKey = 128"), (21, "ZnTunFin = nan"),
            (21, "ZnTunFin = -0.123"), (22, "ZnWarpMk = 3 1"), (23, "0\t0\t0\t2\t"),
            (26, observed[26].replacingOccurrences(of: "2.0000", with: "2.2500")),
        ] {
            var mutation = observed
            mutation[index] = wrong
            #expect(!restores(mutation))
        }
    }
}
