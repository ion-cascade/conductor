import Foundation
import Testing
@testable import LogicProMCP

private func fatPatch(_ name: String) throws -> AlchemyPatch {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"])
    let file = URL(fileURLWithPath: path).appendingPathComponent(name + ".acp")
    return try AlchemyPatch(data: Data(contentsOf: file))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func filterFatVersionedTypesAndIsolation() throws {
    var patch = try fatPatch("Canonical118")
    let base = patch.data
    #expect(patch.filterFatTypes.count == 14)
    for (key, types) in patch.filterFatTypes {
        #expect(types == [2])
        #expect(patch.fields[key]?.decoded as? Bool == false)
        #expect(throws: Error.self) { try patch.apply(changes: [key: true, "master.pan": 0.1]) }
        #expect(patch.data == base)
    }
    try patch.apply(changes: ["filter.1.type": 2, "filter.1.fat": true])
    let enabled = patch.data
    #expect(throws: Error.self) { try patch.apply(changes: ["filter.1.type": 4]) }
    #expect(throws: Error.self) { try patch.apply(changes: ["filter.1.fat": 1]) }
    #expect(patch.data == enabled)
    try patch.apply(changes: ["filter.1.type": 0, "filter.1.fat": false])
    #expect(patch.data == base)
    var legacy = try fatPatch("GuitarFields118")
    #expect(legacy.filterFatTypes["filter.1.fat"] == [4, 13, 21])
    #expect(legacy.fields["filter.1.fat"]?.decoded as? Bool == true)
    #expect(throws: Error.self) { try legacy.apply(changes: ["filter.1.type": 2]) }
    try legacy.apply(changes: ["filter.1.fat": false])
    #expect(legacy.fields["filter.1.fat"]?.decoded as? Bool == false)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func filterFatInventoryAndSubstitutions() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    try #require(entries.count == 456)
    var count = 0, active = 0
    let refs = ["Beyond Overdrive Lead": "GuitarFields118", "Arp Voyage": "Arp", "Coal Scuttler": "Coal"]
    var checked = 0
    for entry in entries {
        let preset = try library.read(entry)
        let lines = String(decoding: preset.data, as: UTF8.self).split(whereSeparator: { $0.isNewline }).map(String.init)
        var rows = [String: [String]]()
        for line in lines {
            guard let split = line.range(of: " = ") else { continue }
            let name = String(line[..<split.lowerBound])
            if name.hasSuffix("Ver") || name.hasSuffix("Fat") || name.hasSuffix("Type") {
                rows[name, default: []].append(String(line[split.upperBound...]))
            }
        }
        for stem in ["F1", "F2", "SF1", "SF2", "SF3"] {
            let flags = try #require(rows[stem + "Fat"])
            let versions = try #require(rows[stem + "Ver"])
            let types = try #require(rows[stem + "Type"])
            try #require(flags.count == (stem.hasPrefix("S") ? 4 : 1))
            try #require(versions.count == flags.count && types.count == flags.count)
            count += flags.count
            for i in flags.indices {
                try #require(["0", "1"].contains(flags[i]) && ["0", "1"].contains(versions[i]))
                if flags[i] == "1" {
                    let allowed = versions[i] == "1" ? ["2"] : (stem.hasPrefix("S") ? ["4", "11", "13", "21"] : ["4", "13", "21"])
                    try #require(allowed.contains(types[i]))
                    active += 1
                }
            }
        }
        guard let name = refs[entry.name] else { continue }
        let native = try fatPatch(name)
        let candidate = try AlchemyInstalledPreset(preset, home: library.home)
        try #require(candidate.matchesControls(in: native))
        for key in ["F1Fat", "F2Fat", "SF1Fat", "SF2Fat", "SF3Fat", "F1Ver", "F2Ver", "SF1Ver", "SF2Ver", "SF3Ver",
                    "DelF1Fat", "DelF2Fat"] {
            var altered = native.lines
            let index = try #require(altered.lastIndex { $0.hasPrefix(key + " = ") })
            let suffix = key.hasPrefix("Del") ? ".000" : ""
            let bit = altered[index].hasSuffix("1" + suffix) ? "0" : "1"
            altered[index] = key + " = " + bit + suffix
            let patch = try AlchemyPatch(data: Data(altered.joined(separator: native.newline).utf8))
            #expect(!candidate.matchesControls(in: patch))
            checked += 1
        }
    }
    #expect(count == 6384 && active == 104 && checked == 36)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FAT_EXPORT"] != nil))
func filterFatReopenedControls() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FAT_EXPORT"])
    let native = try AlchemyPatch(data: Data(contentsOf: URL(fileURLWithPath: path)))
    var base = try fatPatch("Canonical118")
    try base.apply(changes: [
        "source.a.oscillator.phase": 0, "filter.1.type": 2, "filter.1.cutoff": 0.61,
        "filter.1.resonance": 0.54, "source.a.filter.1.enabled": true, "source.a.filter.1.type": 2,
        "source.a.filter.1.cutoff": 0.68, "source.a.filter.1.resonance": 0.39
    ])
    let main = "filter.1.fat", source = "source.a.filter.1.fat"
    var ordered = base
    try ordered.apply(changes: [main: true])
    try ordered.apply(changes: [source: true])
    #expect(ordered.soundFingerprint == native.soundFingerprint)
    #expect(native.fields[main]?.decoded as? Bool == true)
    #expect(native.fields[source]?.decoded as? Bool == true)
    var together = base
    try together.apply(changes: [source: true, main: true])
    #expect(together.data == ordered.data)
    try together.apply(changes: [source: false, main: false])
    #expect(together.data == base.data)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func filterFatSlotIsolation() throws {
    let base = try fatPatch("Canonical118")
    var rows = base.lines
    for i in rows.indices where rows[i].range(of: #"^S?F[123]Ver = 1$"#, options: .regularExpression) != nil {
        rows[i] = String(rows[i].dropLast()) + "0"
    }
    let legacy = try AlchemyPatch(data: Data(rows.joined(separator: base.newline).utf8))
    for original in [base, legacy] {
        try #require(original.filterFatTypes.count == 14)
        for (id, allowed) in original.filterFatTypes {
            let prefix = String(id.dropLast(3))
            var setup: [String: Any] = [prefix + "enabled": true]
            if id.hasPrefix("source.") { setup[String(id.prefix(9)) + "enabled"] = true }
            for type in allowed {
                var patch = original
                setup[prefix + "type"] = type
                try patch.apply(changes: setup)
                let before = patch.data
                try patch.apply(changes: [id: true])
                let copy = try AlchemyPatch(data: patch.data)
                for key in original.filterFatTypes.keys {
                    #expect(copy.fields[key]?.decoded as? Bool == (key == id))
                }
                #expect(throws: Error.self) { try patch.apply(changes: [prefix + "type": 0]) }
                #expect(patch.data == copy.data)
                try patch.apply(changes: [id: false])
                #expect(patch.data == before)
            }
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FAT_LEGACY"] != nil))
func filterFatLegacyRecall() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FAT_LEGACY"])
    let native = try AlchemyPatch(data: Data(contentsOf: URL(fileURLWithPath: path)))
    var rows = try fatPatch("fatboth118").lines
    for key in ["F1", "SF1"] {
        for (suffix, value) in [("Ver", "0"), ("Type", "4"), ("Fat", "0")] {
            let prefix = key + suffix + " = "
            let i = try #require(rows.firstIndex { $0.hasPrefix(prefix) })
            rows[i] = prefix + value
        }
    }
    var expected = try AlchemyPatch(data: Data(rows.joined(separator: native.newline).utf8))
    try expected.apply(changes: ["filter.1.fat": true, "source.a.filter.1.fat": true])
    #expect(expected.soundFingerprint == native.soundFingerprint)
}
