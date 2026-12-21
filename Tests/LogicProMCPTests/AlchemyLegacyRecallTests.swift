#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Check independent Save A Copy As exports against every installed v162
/// revision, including other categories. Keep the sound files on the Mac.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_162"] != nil))
func legacy162RecallMatchesOnlySelectedRevision() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_162"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    var candidates = [String: AlchemyInstalledPreset]()
    var expected = [String: String]()
    for entry in try library.catalog() where entry.origin == "factory" {
        let preset = try library.read(entry)
        let header = String(decoding: preset.data.prefix(256), as: UTF8.self)
        guard header.split(whereSeparator: { $0.isNewline }).contains("Version = 162") else { continue }
        try #require(candidates[entry.name] == nil)
        candidates[entry.name] = try AlchemyInstalledPreset(preset, home: library.home)
        expected[entry.name] = AlchemyInstalledPreset.measuredSounds[AlchemyLibrary.digest(preset.data)]
    }
    try #require(candidates.count == 17)
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let fixtures = [
        "Metallic Percussion": "metal126",
        "Splashy Keys": "splash126",
        "Carrier Wave Goodbye": "carrier126"
    ]
    for (name, stem) in fixtures {
        let fingerprint = expected[name]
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
