#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyPartialShapeTests {
    @Test func closedShapeNamesAndSourceIsolation() throws {
        let fixture = try AlchemySampleReadbackTests().patch(source: "", zone: "")
        let rows = ["SAdAmpS = ", "SAdPanS = ", "SAdPitS = ", "SSpAmpS = Off"]
        let inactive = fixture.lines.flatMap { $0 == "<source>" ? [$0] + rows : [$0] }
        var disabled = try AlchemyPatch(data: Data(inactive.joined(separator: fixture.newline).utf8))
        #expect(throws: AlchemyPatch.Failure.self) {
            try disabled.apply(changes: ["source.a.additive.pan_shape": "Unison"])
        }
        let input = inactive.map { line -> String in
            if ["SOn = 0", "SAdOn = 0", "SSpOn = 0"].contains(line) { return line.dropLast() + "1" }
            if line == "SFile = " || line == "ZnFile = " { return line + "/tmp/shape.aaz" }
            return line
        }
        let original = try AlchemyPatch(data: Data(input.joined(separator: fixture.newline).utf8))
        let shapes: [(String, AlchemyPatch.Asset)] = [
            ("additive.amplitude_shape", .amplitude), ("additive.pan_shape", .pan),
            ("additive.pitch_shape", .pitch), ("spectral.amplitude_shape", .spectral)
        ]
        for source in AlchemyPatch.sourceIDs {
            for (suffix, shape) in shapes {
                let id = "source." + source + "." + suffix
                let field = try #require(original.fields[id])
                #expect(field.decoded as? String == (shape == .spectral ? "Off" : "Default"))
                var patch = original
                for choice in shape.identifiers {
                    try patch.apply(changes: [id: choice])
                    var expected = input
                    expected[field.range.lowerBound] = field.key + " = " + shape.path(choice)
                    #expect(patch.lines == expected)
                    #expect(patch.fields[id]?.decoded as? String == choice)
                }
                for value: Any in ["", "Off\nSOn = 1", "../Unison", "OddEven.csv", 1, false] {
                    #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: value]) }
                }
            }
        }
    }

    /// Compare the predicted edit with a separate native export after
    /// reopening. Retain every opaque field, paired value and media identity.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SHAPES"] != nil))
    func verifyReopenedPartialShapes() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SHAPES"])
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        func read(_ name: String) throws -> AlchemySampleReadback.Observation {
            let file = folder.appendingPathComponent(name + "118.acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: file))
            return try AlchemySampleReadback.observe(patch, exportedAt: file)
        }
        let original = try read("stringed")
        try #require(original.sampleDigest != nil)
        let cases = [
            ("shape1", "Fifths", "Brightness", "Dbl-Odds", "Fmt 2"),
            ("fmt3", "OddEven", "OddEven", "Harmonic", "Fmt 3"),
            ("defaults", "Default", "Default", "Default", "Off"),
            ("restored", "OddEven", "OddEven", "Harmonic", "Fmt 1")
        ]
        for (name, amp, pan, pitch, spectral) in cases {
            var expected = original.patch
            try expected.apply(changes: [
                "source.b.enabled": false,
                "source.a.additive.amplitude_shape": amp,
                "source.a.additive.pan_shape": pan,
                "source.a.additive.pitch_shape": pitch,
                "source.a.spectral.amplitude_shape": spectral
            ])
            let observed = try read(name)
            #expect(expected.soundFingerprint == observed.patch.soundFingerprint)
            #expect(original.sourceDigests == observed.sourceDigests)
            #expect(original.sampleDigest == observed.sampleDigest)
            #expect(original.patch.readOnlyPairs == observed.patch.readOnlyPairs)
        }
    }
}
#endif
