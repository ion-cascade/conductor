#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Keep the independently exported files on the Mac with the installed media.
/// A matching name alone grants no identity, even within the same bank.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_BASS"] != nil))
func legacyBassExportsMatchOnlyTheirOwnRevision() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_BASS"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let bank = try library.catalog().filter { $0.origin == "factory" && $0.category == "z_Legacy/Bass" }
    try #require(bank.count == 28)
    let fixtures = ["Brawler": "brawler118", "Power Drone": "powerdrone118", "Water Jug Smack Bass": "jug118"]
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    var checked = Set<String>()
    var legacy = Set<String>()
    var rejected = 0
    let candidates = try bank.map { entry in
        let preset = try library.read(entry)
        let header = String(decoding: preset.data.prefix(256), as: UTF8.self)
        if header.contains("Version = 162") || header.contains("Version = 163") {
            legacy.insert(preset.name)
        }
        return (entry.name, try AlchemyInstalledPreset(preset, home: library.home))
    }
    try #require(legacy == Set(fixtures.keys))
    for (name, leaf) in fixtures {
        let url = directory.appendingPathComponent(leaf + ".acp")
        var patch = try AlchemyPatch(data: Data(contentsOf: url))
        let observation = try AlchemySampleReadback.observe(patch, exportedAt: url)
        for (other, candidate) in candidates {
            if name == other {
                try #require(candidate.matches(observation))
                try #require(checked.insert(name).inserted)
                // A different cutoff preserves the legacy projection. Only the
                // full native fingerprint can distinguish this substitution.
                let cutoff = try #require(patch.fields["filter.1.cutoff"]?.decoded as? Double)
                try patch.apply(changes: ["filter.1.cutoff": cutoff < 0.5 ? 0.75 : 0.25])
                let copy = scratch.appendingPathComponent(leaf + ".acp")
                try patch.data.write(to: copy, options: .withoutOverwriting)
                let changed = try AlchemySampleReadback.observe(patch, exportedAt: copy)
                try #require(candidate.matchesControls(in: changed.patch))
                try #require(changed.sourceDigests == observation.sourceDigests)
                try #require(!candidate.matches(changed))
            } else {
                try #require(!candidate.matches(observation))
                rejected += 1
            }
        }
    }
    #expect(checked == Set(fixtures.keys))
    #expect(rejected == (bank.count - 1) * fixtures.count)
    print("Legacy bass exports", checked.count, "rejected substitutions", rejected)
}
#endif
