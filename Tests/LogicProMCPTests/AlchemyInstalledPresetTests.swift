#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

@Test func installedAlchemySoundPinsBelongToKnownRevisions() {
    let pins = AlchemyInstalledPreset.measuredSounds
    #expect(pins.count == 136)
    #expect(Set(pins.keys).isSubset(of: Set(AlchemyInstalledRevisions.byLocation.values)))
    #expect(Set(pins.values).count == pins.count)
    #expect(pins.values.allSatisfy { $0.count == 64 && $0.allSatisfy(\.isHexDigit) })
}

@Test func alchemyLegacySlotsRequireOneOrderedMapInTheFirstRack() throws {
    let header = ["<effects>", "EffectRack = 0", "EffectSlot = 3", "EffectType = 12",
                  "EffectRack = 1", "EffectSlot = 1", "EffectType = 18"]
    var rows = (1...22).map { "LegacyMap" + String($0) + " = -1" }
    rows[18] = "LegacyMap19 = 3"
    let parse = AlchemyInstalledPreset.legacyEffectSlots
    let slots = try #require(parse(header + rows))
    #expect(slots.count == 22)
    #expect(slots[18] == 3)
    #expect(parse(header + rows.dropLast()) == nil)
    #expect(parse(header + rows + [rows[0]]) == nil)
    #expect(parse(header + ["<source>"] + rows) == nil)
    #expect(parse(header + rows + ["<effects>"]) == nil)
    for replacement in ["LegacyMap19 = 1", "LegacyMap19 = -2", "LegacyMap19 = 03", "LegacyMap18 = 3"] {
        var changed = rows
        changed[18] = replacement
        #expect(parse(header + changed) == nil)
    }
    rows.swapAt(0, 1)
    #expect(parse(header + rows) == nil)
}

private let references = ["Arp Voyage": "Arp", "Another Time-Lapse": "Another", "Coal Scuttler": "Coal"]

/// The control comparison must catch changes even without a measured sound.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func installedAlchemyFingerprintRejectsChangedCutoff() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"])
    try verifyCutoffRejection(path: path, presets: references)
}

/// Variable bounces do not excuse a changed patch. Use separate native
/// exports so the original three-reference fixture set still works alone.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VARIABLE"] != nil))
func installedAlchemyVariableSoundsRejectChangedCutoff() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VARIABLE"])
    try verifyCutoffRejection(path: path, presets: [
        "Random Phrase": "phrase118", "Mud Flats": "wetmud118",
        "Tools Of Construction": "toolsok118", "Kaleidoscope Skies": "skies118",
        "Mystic Stringed Pluck": "stringed118"
    ])
}

private func verifyCutoffRejection(path: String, presets: [String: String]) throws {
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let installed = try library.catalog().filter { $0.origin == "factory" }
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    for (name, leaf) in presets {
        let entries = installed.filter { $0.name == name }
        try #require(entries.count == 1)
        let candidate = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        var patch = try AlchemyPatch(data: Data(contentsOf: url))
        let original = try AlchemySampleReadback.observe(patch, exportedAt: url)
        try #require(candidate.matches(original))
        let cutoff = try #require(patch.fields["filter.1.cutoff"]?.decoded as? Double)
        if name == "Random Phrase" {
            // The filter is disabled. Keep the public edit refusal and
            // simulate an altered native file with the filter still off.
            try #require(patch.lines.contains("F1On = 0"))
            #expect(throws: Error.self) { try patch.apply(changes: ["filter.1.cutoff": 0.25]) }
            var lines = original.patch.lines
            let row = try #require(lines.firstIndex(of: "F1Cut = 1.0000"))
            lines[row] = "F1Cut = 0.2500"
            patch = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
        } else {
            try patch.apply(changes: ["filter.1.cutoff": cutoff < 0.5 ? 0.75 : 0.25])
        }
        try #require(patch.soundFingerprint != original.patch.soundFingerprint)
        let copy = scratch.appendingPathComponent(leaf + ".acp")
        try patch.data.write(to: copy, options: .withoutOverwriting)
        let changed = try AlchemySampleReadback.observe(patch, exportedAt: copy)
        try #require(!candidate.matchesControls(in: changed.patch))
        try #require(original.sourceDigests == changed.sourceDigests)
        try #require(original.patch.samplePaths == changed.patch.samplePaths)
        try #require(!candidate.matches(changed))

        // Exercise the full fingerprint independently of the controls.
        // The global arp level is outside the factory step comparison.
        var other = original.patch
        let level = try #require(other.fields["arp.level"]?.decoded as? Double)
        try other.apply(changes: ["arp.level": level < 0.5 ? 0.75 : 0.25])
        let alternate = scratch.appendingPathComponent(leaf + "-arp.acp")
        try other.data.write(to: alternate, options: .withoutOverwriting)
        let observed = try AlchemySampleReadback.observe(other, exportedAt: alternate)
        try #require(candidate.matchesControls(in: observed.patch))
        try #require(original.sourceDigests == observed.sourceDigests)
        try #require(original.patch.samplePaths == observed.patch.samplePaths)
        try #require(!candidate.matches(observed))
    }
}

/// An independently exported v163 preset. The raw value must not be
/// accepted as a second valid result once Logic has migrated it.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GUITAR"] != nil))
func installedAlchemyGuitarMigration() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GUITAR"])
    let url = URL(fileURLWithPath: path)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Beyond Overdrive Lead" }
    try #require(entries.count == 1)
    let selected = try library.read(entries[0])
    let candidate = try AlchemyInstalledPreset(selected, home: library.home)
    try #require(candidate.identity["F2Res"] == ["1.0000"])
    var patch = try AlchemyPatch(data: Data(contentsOf: url))
    let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
    try #require(candidate.matches(native))
    for value in [0.0, 0.5] {
        try patch.apply(changes: ["filter.2.resonance": value])
        try #require(!candidate.matchesControls(in: patch))
        let altered = try AlchemySampleReadback.observe(patch, exportedAt: nil)
        try #require(!candidate.matches(altered))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func installedAlchemyPlaybackMap() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let installed = try library.catalog().filter { $0.origin == "factory" }
    var alteredMaps = 0
    for (name, leaf) in references {
        let entries = installed.filter { $0.name == name }
        try #require(entries.count == 1)
        let candidate = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        let original = try AlchemyPatch(data: Data(contentsOf: url))
        try #require(candidate.matchesControls(in: original))
        // Exercise a later zone, keeping even the empty file rows
        // unchanged. Compare before the full fingerprint check.
        let mapKeys = AlchemyFactoryMap.group + AlchemyFactoryMap.zone.dropFirst()
        let baseline = try #require(AlchemyFactoryMap(original.lines, installed: false))
        for key in mapKeys {
            var lines = original.lines
            let rows = lines.indices.filter { lines[$0].hasPrefix(key + " = ") }
            try #require(rows.count >= 2)
            let row = rows[1]
            let value = String(lines[row].dropFirst(key.count + 3))
            let changed: String
            if key == "GpName" { changed = value + " alternate" }
            else if value.contains(".") { changed = value == "0.250" ? "0.500" : "0.250" }
            else { changed = value == "0" ? "1" : "0" }
            lines[row] = key + " = " + changed
            let altered = try #require(AlchemyFactoryMap(lines, installed: false))
            try #require(altered != baseline)
            let patch = try AlchemyPatch(data: Data(lines.joined(separator: original.newline).utf8))
            try #require(patch.samplePaths == original.samplePaths)
            try #require(!candidate.matchesControls(in: patch))
            alteredMaps += 1
        }
    }
    #expect(alteredMaps == 26 * references.count)
    print("Alchemy altered playback settings", alteredMaps)
}

/// Opt-in host audit. Save each reference through Logic's Save A Copy As in
/// an isolated fixture directory. No factory settings are checked into Git.
/// This checks substitutions against those exports, not 458 native loads.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func installedAlchemySelectionAndIndependentReadback() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let refs = references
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
    var alteredControls = 0
    var alteredMaps = 0
    var assigned = 0
    var differentType = 0
    let masterKeys = ["PerSrcVc", "PlayMode", "NmVoices", "Priority", "PortMode", "Porto",
                      "PbUp", "PbDown", "PbDownLk", "NmViPho3", "NmViPho4", "NmViPad1", "NmViPad2"]
    let sourceKeys = (1...4).flatMap { n in
        ["PlayMd", "NmVoc", "Priori", "PortMd", "Porta", "PbUp", "PbDown", "PbDLk"].map { "S\(n)" + $0 }
    }
    let routingKeys = ["F1EfxRot", "F2EfxRot", "EfxMastA", "EfxMastB", "EfxMastC", "EfxMastD"]
    let voiceKeys = masterKeys + sourceKeys
    try #require(Set(voiceKeys).count == 45)
    for entry in installed.sorted(by: { (refs[$0.name] == nil ? 1 : 0) < (refs[$1.name] == nil ? 1 : 0) }) {
        let selected = try library.read(entry)
        let candidate = try AlchemyInstalledPreset(selected, home: library.home)
        let lines = String(decoding: selected.data, as: UTF8.self)
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let map = try #require(AlchemyInstalledPreset.legacyEffectSlots(lines))
        for (type, slot) in map.enumerated() where slot >= 0 {
            assigned += 1
            let record = ["EffectRack = 0", "EffectSlot = " + String(slot), "EffectType = " + String(type)]
            if !lines.indices.contains(where: { lines[$0] == record[0] && lines[$0...].starts(with: record) }) {
                differentType += 1
            }
        }
        try #require(seen.insert(candidate.identity).inserted)
        for key in ["F1Cut", "F2Cut", "SF1Cut", "SF2Cut", "SF3Cut"] {
            try #require(candidate.identity[key]?.count == (key.hasPrefix("S") ? 4 : 1))
        }
        try #require((voiceKeys + routingKeys).allSatisfy { candidate.identity[$0]?.count == 1 })
        for (name, observed) in exports {
            if candidate.matches(observed) {
                try #require(name == selected.name)
                try #require(matched.insert(name).inserted)
                // Check controls independently of the pinned fingerprints.
                // Change exactly one complete row so F1On cannot hit SF1On
                // and only one source or rack is modified per test.
                let original = observed.patch
                try #require(candidate.matchesControls(in: original))
                for number in 1...22 {
                    let prefix = "LegacyMap" + String(number) + " = "
                    var changed = original.lines
                    let index = try #require(changed.firstIndex { $0.hasPrefix(prefix) })
                    changed[index] = prefix + (changed[index] == prefix + "-1" ? "0" : "-1")
                    let patch = try AlchemyPatch(data: Data(changed.joined(separator: original.newline).utf8))
                    try #require(!candidate.matchesControls(in: patch), "Accepted altered legacy effect map")
                    alteredMaps += 1
                }
                for key in ["Pan", "F1On", "SF1On", "Slt1On", "SGrMode", "ArpSync",
                            "MorLock", "AhdSync", "LfoBiPol", "TuneFine"] + voiceKeys + routingKeys {
                    var lines = original.lines
                    let row = try #require(lines.firstIndex { $0.hasPrefix(key + " = ") })
                    let value = String(lines[row].dropFirst(key.count + 3))
                    if key.hasSuffix("PbUp") || key.hasSuffix("PbDown") {
                        let bend = try #require(Int(value))
                        let magnitude = abs(bend) == 5 ? 12 : 5
                        lines[row] = key + " = " + String(bend < 0 ? -magnitude : magnitude)
                    } else if key == "Porto" || key.hasSuffix("Porta") {
                        try #require(value.hasPrefix("0.0000"))
                        lines[row] = key + " = 0.2500" + value.dropFirst(6)
                    } else if key.contains("NmV") {
                        lines[row] = key + " = " + (value == "8" ? "4" : "8")
                    } else if key.hasPrefix("EfxMast") {
                        try #require(value == "1.0000")
                        lines[row] = key + " = 0.7500"
                    } else if key == "Pan" || key == "TuneFine" {
                        try #require(value == "0.5000")
                        lines[row] = key + " = 0.4000"
                    } else {
                        try #require(value == "1" || value == "0")
                        lines[row] = key + " = " + (value == "1" ? "0" : "1")
                    }
                    let patch = try AlchemyPatch(data: Data(lines.joined(separator: original.newline).utf8))
                    try #require(!candidate.matchesControls(in: patch))
                    alteredControls += 1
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
    #expect(assigned == 1469)
    #expect(differentType == 40)
    #expect(alteredMaps == 22 * refs.count)
    #expect(alteredControls == 61 * refs.count)
    #expect(matched == Set(refs.keys))
    #expect(refused == (installed.count - 1) * refs.count)
    print("Alchemy installed revisions", seen.count, "matched native references", matched.count,
          "rejected substitutions", refused, "altered controls", alteredControls)
}
#endif
