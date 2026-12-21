import Foundation
import Testing
@testable import LogicProMCP

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MARKERS"] != nil))
func alchemyLongMarkerExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MARKERS"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    for (name, leaf) in [("Aquaponics", "aqua118"), ("At The Ruins", "ruins118")] {
        let matches = entries.filter { $0.name == name }
        try #require(matches.count == 1)
        let candidate = try AlchemyInstalledPreset(library.read(matches[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        var patch = try AlchemyPatch(data: Data(contentsOf: url))
        let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
        try #require(candidate.matches(native))
        if name == "At The Ruins" {
            let pair = "SStrtch = 0.0600 0.0800"
            let index = try #require(patch.lines.firstIndex(of: pair))
            #expect(patch.fields["source.a.stretch"] == nil)
            #expect(patch.fields["source.b.stretch"] != nil)
            #expect(throws: Error.self) { try patch.apply(changes: ["source.a.stretch": 0.5]) }
            try patch.apply(changes: ["master.pan": 0.25])
            #expect(patch.lines[index] == pair)
            for bad in ["SStrtch = 0.0600 0.0801", pair + patch.newline + "  Id = 1"] {
                var rows = patch.lines
                rows[index] = bad
                #expect(throws: Error.self) { _ = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8)) }
            }
        }
    }
}

@Test func alchemyMarkerProjectionUsesLoopIndices() throws {
    let rows = ["ZnFile = ", "ZnLoopE = 5", "ZnLoopS = 2"]
    let old = rows + ["ZnWarpMk = 7 1", "0 1 2 3 4 5 6", "0 0 0 0 0 0 0", "ZnSlceMk = 0 1", "", ""]
    let fresh = rows + ["ZnWarpMk = 4 1", "0 2 5 6", "0 0 0 0", "ZnSlceMk = 7 1", "0 1 2 3 4 5 6", "0 0 0 0 0 0 0"]
    let expected = try #require(AlchemyFactoryMarkers(old))
    let native = try #require(AlchemyFactoryMarkers(fresh))
    #expect(expected.matches(native))
    #expect(native.matches(native))
    for (index, change) in [(4, "0 2 3 6"), (7, "0 1 2 3.5 4 5 6"), (8, "0 1 0 0 0 0 0")] {
        var changed = fresh
        changed[index] = change
        let altered = try #require(AlchemyFactoryMarkers(changed))
        #expect(!expected.matches(altered))
    }
    for value in ["0 2 5", "0 nan 5 6", "0 2 infinity 6", "0 5 2 6", "-1 2 5 6"] {
        var invalid = fresh
        invalid[4] = value
        #expect(AlchemyFactoryMarkers(invalid) == nil)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MARKERS"] != nil))
func alchemyInstalledMarkerInventory() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin != "user" }
    try #require(entries.count == AlchemyInstalledRevisions.byLocation.count)
    var total = 0, extended = 0
    var longest = [String: Int]()
    for entry in entries {
        let file = try library.read(entry)
        let text = try #require(String(data: file.data, encoding: .utf8))
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let markers = try #require(AlchemyFactoryMarkers(lines))
        for zone in markers.zones {
            if entry.origin == "factory" {
                try #require(zone.slices.times.isEmpty)
                try #require(zone.start > 0 && zone.start < zone.end && zone.end < zone.warp.times.count - 1)
                total += 1
                if zone.warp.times.count > 5 { extended += 1 }
                if zone.warp.times.count > 88 {
                    try #require(zone.warp.times.count == 507)
                    longest[entry.name, default: 0] += 1
                }
            } else {
                try #require(!zone.slices.times.isEmpty)
            }
        }
    }
    #expect(total == 9962)
    #expect(extended == 1199)
    #expect(longest == ["Sweet Bell": 29, "Pluck Me": 29])
}
