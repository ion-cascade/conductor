import Foundation
import Testing
@testable import LogicProMCP

#if DEBUG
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
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_PROJECT"] != nil))
func alchemyLoopCrossfadeBounds() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_PROJECT"])
    let folder = URL(fileURLWithPath: path).deletingLastPathComponent()
    let data = try Data(contentsOf: folder.appendingPathComponent("looporiginal118.acp"))
    var patch = try AlchemyPatch(data: data)
    let base = "source.a.zone.1."
    let on = base + "loop_crossfade"
    let time = on + "_seconds"
    let mode = base + "loop_mode"
    let other = "source.a.zone.2.loop_crossfade"
    try #require(patch.fields[on]?.decoded as? Bool == false)
    try #require(patch.fields[time]?.decoded as? Double == 0.1)
    for bad: [String: Any] in [
        [on: 1], [time: 0.05], [on: true, time: true], [on: true, time: 0.0001],
        [on: true, time: 0], [on: true, time: -0.1], [on: true, time: 0.493, other: true],
        [on: true, mode: 0], [on: true, mode: 3], [on: true, "source.a.granular.mode": "0"],
        [on: true, "source.a.granular.enabled": false]
    ] {
        #expect(throws: Error.self) { try patch.apply(changes: bad) }
        #expect(patch.data == data)
    }
    try patch.apply(changes: [on: true, time: 0.05, mode: 2])
    #expect(patch.fields[other]?.decoded as? Bool == false)
    #expect(patch.fields[time]?.text == "0.050")
    // Two successive writes must enforce the same final state as a batch.
    for incompatible in [0, 3, 4, 5, 6] {
        var proposed = patch
        #expect(throws: AlchemyPatch.Failure.self) { try proposed.apply(changes: [mode: incompatible]) }
        #expect(proposed.data == patch.data)
        var disabled = patch
        try disabled.apply(changes: [on: false, mode: incompatible])
        #expect(disabled.fields[on]?.decoded as? Bool == false)
        #expect(disabled.fields[mode]?.decoded as? Int == incompatible)
        #expect(disabled.fields[time]?.text == "0.050")
        #expect(disabled.fields[other]?.decoded as? Bool == false)
    }
    try patch.apply(changes: [mode: 1])
    #expect(patch.fields[on]?.decoded as? Bool == true)
    try patch.apply(changes: [time: 0.1, mode: 1])
    try patch.apply(changes: [on: false])
    #expect(patch.data == data)
    var rows = patch.lines
    let row = try #require(patch.fields[on]?.range.lowerBound)
    rows[row] = "ZnLoopXE = 255"
    var legacy = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
    #expect(legacy.readOnlyZoneValues[on] == 255)
    #expect(legacy.fields[on] == nil)
    #expect(legacy.fields[time] == nil)
    #expect(throws: Error.self) { try legacy.apply(changes: [on: false]) }
    try legacy.apply(changes: [other: true])
    #expect(legacy.lines[row] == rows[row])
}
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_XFADE_PROJECT"] != nil))
func alchemyLoopCrossfadeNativeReadback() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_XFADE_PROJECT"])
    let project = URL(fileURLWithPath: path, isDirectory: true)
    func read(_ name: String) throws -> AlchemySampleReadback.Observation {
        let file = project.deletingLastPathComponent().appendingPathComponent(name + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: file))
        return try AlchemySampleReadback.observe(patch, exportedAt: file, project: project)
    }
    let base = try read("looporiginal118")
    let on = "source.a.zone.1.loop_crossfade"
    let duration = on + "_seconds"
    try #require(base.sampleDigest != nil)
    var fingerprints = Set([base.patch.soundFingerprint])
    for (name, seconds) in [("xfshort118", 0.05), ("xflong118", 0.1)] {
        let result = try read(name)
        var expected = base.patch
        try expected.apply(changes: [on: true, duration: seconds])
        #expect(result.patch.soundFingerprint == expected.soundFingerprint)
        #expect(result.sampleDigest == base.sampleDigest)
        #expect(result.sourceDigests == base.sourceDigests)
        #expect(result.patch.fields[duration]?.decoded as? Double == seconds)
        #expect(result.patch.fields[on]?.decoded as? Bool == true)
        #expect(result.patch.fields["source.a.zone.2.loop_crossfade"]?.decoded as? Bool == false)
        fingerprints.insert(result.patch.soundFingerprint)
    }
    #expect(fingerprints.count == 3)
}
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_PROJECT"] != nil))
func alchemyLoopPointsKeepTablesLinked() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_PROJECT"])
    let file = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent("looporiginal118.acp")
    var patch = try AlchemyPatch(data: Data(contentsOf: file))
    let original = patch.data
    let id = "source.a.zone.1.loop_points_seconds"
    let other = "source.a.zone.2.loop_points_seconds"
    let field = try #require(patch.fields[id])
    let points = try #require(field.decoded as? [Double])
    let limits = try #require(patch.report()["loop_end_exclusive_seconds"] as? [String: Double])
    #expect(limits[id] == 1.5)
    #expect(limits[other] == 1.5)
    let row = field.range.lowerBound
    #expect(points == [1, 1.4923076629638672])
    for bad: Any in [[1], [0, 1], [1, 1], [1.1, 1], [0.5, 1.5], [0.5, 2], [0.5, Double.nan],
                     [true, 1.25] as [Any], [0.2, 0.4, 0.7]] {
        #expect(throws: Error.self) { try patch.apply(changes: [id: bad, other: [0.5, 1.25]]) }
        #expect(patch.data == original)
    }
    for changes: [String: Any] in [
        [id: [0.5, 1.125], "source.a.granular.mode": "0"],
        [id: [0.5, 0.55], "source.a.zone.1.loop_crossfade": true]
    ] {
        #expect(throws: Error.self) { try patch.apply(changes: changes) }
        #expect(patch.data == original)
    }
    let old = patch.lines
    try patch.apply(changes: [id: [0.5, 1.125]])
    #expect(old.indices.filter { old[$0] != patch.lines[$0] } == [row, row + 3])
    #expect(patch.lines[row] == patch.lines[row + 3])
    #expect(patch.fields[other]?.decoded as? [Double] == points)
    var unlinked = patch.lines
    unlinked[row + 3] = old[row + 3]
    let sliced = try AlchemyPatch(data: Data(unlinked.joined(separator: patch.newline).utf8))
    #expect(sliced.fields[id] == nil)
    try patch.apply(changes: [id: points])
    #expect(patch.data == original)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_POINTS_PROJECT"] != nil))
func alchemyLoopPointsAfterReopening() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_POINTS_PROJECT"])
    let project = URL(fileURLWithPath: path, isDirectory: true)
    func read(_ name: String) throws -> AlchemySampleReadback.Observation {
        let file = project.deletingLastPathComponent().appendingPathComponent(name + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: file))
        return try AlchemySampleReadback.observe(patch, exportedAt: file, project: project)
    }
    let base = try read("ptbefore118")
    let key = "source.a.zone.1.loop_points_seconds"
    let on = "source.a.zone.1.loop_crossfade"
    let original = try #require(base.patch.fields[key]?.decoded as? [Double])
    try #require(base.sampleDigest != nil)
    var expected = base.patch
    for (name, enabled) in [("ptmove118", false), ("ptfade118", true)] {
        let native = try read(name)
        try expected.apply(changes: [key: [0.5, 1.125], on: enabled])
        #expect(native.patch.fields[key]?.decoded as? [Double] == [0.5, 1.125])
        #expect(native.patch.soundFingerprint == expected.soundFingerprint)
        #expect(native.sampleDigest == base.sampleDigest)
        #expect(native.sourceDigests == base.sourceDigests)
    }
    try expected.apply(changes: [key: original, on: false])
    #expect(expected.data == base.patch.data)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_TRANSITIONS"] != nil))
func alchemyLoopTransitionsAfterReopening() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_LOOP_TRANSITIONS"])
    let project = URL(fileURLWithPath: path, isDirectory: true)
    func read(_ name: String) throws -> AlchemySampleReadback.Observation {
        let url = project.deletingLastPathComponent().appendingPathComponent(name + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        return try AlchemySampleReadback.observe(patch, exportedAt: url, project: project)
    }
    let base = try read("looporiginal118")
    try #require(base.sampleDigest != nil)
    let flag = "source.a.zone.1.loop_crossfade"
    let mode = "source.a.zone.1.loop_mode"
    var expected = base.patch
    try expected.apply(changes: [flag: true])
    let changes: [(String, [String: Any])] = [
        ("t122modeback118", [mode: 2]),
        ("t122offback118", [flag: false, mode: 0])
    ]
    for (name, edit) in changes {
        try expected.apply(changes: edit)
        let actual = try read(name)
        #expect(actual.patch.soundFingerprint == expected.soundFingerprint)
        #expect(actual.sampleDigest == base.sampleDigest)
        #expect(actual.sourceDigests == base.sourceDigests)
        #expect(actual.patch.fields["source.a.zone.2.loop_mode"]?.decoded as? Int == 1)
    }
    try expected.apply(changes: [mode: 1])
    #expect(expected.data == base.patch.data)
}
#endif

extension AlchemyPatchTests {
    @Test func recheckAnExistingFadeWhenChangingLoopMode() throws {
        var rows = example().components(separatedBy: "\r\n")
        let sample = try #require(rows.firstIndex(of: "ZnFile = "))
        let enabled = try #require(rows.firstIndex(of: "SGrOn = 0"))
        let engine = try #require(rows.firstIndex(of: "SGrMode = 0"))
        rows[enabled] = "SGrOn = 1"
        rows[engine] = "SGrMode = 1"
        rows.replaceSubrange(sample...sample, with: [
            "ZnFile = /tmp/loop.wav", "ZnLoopMd = 1", "ZnLoopXE = 0", "ZnLoopXF = 0.100",
            "ZnLoKey = 0", "ZnHiKey = 127", "ZnLoVel = 0", "ZnHiVel = 127",
            "ZnWarpMk = 4 1", "0 1 1.5 2", "0 0 0 0"
        ])
        let flag = "source.a.zone.1.loop_crossfade"
        let mode = "source.a.zone.1.loop_mode"
        var patch = try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
        try patch.apply(changes: [flag: true])
        let original = patch.data
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [mode: 0, "master.pan": 0.5]) }
        #expect(patch.data == original)
        try patch.apply(changes: [mode: 2])
        #expect(patch.fields[flag]?.decoded as? Bool == true)
        try patch.apply(changes: [mode: 0, flag: false])
        #expect(patch.fields[flag]?.decoded as? Bool == false)
        #expect(patch.fields[mode]?.decoded as? Int == 0)
    }
}
