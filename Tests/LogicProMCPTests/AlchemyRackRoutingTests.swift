import Foundation
import Testing
@testable import LogicProMCP

extension AlchemyPatchTests {
    @Test func mainFilterDestinationsAndRackLevels() throws {
        let rows = [
            "<effects>", "NumEffects = 0", "EfxMastA = 1.0000", "EfxMastB = 1.0000",
            "EfxMastC = 1.0000", "EfxMastD = 1.0000", "<extensions>"
        ]
        let input = example().replacingOccurrences(of: "<extensions>", with: rows.joined(separator: "\r\n"))
            .replacingOccurrences(of: "<filters>", with: "<filters>\r\nF1EfxRot = 0\r\nF2EfxRot = 0")
        let original = Data(input.utf8)
        var patch = try AlchemyPatch(data: original)
        let one = "filter.1.effects_destination"
        let two = "filter.2.effects_destination"
        #expect(patch.fields["effects.1.main_mix"] == nil)
        for invalid: Any in [-1, 5, 1.25, true, "2"] {
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: [one: invalid, "effects.2.main_mix": 0.2])
            }
            #expect(patch.data == original)
        }
        try patch.apply(changes: ["filter.2.enabled": false])
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [two: 3]) }
        try patch.apply(changes: ["filter.2.enabled": true, two: 4])
        for i in 1...4 {
            let mix = "effects.\(i + 1).main_mix"
            try patch.apply(changes: [one: i, mix: 0.125])
            #expect(patch.fields[one]?.decoded as? Int == i)
            #expect(patch.fields[two]?.decoded as? Int == 4)
            #expect(patch.fields[mix]?.decoded as? Double == 0.125)
            try patch.apply(changes: [mix: 1.0])
        }
        try patch.apply(changes: [one: 0, two: 0])
        #expect(patch.data == original)
    }
}

#if DEBUG
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GUITAR"] != nil))
func factoryRackDestinationsRejectSubstitutions() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GUITAR"])
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Beyond Overdrive Lead" }
    try #require(entries.count == 1)
    let candidate = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
    let original = try AlchemyPatch(data: Data(contentsOf: URL(fileURLWithPath: path)))
    try #require(candidate.matchesControls(in: original))
    for key in ["F1EfxRot", "F2EfxRot", "EfxMastA", "EfxMastB", "EfxMastC", "EfxMastD",
                "SAEfxRot", "SBEfxRot", "SCEfxRot", "SDEfxRot"] {
        let indices = original.lines.indices.filter { original.lines[$0].hasPrefix(key + " = ") }
        try #require(indices.count == (key.hasPrefix("S") ? 4 : 1))
        for index in indices {
            var rows = original.lines
            rows[index] = key + (key.hasPrefix("EfxMast") ? " = 0.7500" : " = 1")
            let altered = try AlchemyPatch(data: Data(rows.joined(separator: original.newline).utf8))
            #expect(!candidate.matchesControls(in: altered))
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_RACK_COPIES"] != nil))
func rackRoutingMatchesIndependentExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_RACK_COPIES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    func read(_ name: String) throws -> AlchemyPatch {
        let file = directory.appendingPathComponent(name + "118.acp")
        return try AlchemyPatch(data: Data(contentsOf: file))
    }
    let one = "filter.1.effects_destination"
    let two = "filter.2.effects_destination"
    func mix(_ rack: Int) -> String { "effects.\(rack).main_mix" }
    var expected = try read("bus123")
    #expect(expected.fields[one]?.decoded as? Int == 1)
    #expect(expected.fields[two]?.decoded as? Int == 4)
    for (i, value) in [0.5, 0.625, 0.75, 0.875].enumerated() {
        #expect(expected.fields[mix(i + 2)]?.decoded as? Double == value)
    }
    let sequence: [(String, [String: Any])] = [
        ("bus123back", [:]),
        ("busmain123", [one: 0, "insert_effect": ["rack": 1, "slot": 1, "preset": "Compressor/Extreme.vcp"]]),
        ("busdry123", [one: 1, mix(2): 0.0]),
        ("buswet123", [mix(2): 1.0]),
        ("buswet123back", [:]),
        ("busb123", ["master.volume": 0.5, one: 2, mix(3): 0.0, mix(4): 1.0, mix(5): 0.0,
                     "filter.2.enabled": true, two: 3]),
        ("busc123", ["source.a.filter_mix": 1.0, one: 3, mix(3): 0.5]),
        ("busd123", [two: 4, one: 4, mix(2): 0.125, mix(3): 0.375, mix(4): 0.625]),
        ("busd123back", [:]),
        ("busreset123", [one: 0, two: 0, mix(2): 1.0, mix(3): 1.0, mix(4): 1.0, mix(5): 1.0]),
        ("busreset123back", [:])
    ]
    for (name, changes) in sequence {
        if !changes.isEmpty { try expected.apply(changes: changes) }
        let actual = try read(name)
        #expect(actual.soundFingerprint == expected.soundFingerprint, "Wrong sound at \(name)")
        #expect(actual.fields.count == expected.fields.count)
    }
}
#endif
