import Foundation
import Testing
@testable import LogicProMCP

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ZONES"] != nil))
func factoryZoneBounds() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ZONES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    let cases = [
        ("Water Shredder", "water118", "source.d.zone.9.high_key", "ZnHiKey", 139),
        ("Echo Back Bass", "echo118", "source.b.zone.9.high_key", "ZnHiKey", 139),
        ("Tools Of Construction", "tools118", "source.a.zone.61.key", "ZnKey", -1),
    ]
    for (title, leaf, id, key, value) in cases {
        let matches = entries.filter { $0.name == title }
        try #require(matches.count == 1)
        let installed = try AlchemyInstalledPreset(library.read(matches[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        let data = try Data(contentsOf: url)
        var patch = try AlchemyPatch(data: data)
        let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
        let verified = installed.matches(native)
        try #require(verified, "Unexpected native conversion in \(title)")
        if title == "Water Shredder" {
            let rows = patch.lines.indices.filter { patch.lines[$0].hasPrefix("SF3Res = ") }
            try #require(rows.count == 4)
            #expect(patch.lines[rows[2]] == "SF3Res = 0.5000")
            for other in ["1.0000", "0.5001"] {
                var restored = patch.lines
                restored[rows[2]] = "SF3Res = " + other
                let changed = try AlchemyPatch(data: Data(restored.joined(separator: patch.newline).utf8))
                let accepted = installed.matchesControls(in: changed)
                #expect(!accepted)
            }
        }
        #expect(patch.readOnlyZoneValues == [id: value])
        #expect(patch.fields[id] == nil)
        #expect(patch.report()["read_only_zone_values"] as? [String: Int] == [id: value])
        #expect(throws: Error.self) { try patch.apply(changes: [id: 60, "master.pan": 0.25]) }
        #expect(patch.data == data)
        let row = try #require(patch.lines.firstIndex(of: key + " = " + String(value)))
        for change in [key + " = 140", key + " = -2", patch.lines[row] + patch.newline + patch.lines[row]] {
            var lines = patch.lines
            lines[row] = change
            #expect(throws: Error.self) { _ = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8)) }
        }
        let sample = value == 139 ? "Analog Wow Bass C4.wav" : "Dark Strike Crash 1.caf"
        let wrongPath = patch.lines.joined(separator: patch.newline)
            .replacingOccurrences(of: sample, with: "Other.wav")
        #expect(throws: Error.self) { _ = try AlchemyPatch(data: Data(wrongPath.utf8)) }
        var clamped = patch.lines
        clamped[row] = key + " = 127"
        let altered = try AlchemyPatch(data: Data(clamped.joined(separator: patch.newline).utf8))
        #expect(!installed.matchesControls(in: altered))
        let prefix = String(id.prefix(through: try #require(id.lastIndex(of: "."))))
        try patch.apply(changes: [prefix + "pan": 0.375])
        #expect(patch.fields[prefix + "pan"]?.text == "0.375")
        #expect(patch.lines[row] == native.patch.lines[row])
        try patch.apply(changes: ["master.pan": 0.25])
        #expect(patch.readOnlyZoneValues == [id: value])
    }
}

@Test func zoneImportRejectsNativeOutliers() {
    for (root, upper) in [(-1, 60), (72, 139)] {
        let input = AlchemyPatch.ZoneInput(path: "sample.wav", key: root, lowKey: 0, highKey: upper,
                                           lowVelocity: 0, highVelocity: 127)
        #expect(!input.valid)
        #expect(throws: Error.self) { _ = try AlchemyPatch.Kind.midi.encode(root < 0 ? root : upper, id: "key") }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_TOOL_GRAINS"] != nil))
func factoryGrainTimingPreservesOutlierZone() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_TOOL_GRAINS"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Tools Of Construction" }
    try #require(entries.count == 1)
    let installed = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
    func observe(_ file: String) throws -> AlchemySampleReadback.Observation {
        let url = directory.appendingPathComponent(file + "118.acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        return try AlchemySampleReadback.observe(patch, exportedAt: url)
    }

    let factory = try observe("toolstest")
    let reopened = try observe("toolsfixed")
    try #require(installed.matches(factory))
    try #require(!installed.matches(reopened))
    try #require(factory.sourceDigests == reopened.sourceDigests)
    try #require(factory.patch.samplePaths == reopened.patch.samplePaths)
    let zone = ["source.a.zone.61.key": -1]
    #expect(factory.patch.readOnlyZoneValues == zone)
    #expect(reopened.patch.readOnlyZoneValues == zone)
    let key = "source.a.granular.random_time"
    var patch = factory.patch
    try #require(patch.fields[key]?.decoded as? Double == 0.03)
    try #require(reopened.patch.fields[key]?.decoded as? Double == 0)
    try patch.apply(changes: [key: 0])
    #expect(patch.soundFingerprint == reopened.patch.soundFingerprint)
    try patch.apply(changes: [key: 0.03])
    #expect(patch.soundFingerprint == factory.patch.soundFingerprint)
}
