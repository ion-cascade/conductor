#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryPanTests {
    @Test func panBelongsToTheMasterAndIncludesNestedDepth() throws {
        let vector = ["<arp>", "Pan =   0.500 0.500 "]
        let tree = ["Pan = 0.5000 0.0000 1", "  Type = 1", "  Id = 4", "  ModMap = 0",
                    "  Depth = 0.5000 0.0000 1", "    Type = 6", "    Id = 5",
                    "    ModMap = 11", "    Depth = 1.0000"]
        let master = ["<master>", "Amp = 1.0000"] + tree + ["TuneFine = 0.5000"]
        #expect(AlchemyInstalledPreset.masterPan(master + vector) == tree)
        #expect(AlchemyInstalledPreset.masterPan(vector + master) == tree)
        #expect(AlchemyInstalledPreset.masterPan(vector) == nil)
        #expect(AlchemyInstalledPreset.masterPan(["<master>"] + vector) == nil)
        #expect(AlchemyInstalledPreset.masterPan(master + master) == nil)
        #expect(AlchemyInstalledPreset.masterPan(master + tree) == nil)
        for offset in tree.indices {
            var changed = master
            changed[2 + offset] += "1"
            #expect(AlchemyInstalledPreset.masterPan(changed) != tree)
        }
    }

    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"]

    @Test(.enabled(if: directory != nil))
    func installedMasterPanCoverage() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin != "user" }
        try #require(entries.count == 458)
        var counts = [Int: Int]()
        var migrated = Set<String>()
        for entry in entries {
            let preset = try library.read(entry)
            let lines = String(decoding: preset.data, as: UTF8.self).split(whereSeparator: { $0.isNewline })
            let start = try #require(lines.firstIndex(of: "<master>"))
            let section = lines.dropFirst(start + 1).prefix { !$0.hasPrefix("<") }
            let pan = section.filter { $0.hasPrefix("Pan = ") }
            try #require(pan.count == 1)
            let row = try #require(pan.first)
            let parts = row.dropFirst(6).split(separator: " ")
            try #require(parts.count == 1 || parts.count == 3)
            let routes = parts.count == 1 ? 0 : Int(parts[2]) ?? -1
            counts[routes, default: 0] += 1
            let signature = try #require(AlchemyInstalledPreset.masterPan(lines.map(String.init)))
            try #require(signature.first == String(row))
            try #require(signature.filter { $0.hasPrefix("  Type = ") }.count == routes)
            if routes > 0 {
                let installed = try AlchemyInstalledPreset(preset, home: library.home)
                if ["Vocal Percussion", "Fractal Chimes", "Serpent Singers"].contains(entry.name) {
                    let route = ["Pan = 0.0000 0.0000 1", "  Type = 5", "  Id = 8", "  ModMap = 0", "  Depth = 1.0000"]
                    try #require(signature == route)
                    var native = route
                    native[2] = "  Id = 11"
                    #expect(installed.identity["Pan"] == native)
                    migrated.insert(entry.name)
                } else {
                    #expect(installed.identity["Pan"] == signature)
                }
            }
        }
        print("Master pan route counts", counts)
        #expect(migrated == ["Vocal Percussion", "Fractal Chimes", "Serpent Singers"])
        #expect(counts == [0: 427, 1: 30, 2: 1])
    }

    private static let copies = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAN"]

    @Test(.enabled(if: copies != nil))
    func independentPanCopies() throws {
        let folder = URL(fileURLWithPath: try #require(Self.copies))
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin == "factory" }
        func read(_ name: String) throws -> AlchemySampleReadback.Observation {
            let url = folder.appendingPathComponent(name + ".acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: url))
            return try AlchemySampleReadback.observe(patch, exportedAt: url)
        }
        let bell = try #require(entries.first { $0.name == "Prismatic Bell" })
        let revision = try AlchemyInstalledPreset(library.read(bell), home: library.home)
        for file in ["bellrefusal118", "bellafter118"] {
            let copy = try read(file)
            try #require(revision.matches(copy))
            let patch = copy.patch
            let first = try #require(patch.lines.firstIndex(of: "Pan = 0.5000 0.0000 2"))
            let depth = try #require(patch.lines[(first + 1)...].firstIndex(of: "    Depth = 1.0000"))
            let slices = try #require(patch.lines.firstIndex(of: "ZnSlceMk = 4 1"))
            for index in [depth, slices + 2] {
                var lines = patch.lines
                lines[index] = index == depth ? "    Depth = 0.7500" :
                    lines[index].replacingOccurrences(of: "0.0000000000000000", with: "0.0010000000000000")
                let altered = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(!revision.matchesControls(in: altered))
            }
        }
        for (name, original, edited, pan) in [
            ("Steam Reese", "dfsteamback118", "dfsteampanback118", 0.2),
            ("Prismatic Bell", "dfbellpanback118", "dfbellpaneditback118", 0.7)
        ] {
            let found = entries.filter { $0.name == name }
            try #require(found.count == 1)
            let installed = try AlchemyInstalledPreset(library.read(found[0]), home: library.home)
            let baseline = try read(original)
            let changed = try read(edited)
            try #require(installed.matches(baseline))
            #expect(baseline.sourceDigests == changed.sourceDigests)
            #expect(!installed.matchesControls(in: changed.patch))
            #expect(!installed.matches(changed))
            var patch = baseline.patch
            try patch.apply(changes: ["master.pan": pan])
            #expect(patch.soundFingerprint == changed.patch.soundFingerprint)
            try patch.apply(changes: ["master.pan": 0.5])
            #expect(patch.data == baseline.patch.data)
        }
    }
}
#endif
