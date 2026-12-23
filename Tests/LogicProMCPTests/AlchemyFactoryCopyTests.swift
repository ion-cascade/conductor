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
    func checkFactoryBatch() async throws {
        let names = try #require(Self.batch).split(separator: "\n").map(String.init)
        try #require(!names.isEmpty && Set(names).count == names.count)
        // Only offline copies run concurrently. Each verification owns its
        // decoder, file identities and temporary edit directory. Bound the
        // number of decoders even when checking a whole bank.
        try await withThrowingTaskGroup(of: String.self) { group in
            var pending = names.makeIterator()
            var checked = Set<String>()
            for _ in 0..<min(4, names.count) {
                if let name = pending.next() {
                    group.addTask { try Self.verifyBatchEntry(name) }
                }
            }
            while let finished = try await group.next() {
                checked.insert(finished)
                if let name = pending.next() {
                    group.addTask { try Self.verifyBatchEntry(name) }
                }
            }
            try #require(checked == Set(names))
        }
    }

    private static func verifyBatchEntry(_ name: String) throws -> String {
        try Task.checkCancellation()
        try AlchemyFactoryCopyTests().verify(name: name, legacyStem: nil)
        return name
    }

    @Test(.enabled(if: path != nil), arguments: [
        ("Aquifer Blockage", "bx120a"),
        ("Bamboo Slurp", "bx120b"),
        ("Crypt Bass", "bx120c")
    ])
    func factoryCopiesMatchInstalledSound(name: String, stem: String) throws {
        try verify(name: name, legacyStem: stem + "raw")
    }

    // Compare the full route, including depth modulation, before reverting
    // just its primary map index in the negative test.
    private static let migratedRoutes = [
        "Spring Boing": ["SAmp = 0.5500 0.0000 2", "  Type = 1", "  Id = 1", "  ModMap = 1",
            "  Depth = 0.5000 0.0000 1", "    Type = 6", "    Id = 6", "    ModMap = 0", "    Depth = 1.0000"],
        "Beneath The Waves": ["STunCrs = 0.5521 0.0000 1", "  Type = 1", "  Id = 3", "  ModMap = 1",
            "  Depth = 0.6875 0.0000 1", "    Type = 5", "    Id = 3", "    ModMap = 0", "    Depth = 1.0000"],
        "Jupiter Red": ["SF1Cut = 0.6550 0.0000 2", "  Type = 1", "  Id = 4", "  ModMap = 1",
            "  Depth = 0.5000 0.0000 1", "    Type = 6", "    Id = 2", "    ModMap = 0", "    Depth = 0.6750"],
        "Luscious Ambient Patterns": ["SAmp = 0.8900 0.0000 1", "  Type = 1", "  Id = 0", "  ModMap = 1",
            "  Depth = 0.5000 0.0000 1", "    Type = 6", "    Id = 2", "    ModMap = 0", "    Depth = 0.7250"]
    ]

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
            if name == "Siren's Call" {
                let mix = try #require(patch.lines.firstIndex(of: "FilMix = 1.0000"))
                var rows = patch.lines
                rows[mix] = "FilMix = 0.5000"
                let changed = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                #expect(!candidate.matchesControls(in: changed))

                let cutoff = try #require(patch.lines.firstIndex(of: "F1Cut = 0.0000 0.0000 4"))
                let last = cutoff + 17
                let route = ["  Type = 9", "  Id = 2", "  ModMap = 0", "  Depth = 0.8000"]
                try #require(patch.lines.dropFirst(last).starts(with: route))
                rows = patch.lines
                rows[last + 3] = "  Depth = 0.7000"
                let altered = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                #expect(candidate.matchesControls(in: altered))
                let result = try AlchemySampleReadback.observe(altered, exportedAt: nil)
                #expect(result.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(result))
            }
            if let route = Self.migratedRoutes[name] {
                let start = try #require(patch.lines.firstIndex(of: route[0]))
                try #require(patch.lines.dropFirst(start + 1).starts(with: route.dropFirst()))
                var lines = patch.lines
                lines[start + 3] = "  ModMap = 0"
                let reverted = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(candidate.matchesControls(in: reverted))
                let result = try AlchemySampleReadback.observe(reverted, exportedAt: nil)
                #expect(result.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(result))
            }
            if name == "Land Of Snow And Ice" {
                let index = try #require(patch.lines.firstIndex(of: "Cont4Lbl = FX Pitch"))
                for caption in [" FX Pitch", "FX  Pitch", "FX Pitch "] {
                    var rows = patch.lines
                    rows[index] = "Cont4Lbl = " + caption
                    let altered = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                    #expect(!candidate.matchesControls(in: altered))
                }
            }
            if name == "Underground Reservoir Tank FX Kit" {
                try checkFactoryLoopEnds(patch, candidate, zones: 53, sliceCount: 5,
                    endpoints: [(27, 4.86172342, 4.86174583)])
            }
            if ["Let Her Go", "Celtic Fairy", "Slavic Lands"].contains(name) {
                let route = ["  Type = 6", "  Id = 6", "  ModMap = 4", "  Depth = 0.7500"]
                let index = try #require(patch.lines.firstIndex { $0.hasPrefix("FilRes = ") })
                try #require(index + 4 < patch.lines.count)
                try #require(Array(patch.lines[(index + 1)...(index + 4)]) == route)
                var lines = patch.lines
                lines[index + 4] = "  Depth = 0.0000"
                let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(candidate.matchesControls(in: changed))
                let mutated = try AlchemySampleReadback.observe(changed, exportedAt: nil)
                #expect(mutated.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(mutated))
            }
            if let source = ["Hold Me": "5", "Hit Me": "0", "Sound Cloud": "11"][name] {
                let row = try #require(patch.lines.firstIndex(of: "F2Res = 1.0000 0.0000 1"))
                try #require(row + 4 < patch.lines.count)
                try #require(patch.lines[row + 1] == "  Type = 6")
                try #require(patch.lines[row + 2] == "  Id = " + source)
                try #require(patch.lines[row + 3] == "  ModMap = 0")
                try #require(patch.lines[row + 4] == "  Depth = 0.2500")
                var lines = patch.lines
                lines[row + 4] = "  Depth = 1.0000"
                let undo = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(candidate.matchesControls(in: undo))
                let restoredDepth = try AlchemySampleReadback.observe(undo, exportedAt: nil)
                #expect(restoredDepth.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(restoredDepth))
            }
            if ["Distant Ocean Pad", "Glassy Sheen Pad"].contains(name) {
                let row = try #require(patch.lines.firstIndex(of: "F1Cut = 0.0000 0.0000 2"))
                try #require(row + 8 < patch.lines.count)
                let extraRoute = ["  Type = 9", "  Id = 2", "  ModMap = 0", "  Depth = 0.8000"]
                try #require(Array(patch.lines[(row + 5)...(row + 8)]) == extraRoute)
                var lines = patch.lines
                lines[row + 8] = "  Depth = 0.7000"
                let edited = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                let changedRoute = try AlchemySampleReadback.observe(edited, exportedAt: nil)
                #expect(changedRoute.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(changedRoute))
            }
            if name == "Water Gear" {
                // Logic converts both resonance and modulation depth for source C.
                var lines = patch.lines
                let index = try #require(lines.firstIndex(of: "SF2Res = 0.8475 0.0000 1"))
                try #require(index + 4 < lines.count)
                try #require(Array(lines[(index + 1)...(index + 4)]) ==
                    ["  Type = 4", "  Id = 0", "  ModMap = 0", "  Depth = 0.4200"])
                lines[index + 4] = "  Depth = 0.6600"
                let reverted = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                let result = try AlchemySampleReadback.observe(reverted, exportedAt: nil)
                #expect(result.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(result))
            }
            if name == "Fractal Chimes" || name == "Serpent Singers" {
                let route = ["Pan = 0.0000 0.0000 1", "  Type = 5", "  Id = 11", "  ModMap = 0", "  Depth = 1.0000"]
                try #require(AlchemyInstalledPreset.masterPan(patch.lines) == route)
                let start = try #require(patch.lines.firstIndex(of: "<master>"))
                let pan = try #require(patch.lines[start...].firstIndex(of: route[0]))
                for (offset, value) in [(2, "  Id = 8"), (2, "  Id = 10"), (4, "  Depth = 0.5000")] {
                    var lines = patch.lines
                    lines[pan + offset] = value
                    let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                    #expect(!candidate.matchesControls(in: changed))
                }
            }
            if name == "Messages From Space" {
                // A and B both start at 1. Only A uses the migrated filter.
                var lines = patch.lines
                let indices = lines.indices.filter { lines[$0].hasPrefix("SF1Res = ") }
                try #require(indices.count == 4)
                try #require(lines[indices[0]] == "SF1Res = 0.5000")
                try #require(lines[indices[1]] == "SF1Res = 1.0000")
                lines.swapAt(indices[0], indices[1])
                let swapped = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(!candidate.matchesControls(in: swapped))
            }
            if name == "Ice Water Keys" {
                let rows = patch.lines.filter { $0.hasPrefix("SF2Res = ") }
                #expect(rows == ["SF2Res = 0.0000", "SF2Res = 1.0000", "SF2Res = 0.0000", "SF2Res = 0.0000"])
            }
            let conversions: [(String, String)]
            switch name {
            case "Ice Water Keys":
                conversions = [("FilRes = 0.8600", "FilRes = 0.2800"), ("SF2Res = 1.0000", "SF2Res = 0.0000")]
            case "Thumping Loop":
                conversions = [("FilRes = 1.0000", "FilRes = 0.0000"), ("SF1Res = 1.0000", "SF1Res = 0.0000")]
            case "Distant Battle Horn":
                conversions = [("FilRes = 1.0000", "FilRes = 0.0000"), ("SF2Res = 1.0000", "SF2Res = 0.0000")]
            case "Moon Water Keys":
                conversions = [("FilRes = 0.7400", "FilRes = 0.5200")]
            default:
                conversions = []
            }
            for (saved, original) in conversions {
                let installed = String(decoding: file.data, as: UTF8.self).split(whereSeparator: { $0.isNewline })
                try #require(installed.contains(Substring(original)))
                var lines = patch.lines
                let index = try #require(lines.firstIndex(of: saved))
                lines[index] = original
                let reverted = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                let result = try AlchemySampleReadback.observe(reverted, exportedAt: nil)
                #expect(result.sourceDigests == observed.sourceDigests)
                #expect(!candidate.matches(result))
            }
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
