#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

@Test func legacyCrossfadesRequireExactRevisionAndOrderedValues() throws {
    var staccato = Array(repeating: 0, count: 120)
    let overrides = [1: 128, 2: 64, 34: 122, 35: 54, 38: 249, 45: 218, 65: 59, 66: 98,
                     67: 3, 69: 39, 70: 216, 71: 7, 72: 3, 73: 3, 74: 3, 76: 181, 91: 230, 93: 209, 94: 76]
    for (index, value) in overrides { staccato[index] = value }
    try checkMigration("Arpeggiated", "Staccato Arps", staccato, enabled: Set(overrides.keys))
    try checkMigration("Vocals", "Arcadia", [0, 0, 1, 255, 8, 24, 216, 51, 255, 0, 41, 35, 0,
                                            0, 38, 1, 0, 0, 255, 4, 0, 0, 0, 0, 236, 42],
                       enabled: [2, 3, 4, 5, 6, 7, 8, 10, 11, 14, 15, 18, 19, 24, 25])
    try checkMigration("Pad", "Carrier Wave Goodbye", [0, 0, 0, 1, 66, 213, 0, 0, 0], enabled: [3, 4, 5])
    try checkMigration("Drums", "Knocking Percussion", [0, 0, 0, 110, 0, 232, 115, 41, 0, 154, 0, 0, 0, 0, 0, 2, 2],
                       enabled: [3, 5, 6, 7, 9, 15, 16])
    try checkMigration("Pad", "Positronic Consciousness", [0, 0, 0, 26, 0, 3, 2, 235, 46, 0],
                       enabled: [3, 5, 6, 7, 8])
}

private func checkMigration(_ bank: String, _ name: String, _ values: [Int], enabled: Set<Int>) throws {
    let revision = try #require(AlchemyInstalledRevisions.digest(
        origin: "factory", category: "z_Legacy/" + bank, name: name))
    let input = values.map { "ZnLoopXE = \($0)" } + ["ZnLoopXF = 0.100"]
    let migrate = AlchemyInstalledPreset.migratedCrossfades
    let output = try migrate(input, revision)
    let expected = values.indices.map { enabled.contains($0) ? "ZnLoopXE = 1" : "ZnLoopXE = 0" }
    #expect(output == expected + ["ZnLoopXF = 0.100"])
    #expect(try migrate(input, "unknown") == input)
    var moved = input
    let different = try #require(values.firstIndex { $0 != values[0] })
    moved.swapAt(0, different)
    for invalid in [moved, output, Array(input.dropFirst()), input + ["ZnLoopXE = 0"]] {
        #expect(throws: AlchemyLibrary.Failure.self) { try migrate(invalid, revision) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_162"] != nil))
func legacy162RecallMatchesOnlySelectedRevision() throws {
    let fixtures = [
        "Metallic Percussion": "metal126",
        "Splashy Keys": "splash126",
        "Carrier Wave Goodbye": "carrier126",
        "Endless Didgeridoo 04": "didgefour128",
        "Arcadia": "arc127",
        "Endless Didgeridoo 01": "didgeone128",
        "Endless Didgeridoo 03": "didgethree128",
        "Amanda Ee-Aa Morph": "amanda128",
        "Drifting Choir": "choir128",
        "Guitar Machine Chaos": "chaos127",
        "Molecular Vibration": "molecule127"
    ]
    try checkLegacyCopies(version: 162, count: 17, fixtures: fixtures)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_163"] != nil))
func legacy163RecallMatchesOnlySelectedRevision() throws {
    try checkLegacyCopies(version: 163, count: 31, fixtures: [
        "Staccato Arps": "stacc131",
        "Secret Light": "uninterrupted129",
        "Thunder Line": "thunderraw",
        "Rain on Windscreen": "rain129",
        "Positronic Consciousness": "posit130",
        "Knocking Percussion": "knock130",
        "Cloud Chamber": "cloud129"
    ])
}

/// Check both independent exports against all installed revisions of the
/// same version, including other categories. Keep sound files on the Mac.
private func checkLegacyCopies(version: Int, count: Int, fixtures: [String: String]) throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_\(version)"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    var candidates = [String: AlchemyInstalledPreset]()
    var expected = [String: String]()
    for entry in try library.catalog() where entry.origin == "factory" {
        let preset = try library.read(entry)
        let header = String(decoding: preset.data.prefix(256), as: UTF8.self)
        guard header.split(whereSeparator: { $0.isNewline }).contains("Version = \(version)") else { continue }
        try #require(candidates[entry.name] == nil)
        candidates[entry.name] = try AlchemyInstalledPreset(preset, home: library.home)
        expected[entry.name] = AlchemyInstalledPreset.measuredSounds[AlchemyLibrary.digest(preset.data)]
    }
    try #require(candidates.count == count)
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    for (name, stem) in fixtures {
        let fingerprint = try #require(expected[name])
        let selected = try #require(candidates[name])
        var copies = Set<Data>()
        for suffix in ["118", "back118"] {
            let file = directory.appendingPathComponent(stem + suffix + ".acp")
            let data = try Data(contentsOf: file)
            try #require(copies.insert(data).inserted)
            let patch = try AlchemyPatch(data: data)
            #expect(patch.soundFingerprint == fingerprint)
            if name == "Carrier Wave Goodbye" {
                #expect(patch.lines.filter { $0.hasPrefix("ZnLoopXE = ") }.map { String($0.dropFirst("ZnLoopXE = ".count)) }
                        == ["0", "0", "0", "1", "1", "1", "0", "0", "0"])
                for zone in [4, 5, 6] {
                    var wrong = patch
                    try wrong.apply(changes: ["source.a.zone.\(zone).loop_crossfade": false])
                    #expect(!selected.matchesControls(in: wrong))
                }
            }
            if name == "Endless Didgeridoo 04" || name == "Cloud Chamber" {
                var lines = patch.lines
                let i = try #require(lines.firstIndex(of: "LegAdGai = 0"))
                lines[i] = "LegAdGai = 1"
                let wrong = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(!selected.matchesControls(in: wrong))
            }
            if name == "Rain on Windscreen" {
                let indices = patch.lines.indices.filter { patch.lines[$0].hasPrefix("ArpCur = ") }
                try #require(indices.count == 5)
                for (position, index) in indices.enumerated() {
                    var lines = patch.lines
                    let original = position == 0 ? "0.0667" : "0.0000"
                    try #require(lines[index] == "ArpCur = " + original)
                    lines[index] = position == 0 ? "ArpCur = 0.0450" : "ArpCur = 0.0667"
                    let wrong = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                    #expect(!selected.matchesControls(in: wrong))
                }
            }
            if let count = ["Arcadia": 26, "Knocking Percussion": 17,
                            "Positronic Consciousness": 10, "Staccato Arps": 120][name] {
                // Mutate the actual stored rows. This also covers disabled
                // sources without passing through the user edit gate.
                let rows = patch.lines.indices.filter { patch.lines[$0].hasPrefix("ZnLoopXE = ") }
                try #require(rows.count == count)
                for row in rows {
                    var edited = patch.lines
                    let original = edited[row]
                    try #require(original == "ZnLoopXE = 0" || original == "ZnLoopXE = 1")
                    edited[row] = original == "ZnLoopXE = 0" ? "ZnLoopXE = 1" : "ZnLoopXE = 0"
                    #expect(!selected.matchesPlayback(in: edited))
                    if name != "Staccato Arps" || row == rows.first || row == rows.last {
                        let wrong = try AlchemyPatch(data: Data(edited.joined(separator: patch.newline).utf8))
                        #expect(!selected.matchesControls(in: wrong))
                    }
                }
            }
            let observed = try AlchemySampleReadback.observe(patch, exportedAt: file)
            let matches = candidates.compactMap { key, candidate in candidate.matches(observed) ? key : nil }
            #expect(matches == [name], "Unexpected match for \(file.lastPathComponent)")

            // The general installed comparison omits OutputLimiterOn.
            // A complete fingerprint must still catch a one-bit change.
            var changed = patch
            let limiter = try #require(patch.fields["master.output_limiter"]?.decoded as? Bool)
            try changed.apply(changes: ["master.output_limiter": !limiter])
            let copy = scratch.appendingPathComponent(file.lastPathComponent)
            try changed.data.write(to: copy, options: .withoutOverwriting)
            let altered = try AlchemySampleReadback.observe(changed, exportedAt: copy)
            #expect(altered.sourceDigests == observed.sourceDigests)
            #expect(altered.patch.soundFingerprint != fingerprint)
            #expect(!selected.matches(altered))
        }
    }
}
#endif
