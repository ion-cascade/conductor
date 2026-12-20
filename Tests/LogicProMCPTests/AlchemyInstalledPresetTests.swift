#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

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
    var seen = Set<[String: [String]]>()
    var matched = Set<String>()
    var refused = 0
    for entry in installed {
        let selected = try library.read(entry)
        let candidate = try AlchemyInstalledPreset(selected, home: library.home)
        try #require(seen.insert(candidate.identity).inserted)
        for (name, observed) in exports {
            if candidate.matches(observed) {
                try #require(name == selected.name)
                try #require(matched.insert(name).inserted)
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
