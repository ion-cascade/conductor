#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySpectralGainTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_163"]

    @Test func rawFlagsRequireFourOrderedBinaryValuesInOneSection() throws {
        let header = ["<alchemypreset>", "<extensions>"]
        let flags = (1...4).map { "S\($0)LegacySpectralNoiseGain = \($0 % 2)" }
        let correct = try #require(AlchemySpectralGain(header + flags))
        #expect(correct.values == ["a": "1", "b": "0", "c": "1", "d": "0"])
        #expect(AlchemySpectralGain(header) == nil)
        #expect(AlchemySpectralGain(header, installed: true)?.values == [:])
        #expect(AlchemySpectralGain(["<source>"] + flags) == nil)
        #expect(AlchemySpectralGain(header + flags + ["<extensions>"]) == nil)
        for i in flags.indices {
            var flipped = flags
            flipped[i] = "S\(i + 1)LegacySpectralNoiseGain = \(i % 2)"
            #expect(!correct.matchesNative(header + flipped))
            var incomplete = flags
            incomplete.remove(at: i)
            #expect(AlchemySpectralGain(header + incomplete, installed: true) == nil)
            #expect(AlchemySpectralGain(header + incomplete + ["<source>", flags[i]]) == nil)
            var swapped = flags
            swapped.swapAt(i, (i + 1) % 4)
            #expect(AlchemySpectralGain(header + swapped) == nil)
            for value in ["01", "1.0", "", "0 ", "-1", "2"] {
                var changed = flags
                changed[i] = "S\(i + 1)LegacySpectralNoiseGain = " + value
                #expect(AlchemySpectralGain(header + changed) == nil)
            }
            #expect(AlchemySpectralGain(header + flags + [flags[i]]) == nil)
        }
    }

    @Test(.enabled(if: directory != nil))
    func installedGainLayouts() throws {
        let library = AlchemyLibrary()
        let presets = try library.catalog().filter { $0.origin != "user" }
        try #require(presets.count == 458)
        var present = 0
        for entry in presets {
            let data = try library.read(entry).data
            let rows = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0.isNewline }).map(String.init)
            let gain = try #require(AlchemySpectralGain(rows, installed: true))
            if gain.values.isEmpty {
                #expect(!gain.matchesNative(rows))
            } else {
                present += 1
                #expect(gain.matchesNative(rows))
                #expect(gain.values["c"] == (entry.name == "Chiming Bells" ? "1" : "0"))
                #expect(["a", "b", "d"].allSatisfy { gain.values[$0] == "0" })
            }
        }
        #expect(present == 33)
    }

    @Test(.enabled(if: directory != nil))
    func independentNativeGainReports() throws {
        let directory = URL(fileURLWithPath: try #require(Self.directory))
        for (stem, bits) in [("dream133", "1110"), ("mirror132", "0000"), ("uninterrupted129", "0000"),
                             ("chime135", "0010")] {
            let values = Dictionary(uniqueKeysWithValues: zip(["a", "b", "c", "d"], bits.map(String.init)))
            for suffix in ["118.acp", "back118.acp"] {
                let patch = try AlchemyPatch(data: Data(contentsOf: directory.appendingPathComponent(stem + suffix)))
                let result = try #require(patch.report()["read_only_spectral_noise_gain"] as? [String: String])
                #expect(result == values)
                if stem == "chime135" {
                    #expect(patch.fields["performance.mod_wheel_target"]?.decoded as? Int == 3)
                    let native = try #require(AlchemySpectralGain(patch.lines))
                    let wrong = patch.lines.map { $0 == "S3LegacySpectralNoiseGain = 1" ? "S3LegacySpectralNoiseGain = 0" : $0 }
                    #expect(!native.matchesNative(wrong))
                }
            }
        }
    }
}
#endif
