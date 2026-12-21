import Foundation
import Testing
@testable import LogicProMCP

private let delayFixtures = "CONDUCTOR_ALCHEMY_DELAY"
private let delayPrefix = "effects.1.1.type_1."

private func delayPatch(_ name: String) throws -> AlchemyPatch {
    let folder = try #require(ProcessInfo.processInfo.environment[delayFixtures])
    let url = URL(fileURLWithPath: folder).appendingPathComponent(name + ".acp")
    return try AlchemyPatch(data: Data(contentsOf: url))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment[delayFixtures] != nil))
func delaySetupSeparatesBundledAndFactoryFilterTables() throws {
    let empty = try delayPatch("Canonical118")
    let presets = AlchemyPatch.Part.effects.filter { $0.hasPrefix("Delay/") }
    try #require(presets.count == 5)
    var first = Set<Int>()
    let prefix = delayPrefix
    for preset in presets {
        let insert: [String: Any] = ["rack": 1, "slot": 1, "preset": preset]
        var patch = try empty.addingPart("insert_effect", value: insert)
        let type = try #require(patch.fields[prefix + "DelF1Typ"]?.decoded as? Int)
        first.insert(type)
        #expect(patch.fields[prefix + "DelF2Typ"]?.decoded as? Int == 0)
        let original = patch.data
        for key in ["DelF1Typ", "DelF2Typ"] {
            #expect(throws: Error.self) { try patch.apply(changes: [prefix + key: 4]) }
            #expect(patch.data == original)
        }
        #expect(patch.fields[prefix + "DelF1Ver"] == nil)
        #expect(patch.fields[prefix + "DelF2Fat"] == nil)
    }
    #expect(first == [0, 1, 11, 12, 14])
    var factory = try delayPatch("toolstest118")
    let original = factory.data
    #expect(throws: Error.self) { try factory.apply(changes: [prefix + "DelF1Typ": 12]) }
    #expect(factory.data == original)
    try factory.apply(changes: [prefix + "DelF1Typ": 21, prefix + "DelF2Typ": 4])
    try factory.apply(changes: [prefix + "DelF1Typ": 4, prefix + "DelF2Typ": 21])
    #expect(factory.data == original)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment[delayFixtures] != nil))
func delaySetupMatchesReopenedSlapback() throws {
    var patch = try delayPatch("Canonical118")
    let insert: [String: Any] = ["rack": 1, "slot": 1, "preset": "Delay/Slapback.dly"]
    try patch.apply(changes: ["insert_effect": insert, "source.a.oscillator.phase": 0])
    let original = patch.soundFingerprint
    let edited = try delayPatch("delaychange118")
    let p = delayPrefix
    try patch.apply(changes: [p + "DelSync": false, p + "DelMono": true,
                              p + "DelF1On": false, p + "DelF2On": true, p + "DelF1Typ": 12])
    #expect(original != edited.soundFingerprint)
    #expect(patch.soundFingerprint == edited.soundFingerprint)
    try patch.apply(changes: [p + "DelSync": true, p + "DelMono": false,
                              p + "DelF1On": true, p + "DelF2On": false, p + "DelF1Typ": 0])
    #expect(patch.soundFingerprint == original)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_DELAY_FILTER"] != nil))
func delaySetupSecondFilterPreservesOtherRacks() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_DELAY_FILTER"])
    let folder = URL(fileURLWithPath: path)
    func read(_ file: String) throws -> AlchemyPatch {
        try AlchemyPatch(data: Data(contentsOf: folder.appendingPathComponent(file + ".acp")))
    }
    let original = try read("delaylegacy118")
    let edited = try read("delaysecond118")
    let key = "effects.1.4.type_1.DelF2Typ"
    try #require(original.fields[key]?.decoded as? Int == 21)
    try #require(edited.fields[key]?.decoded as? Int == 4)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Dimension Vortex" }
    try #require(entries.count == 1)
    let installed = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
    let before = try AlchemySampleReadback.observe(original, exportedAt: folder.appendingPathComponent("delaylegacy118.acp"))
    let after = try AlchemySampleReadback.observe(edited, exportedAt: folder.appendingPathComponent("delaysecond118.acp"))
    try #require(installed.matches(before))
    #expect(!installed.matches(after))
    #expect(!installed.matchesControls(in: edited))
    // A complete fingerprint is available for this preset. Exercise the
    // independent comparison used for unmeasured revisions as well.
    for key in ["DelF1On", "DelF2On", "DelSync", "DelMono", "DelF1Typ", "DelF2Typ", "DelF1Ver", "DelF2Ver"] {
        var lines = original.lines
        let index = try #require(lines.firstIndex { $0.hasPrefix(key + " = ") })
        let replacement = key.hasSuffix("Typ") ? "4" : (lines[index].hasSuffix("1.000") ? "0.000" : "1.000")
        lines[index] = key + " = " + replacement
        let changed = try AlchemyPatch(data: Data(lines.joined(separator: original.newline).utf8))
        #expect(!installed.matchesControls(in: changed), "Changed delay field: \(key)")
    }
    #expect(before.sourceDigests == after.sourceDigests)
    var expected = original
    try expected.apply(changes: [key: 4])
    #expect(expected.soundFingerprint == edited.soundFingerprint)
    try expected.apply(changes: [key: 21])
    #expect(expected.data == original.data)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment[delayFixtures] != nil))
func delaySetupInstalledInventory() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    try #require(entries.count == 456)
    var presets = 0, instances = 0, reverbs = 0
    for entry in entries {
        let data = try library.read(entry).data
        let lines = String(decoding: data, as: UTF8.self)
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let count = lines.filter { $0.hasPrefix("DelSync = ") }.count
        let acousticCount = lines.filter { $0 == "EffectType = 11" }.count
        guard count > 0 || acousticCount > 0 else { continue }
        let sections = try AlchemyPatch.indexedSections(lines)
        let section = try #require(sections.first { $0.kind == "effects" })
        var fields = [String: AlchemyPatch.Field]()
        try AlchemyPatch.bindEffects(lines, section, into: &fields)
        for key in ["DelF1On", "DelF2On", "DelSync", "DelMono", "DelF1Typ", "DelF2Typ"] {
            let values = fields.filter { $0.key.hasSuffix(".type_1." + key) }
            try #require(values.count == count, "Delay setup in \(entry.name), \(key)")
            for (id, field) in values {
                let encoded = try field.kind.encode(field.decoded, id: id)
                #expect(encoded == field.text)
            }
        }
        for key in ["AcoQual", "AcoVar", "AcoSize"] {
            let values = fields.filter { $0.key.hasSuffix(".type_11." + key) }
            try #require(values.count == acousticCount, "Acoustic setup in \(entry.name), \(key)")
            for (id, field) in values {
                let encoded = try field.kind.encode(field.decoded, id: id)
                #expect(encoded == field.text)
            }
        }
        reverbs += acousticCount
        instances += count
        if count > 0 { presets += 1 }
    }
    #expect(presets == 327)
    #expect(instances == 329)
    #expect(reverbs == 351)
}
