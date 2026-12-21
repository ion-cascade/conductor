#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Each setting is exported from Logic after saving and reopening. Resolve
/// each export's own CAFs against the two WAVs in the project before comparing.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_PROJECT"] != nil))
func alchemyLoopModeExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_PROJECT"])
    let project = URL(fileURLWithPath: path, isDirectory: true)
    func read(_ name: String) throws -> AlchemySampleReadback.Observation {
        let file = project.deletingLastPathComponent().appendingPathComponent(name + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: file))
        return try AlchemySampleReadback.observe(patch, exportedAt: file, project: project)
    }
    let base = try read("looporiginal118")
    let id = "source.a.zone.1.loop_mode"
    let peer = "source.a.zone.2.loop_mode"
    try #require(base.sampleDigest != nil)
    try #require(base.patch.fields[id]?.decoded as? Int == 1)
    try #require(base.patch.fields[peer]?.decoded as? Int == 1)
    var fingerprints = Set<String>()
    for mode in 0...6 {
        let reopened = try read("loop\(mode)native118")
        var expected = base.patch
        try expected.apply(changes: [id: mode])
        try #require(expected.soundFingerprint == reopened.patch.soundFingerprint)
        try #require(reopened.sampleDigest == base.sampleDigest)
        try #require(reopened.sourceDigests == base.sourceDigests)
        try #require(reopened.patch.fields[peer]?.decoded as? Int == 1)
        try #require(reopened.patch.fields[id]?.decoded as? Int == mode)
        try #require(fingerprints.insert(expected.soundFingerprint).inserted)
    }
    #expect(fingerprints.count == 7)
}
#endif
