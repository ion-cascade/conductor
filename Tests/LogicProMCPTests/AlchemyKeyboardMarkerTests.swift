#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// These two settings use the same 29 zone files and the same key ranges.
/// Check the real export separately from the compressed four-point warp table.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_KEYS"] != nil))
func alchemyKeyboardMarkerExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_KEYS"])
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let bank = try library.catalog().filter { $0.origin == "factory" && $0.category == "z_Legacy/Keyboard" }
    try #require(bank.count == 24)
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    var rejected = 0
    var checked = 0
    var zones = 0
    for (name, leaf) in [("Sweet Bell", "sweetbell118"), ("Pluck Me", "pluckme118")] {
        let url = folder.appendingPathComponent(leaf + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        let observation = try AlchemySampleReadback.observe(patch, exportedAt: url)
        let exported = try #require(AlchemyFactoryMarkers(patch.lines))
        for entry in bank {
            let preset = try library.read(entry)
            let candidate = try AlchemyInstalledPreset(preset, home: library.home)
            guard entry.name == name else {
                try #require(!candidate.matches(observation))
                rejected += 1
                continue
            }
            try #require(candidate.matches(observation))
            let lines = String(decoding: preset.data, as: UTF8.self)
                .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
            let installed = try #require(AlchemyFactoryMarkers(lines))
            try #require(installed.zones.count == 29 && exported.zones.count == 29)
            for (old, new) in zip(installed.zones, exported.zones) {
                try #require(old.warp.times.count == 507 && new.warp.times.count == 4)
                try #require(old.warp == new.slices)
                try #require(new.start == 110 && new.end == 305)
                zones += 1
            }
            // Move a loop endpoint in both tables, preserving monotonicity
            // and the cross-table link. A link check alone cannot detect it.
            var rows = patch.lines
            for (header, column) in [("ZnWarpMk = 4 1", 2), ("ZnSlceMk = 507 1", 305)] {
                let index = try #require(rows.firstIndex(of: header)) + 1
                var cells = rows[index].components(separatedBy: "\t")
                try #require(cells.indices.contains(column))
                try #require(Double(cells[column]) == 1.84598505)
                cells[column] = "1.8000000000000000"
                rows[index] = cells.joined(separator: "\t")
            }
            let altered = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
            let alteredMarkers = try #require(AlchemyFactoryMarkers(altered.lines))
            #expect(!candidate.matchesControls(in: altered))
            try #require(alteredMarkers.zones.first?.warp.times[2] == 1.8)
            try #require(alteredMarkers.zones.first?.slices.times[305] == 1.8)
            let copy = scratch.appendingPathComponent(leaf + ".acp")
            try altered.data.write(to: copy, options: .withoutOverwriting)
            let changed = try AlchemySampleReadback.observe(altered, exportedAt: copy)
            try #require(observation.sourceDigests == changed.sourceDigests)
            try #require(!candidate.matches(changed))
            checked += 1
        }
    }
    #expect(checked == 2 && rejected == 46 && zones == 58)
    print("Keyboard exports", checked, "rejected substitutions", rejected, "zones", zones)
}
#endif
