import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyAssetReadbackTests {
    @Test func unknownPathsNeverDecodeAsWritableChoices() throws {
        let types: [AlchemyPatch.Asset] = [
            .oscillator, .lfo, .noise, .window, .formant, .amplitude, .pan, .pitch, .spectral
        ]
        for type in types {
            for id in type.identifiers {
                let path = try type.encode(id, id: "asset")
                #expect(type.decode(path) == id)
                let first = type.decode("/private/one/" + id)
                let second = type.decode("/private/two/" + id)
                #expect(first != second)
                #expect(first.hasPrefix("unverified_sha256_"))
                #expect(!first.contains("private"))
                #expect(!type.identifiers.contains(first))
                #expect(throws: AlchemyPatch.Failure.self) { try type.encode(first, id: "asset") }
            }
        }
    }

    @Test func storedShapesAreScopedToTheirOriginalLibrary() throws {
        let original = AlchemyPatchTests().example()
        let inserted = [
            "SAdAmpS = Fmt htness",
            "SAdPanS = Alchemy/Libraries/OscillatorPan/Doubles.csv",
            "SAdShpe = Alchemy/Libraries/WaveLfo/Complex/Pattern 06.raw"
        ]
        let start = try #require(original.range(of: "<source>"))
        let text = original.replacingCharacters(in: start, with: (["<source>"] + inserted).joined(separator: "\r\n"))
        var patch = try AlchemyPatch(data: Data(text.utf8))
        let keys = ["amplitude_shape", "pan_shape", "waveform"].map { "source.a.additive." + $0 }
        let report = patch.report()
        let stored = try #require(report["read_only_asset_references"] as? [String: String])
        #expect(stored.count == 3)
        for (i, key) in keys.enumerated() {
            let field = try #require(patch.fields[key])
            #expect(field.decoded as? String == ["Fmt htness", "Doubles.csv", "Pattern 06.raw"][i])
            #expect(stored[key] == field.text)
            #expect(throws: AlchemyPatch.Failure.self) { try field.kind.encode(field.decoded, id: key) }
            #expect(throws: AlchemyPatch.Failure.self) { try field.kind.encode(field.text, id: key) }
        }
        #expect(AlchemyPatch.Asset.lfo.decode("Alchemy/Libraries/WaveLfo/Complex/Pattern 06.raw") == "Complex/Pattern 06")
        try patch.apply(changes: ["master.pan": 0.6])
        #expect(patch.report()["read_only_asset_references"] as? [String: String] == stored)
        for line in inserted { #expect(patch.lines.contains(line)) }
    }

    @Test func unknownWaveformRetainsPrivateIdentityUntilReplaced() throws {
        let path = "/private/project/saw"
        let example = AlchemyPatchTests().example()
        let range = try #require(example.range(of: "Alchemy/Libraries/WaveOsc/Basic/Saw.raw"))
        let text = example.replacingCharacters(in: range, with: path)
        var patch = try AlchemyPatch(data: Data(text.utf8))
        let key = "source.a.waveform"
        let identifier = "unverified_sha256_" + AlchemyLibrary.digest(Data(path.utf8))
        let report = patch.report()
        #expect((report["parameters"] as? [String: Any])?[key] as? String == identifier)
        #expect(report["read_only_asset_references"] as? [String: String] == [key: identifier])
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [key: identifier]) }
        #expect(patch.data == Data(text.utf8))
        try patch.apply(changes: [key: "saw"])
        #expect(patch.data == Data(example.utf8))
        #expect((patch.report()["read_only_asset_references"] as? [String: String])?.isEmpty == true)
    }
}
