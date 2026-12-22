#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Each pair is exported independently in Logic before and after reopening.
/// Keep Apple patches and audio outside the repository.
struct AlchemyFactoryCopyTests {
    private static let path = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"]

    private static let batch = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_NAMES"]

    /// Pass the names under review separated by newlines. Resolve their copy
    /// filenames from the installed revisions, never from a supplied path.
    @Test(.enabled(if: batch != nil))
    func checkFactoryBatch() throws {
        let names = try #require(Self.batch).split(separator: "\n").map(String.init)
        try #require(!names.isEmpty && Set(names).count == names.count)
        for name in names {
            try verify(name: name, legacyStem: nil)
        }
    }

    @Test(.enabled(if: path != nil), arguments: [
        ("Aquifer Blockage", "bx120a"),
        ("Bamboo Slurp", "bx120b"),
        ("Crypt Bass", "bx120c")
    ])
    func factoryCopiesMatchInstalledSound(name: String, stem: String) throws {
        try verify(name: name, legacyStem: stem + "raw")
    }

    private func verify(name: String, legacyStem: String?) throws {
        let directory = URL(fileURLWithPath: try #require(Self.path), isDirectory: true)
        let library = AlchemyLibrary()
        let origin = ["#default", "#init"].contains(name) ? "bundled" : "factory"
        let entries = try library.catalog().filter { $0.origin == origin && $0.name == name }
        try #require(entries.count == 1)
        let file = try library.read(entries[0])
        let candidate = try AlchemyInstalledPreset(file, home: library.home)
        let revision = AlchemyLibrary.digest(file.data)
        let sound = try #require(AlchemyInstalledPreset.measuredSounds[revision])
        let stem: String
        if origin == "bundled" {
            #expect(candidate.settingName == (name == "#default" ? "User Default" : "User Initialize"))
            stem = String(name.dropFirst()) + "143"
        } else {
            #expect(candidate.settingName == name)
            stem = legacyStem ?? ("m2x" + String(revision.prefix(12)))
        }
        var copies = Set<UInt64>()
        for suffix in ["118", "back118"] {
            let url = directory.appendingPathComponent(stem + suffix + ".acp")
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let inode = try #require(attributes[.systemFileNumber] as? NSNumber)
            try #require(copies.insert(inode.uint64Value).inserted)
            let patch = try AlchemyPatch(data: Data(contentsOf: url))
            try #require(patch.soundFingerprint == sound)
            let observed = try AlchemySampleReadback.observe(patch, exportedAt: url)
            try #require(candidate.matches(observed))
            var altered = patch
            let level = try #require(altered.fields["arp.level"]?.decoded as? Double)
            try altered.apply(changes: ["arp.level": level < 0.5 ? 0.75 : 0.25])
            try #require(altered.soundFingerprint != sound)
            try #require(candidate.matchesControls(in: altered))
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: folder) }
            let copy = folder.appendingPathComponent(url.lastPathComponent)
            try altered.data.write(to: copy, options: .withoutOverwriting)
            let changed = try AlchemySampleReadback.observe(altered, exportedAt: copy)
            #expect(changed.sourceDigests == observed.sourceDigests)
            #expect(!candidate.matches(changed))
        }
    }
}
#endif
