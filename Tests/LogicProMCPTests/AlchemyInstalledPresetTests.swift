#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

@Test func installedAlchemySoundPinsBelongToKnownRevisions() {
    let pins = AlchemyInstalledPreset.measuredSounds
    #expect(pins.count == 16)
    #expect(Set(pins.keys).isSubset(of: Set(AlchemyInstalledRevisions.byLocation.values)))
    #expect(Set(pins.values).count == pins.count)
    #expect(pins.values.allSatisfy { $0.count == 64 && $0.allSatisfy(\.isHexDigit) })
}

/// Opt-in host audit. Save each reference through Logic's Save A Copy As in
/// an isolated fixture directory. No factory settings are checked into Git.
/// This checks substitutions against those exports, not 458 native loads.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func installedAlchemySelectionAndIndependentReadback() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let refs = ["Arp Voyage": "Arp", "Another Time-Lapse": "Another", "Coal Scuttler": "Coal"]
    var exports = [String: AlchemySampleReadback.Observation]()
    for (name, leaf) in refs {
        let url = directory.appendingPathComponent(leaf + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        exports[name] = try AlchemySampleReadback.observe(patch, exportedAt: url)
    }
    let installed = try library.catalog().filter { $0.origin != "user" }
    try #require(installed.count == AlchemyInstalledRevisions.byLocation.count)
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    var seen = Set<[String: [String]]>()
    var matched = Set<String>()
    var refused = 0
    for entry in installed.sorted(by: { (refs[$0.name] == nil ? 1 : 0) < (refs[$1.name] == nil ? 1 : 0) }) {
        let selected = try library.read(entry)
        let candidate = try AlchemyInstalledPreset(selected, home: library.home)
        try #require(seen.insert(candidate.identity).inserted)
        for (name, observed) in exports {
            if candidate.matches(observed) {
                try #require(name == selected.name)
                try #require(matched.insert(name).inserted)
                let url = directory.appendingPathComponent(try #require(refs[name]) + ".acp")
                let text = try String(contentsOf: url, encoding: .utf8)
                // Neither mutation changes the preset name, sources or media.
                // The filter bypass lies outside the legacy identity fields.
                for (from, to) in [("Pan = 0.5000", "Pan = 0.4000"), ("F1On = 1", "F1On = 0")] {
                    let altered = text.replacingOccurrences(of: from, with: to)
                    try #require(altered != text)
                    let patch = try AlchemyPatch(data: Data(altered.utf8))
                    let copy = scratch.appendingPathComponent(UUID().uuidString + ".acp")
                    try patch.data.write(to: copy, options: .withoutOverwriting)
                    let changed = try AlchemySampleReadback.observe(patch, exportedAt: copy)
                    try #require(changed.sourceDigests == observed.sourceDigests)
                    try #require(!candidate.matches(changed))
                }
            } else {
                try #require(name != selected.name)
                refused += 1
            }
        }
    }
    #expect(matched == Set(refs.keys))
    #expect(refused == (installed.count - 1) * refs.count)
    print("Alchemy installed revisions", seen.count, "matched native references", matched.count,
          "rejected substitutions", refused)
}
#endif
