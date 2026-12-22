import Foundation
import Testing
@testable import LogicProMCP

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MORPH_MARKERS"] != nil))
func reservoirRhodesRequiresBothMigratedResonanceAndDepth() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MORPH_MARKERS"])
    let library = AlchemyLibrary()
    let entry = try #require(try library.catalog().first { $0.origin == "factory" && $0.name == "Reservoir Rhodes" })
    let candidate = try AlchemyInstalledPreset(library.read(entry), home: library.home)
    for name in ["rhodes136118.acp", "rhodes136back118.acp"] {
        let url = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent(name)
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        let observation = try AlchemySampleReadback.observe(patch, exportedAt: url)
        try #require(candidate.matches(observation))
        let index = try #require(patch.lines.firstIndex(of: "F1Res = 1.0000 0.0000 1"))
        try #require(patch.lines.count > index + 4)
        #expect(patch.lines[index + 4] == "  Depth = 0.2500")
        for (offset, replacement) in [(0, "F1Res = 0.0000 0.0000 1"), (4, "  Depth = 1.0000")] {
            var lines = patch.lines
            lines[index + offset] = replacement
            let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            let altered = try AlchemySampleReadback.observe(changed, exportedAt: nil)
            #expect(!candidate.matches(altered))
        }
    }
}
