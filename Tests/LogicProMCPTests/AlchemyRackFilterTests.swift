import Foundation
import Testing
@testable import LogicProMCP

extension AlchemyPatchTests {
    @Test(arguments: [
        ("z_Legacy/Synth", "Amphibian", "0.0000", "1.0000"),
        ("z_Legacy/Keyboard", "Aquatic Mallets", "0.6700", "0.6650"),
        ("z_Legacy/Brass", "Byzantium Reeds", "0.6350", "0.6825"),
        ("z_Legacy/Mallets", "Chiming Bells", "0.0000", "1.0000"),
        ("z_Legacy/Soundscapes", "Distant Battle Horn", "0.0000", "1.0000"),
        ("z_Legacy/Bass", "Hydro Sub", "0.9950", "0.5025"),
        ("z_Legacy/Bass", "Hypnotizing Lead", "0.0000", "1.0000"),
        ("z_Legacy/Keyboard", "Ice Water Keys", "0.2800", "0.8600"),
        ("z_Legacy/Rhythmic", "Impact Atmosphere", "0.9350", "0.5325"),
        ("z_Legacy/Mallets", "Mallet Sticks", "0.0000", "1.0000"),
        ("z_Legacy/Keyboard", "Moon Water Keys", "0.5200", "0.7400"),
        ("z_Legacy/Drums", "Quicksilver Multi SFX", "0.9800", "0.5100"),
        ("z_Legacy/Bass", "Rainy Tape Bass", "0.0000", "1.0000"),
        ("z_Legacy/Brass", "Short Vox Brass", "1.0000", "0.5000"),
        ("z_Legacy/Guitars", "Struck Metal Drum", "0.5850", "0.7075"),
        ("z_Legacy/Rhythmic", "Thumping Loop", "0.0000", "1.0000"),
        ("z_Legacy/Brass", "Trumpet Fusion", "0.0000", "1.0000"),
        ("z_Legacy/Rhythmic", "War Of The Drums", "0.9350", "0.5325"),
        ("z_Legacy/Bass", "Water Creature Bass", "0.9800", "0.5100"),
        ("z_Legacy/Soundscapes", "Let Her Go", "1.0000 0.0000 1", "0.5000 0.0000 1"),
        ("z_Legacy/Vocals", "Celtic Fairy", "1.0000 0.0000 1", "0.5000 0.0000 1"),
        ("z_Legacy/Vocals", "Slavic Lands", "1.0000 0.0000 1", "0.5000 0.0000 1"),
        ("z_Legacy/Pad", "Abstracted Possibilities", "0.9350", "0.5325"),
        ("z_Legacy/Pad", "Retrotronics", "0.0000", "1.0000"),
        ("z_Legacy/Rhythmic", "Impact Suspense", "0.9350", "0.5325"),
        ("z_Legacy/Rhythmic", "Suspense", "0.9350", "0.5325"),
    ])
    func rackResonanceMigrationRequiresTheOriginalSlot(
        category: String, name: String, before: String, after: String
    ) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(origin: "factory", category: category, name: name))
        let original = ["FilType": ["36"], "FilVer": ["0.000"], "FilFat": ["0.000"],
                        "FilRes": [before], "SF1Res": [before], "F1Res": [before]]
        var expected = original
        expected["FilRes"] = [after]
        var controls = original
        try AlchemyInstalledPreset.migrateRackResonance(in: &controls, revision: revision)
        #expect(controls == expected)
        var unknown = original
        try AlchemyInstalledPreset.migrateRackResonance(in: &unknown, revision: String(repeating: "0", count: 64))
        #expect(unknown == original)
        for (key, values) in [("FilType", ["35"]), ("FilType", ["36", "36"]),
                              ("FilVer", ["1.000"]), ("FilFat", ["1.000"]),
                              ("FilRes", [after]), ("FilRes", [before + " 0.0000 1"])] {
            var changed = original
            changed[key] = values
            let previous = changed
            #expect(throws: AlchemyLibrary.Failure.self) {
                try AlchemyInstalledPreset.migrateRackResonance(in: &changed, revision: revision)
            }
            #expect(changed == previous)
        }
    }

    @Test func rackFilterSetupIsSlotAndVersionSpecific() throws {
        var rows = ["<effects>"] + Array(repeating: "Slt2On = 1", count: 5)
        rows += ["NumEffects = 2"]
        for rack in [0, 2] {
            rows += ["EffectRack = \(rack)", "EffectSlot = 1", "EffectType = 5", "ExtraData = n/a",
                     "AutomatableParams = 4", "NonAutomatableParams = 3", "FilCut = 0.5000",
                     "FilRes = 0.2000", "FilDrive = 0.0000", "FilMix = 1.0000",
                     "FilType = 4", rack == 0 ? "FilVer = 0.000" : "FilVer = 1.000", "FilFat = 0.000"]
        }
        rows += ["LegacyMap1 = -1", ""]
        let input = example() + rows.joined(separator: "\r\n")
        let original = Data(input.utf8)
        var patch = try AlchemyPatch(data: original)
        let id = "effects.1.2.type_5."
        let other = "effects.3.2.type_5."
        let settings = try #require(patch.report()["rack_filter_settings"] as? [String: [String: String]])
        #expect(settings == [
            "effects.1.2.type_5": ["FilType": "4", "FilVer": "0.000", "FilFat": "0.000"],
            "effects.3.2.type_5": ["FilType": "4", "FilVer": "1.000", "FilFat": "0.000"],
        ])
        for (key, replacement) in [
            ("AutomatableParams = 4", "AutomatableParams = 7"),
            ("NonAutomatableParams = 3", "NonAutomatableParams = 0"),
            ("ExtraData = n/a", "ExtraData = unknown"),
        ] {
            let invalid = input.replacingOccurrences(of: key, with: replacement)
            #expect(throws: AlchemyPatch.Failure.unsupportedLayout("rack_filter")) {
                try AlchemyPatch(data: Data(invalid.utf8))
            }
        }
        #expect(patch.fields[other + "FilCut"]?.decoded as? Double == 0.5)
        #expect(patch.fields[id + "FilType"]?.modulatable == false)
        #expect(patch.fields[id + "FilFat"] == nil)
        for key in [other + "FilType", other + "FilFat", id + "FilVer"] {
            #expect(patch.fields[key] == nil)
        }
        for (key, invalid) in [(id + "FilType", 99 as Any), (id + "FilFat", true),
                               (id + "FilVer", true), (other + "FilType", 21)] {
            #expect(throws: Error.self) { try patch.apply(changes: [key: invalid, id + "FilRes": 0.9]) }
            #expect(patch.data == original)
        }
        try patch.apply(changes: [id + "FilType": 21])
        var edited = try AlchemyPatch(data: patch.data)
        #expect(edited.fields[id + "FilType"]?.decoded as? Int == 21)
        #expect(edited.fields[id + "FilFat"] == nil)
        try edited.apply(changes: [id + "FilType": 4])
        #expect(edited.data == original)
        for type in [0, 1, 10, 12, 13, 15, 17, 28, 29, 33, 34, 36] {
            try edited.apply(changes: [id + "FilType": type])
            var reloaded = try AlchemyPatch(data: edited.data)
            #expect(reloaded.fields[id + "FilType"]?.decoded as? Int == type)
            #expect(reloaded.fields[other + "FilType"] == nil)
            #expect(reloaded.rackFilterSettings["effects.1.2.type_5"]?["FilType"] == String(type))
            #expect(reloaded.rackFilterSettings["effects.3.2.type_5"] == settings["effects.3.2.type_5"])
            #expect(reloaded.lines.filter { $0.hasPrefix("FilType = ") } == ["FilType = \(type)", "FilType = 4"])
            try reloaded.apply(changes: [id + "FilType": 4])
            #expect(reloaded.data == original)
            edited = reloaded
        }
        let unknown = input.replacingOccurrences(of: "FilType = 4", with: "FilType = 99")
        let preserved = try AlchemyPatch(data: Data(unknown.utf8))
        #expect(preserved.rackFilterSettings["effects.1.2.type_5"]?["FilType"] == "99")
        #expect(preserved.fields[id + "FilType"] == nil)
        #expect(preserved.fields[id + "FilFat"] == nil)
        #expect(preserved.data == Data(unknown.utf8))
        let active = input.replacingOccurrences(of: "FilFat = 0.000", with: "FilFat = 1.000")
        var enabled = try AlchemyPatch(data: Data(active.utf8))
        try enabled.apply(changes: [id + "FilType": 21])
        try enabled.apply(changes: [id + "FilType": 4])
        #expect(enabled.data == Data(active.utf8))
        let malformed = input.replacingOccurrences(of: "FilFat = 0.000", with: "FilFat = 0.500")
        let unreadable = try AlchemyPatch(data: Data(malformed.utf8))
        #expect(unreadable.rackFilterSettings.isEmpty)
        #expect(unreadable.fields[id + "FilType"] == nil)
        for replacement in ["", "FilFat = 0.000\r\n  Type = 6",
                            "FilFat = 0.000\r\nFilType = 4"] {
            let invalid = input.replacingOccurrences(of: "FilFat = 0.000", with: replacement)
            #expect(throws: Error.self) { try AlchemyPatch(data: Data(invalid.utf8)) }
        }
    }
}

#if DEBUG
struct AlchemyRackFilterTestsForCopies {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
    func installedRackFilterSettingsMatchTheirOwnSlots() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin == "factory" }
        try #require(entries.count == 456)
        var versions = [String: Int]()
        for entry in entries {
            let file = try library.read(entry)
            let lines = String(decoding: file.data, as: UTF8.self).split(
                omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }
            ).map(String.init)
            let sections = try AlchemyPatch.indexedSections(lines)
            let section = try #require(sections.first { $0.kind == "effects" })
            let types = section.fields["EffectType"] ?? []
            let filters = types.filter { lines[$0] == "EffectType = 5" }
            guard !filters.isEmpty else { continue }
            var fields = [String: AlchemyPatch.Field]()
            let report = try AlchemyPatch.bindEffects(lines, section, into: &fields).filters
            try #require(report.count == filters.count)
            for index in filters {
                try #require(index >= section.range.lowerBound + 2)
                let rack = try #require(Int(lines[index - 2].dropFirst("EffectRack = ".count)))
                let slot = try #require(Int(lines[index - 1].dropFirst("EffectSlot = ".count)))
                let id = "effects.\(rack + 1).\(slot + 1).type_5"
                let saved = try #require(report[id])
                let block = lines[(index + 1)..<section.range.upperBound].prefix { !$0.hasPrefix("EffectRack = ") }
                for key in ["FilType", "FilVer", "FilFat"] {
                    let value = try #require(saved[key])
                    #expect(block.filter { $0.hasPrefix(key + " = ") } == [key + " = " + value])
                }
                let version = try #require(saved["FilVer"])
                versions[version, default: 0] += 1
                #expect(fields[id + ".FilVer"] == nil)
                #expect(fields[id + ".FilFat"] == nil)
                #expect((fields[id + ".FilType"] != nil) == (version == "0.000"))
            }
        }
        #expect(versions == ["0.000": 91, "1.000": 5])
    }

    /// Reparse both native exports. Each edit must change one line in
    /// the expected slot, then round trip to the exact original bytes.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"] != nil))
    func rackFilterFactorySlots() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"])
        let root = URL(fileURLWithPath: path, isDirectory: true)
        let library = AlchemyLibrary()
        let entries = try library.catalog()
        let cases: [(String, Int, Int, Bool)] = [
            ("British Overdrive", 4, 0, true),
            ("Endless Optimism", 2, 0, false),
            ("Monet's Garden", 1, 10, true),
            ("Water Gear", 2, 12, true),
            ("Glowing Synth Lead", 2, 13, true),
            ("Alien Swarm", 2, 15, true),
            ("Mountain Reeds", 2, 33, true),
            ("Cold Sweat", 2, 0, false),
            ("Deep Space Drone", 4, 17, false),
            ("Wow Bass", 4, 28, true),
            ("Jazz Club Trumpet", 1, 28, true),
            ("Transformed Guitar", 3, 28, true),
            ("Raining Electric Piano", 4, 28, true),
            ("Lonely Beacon", 2, 28, true),
            ("Plastic Pizzicato", 1, 28, true),
            ("Distorted Tremolo", 3, 29, true),
            ("Strings Of Distant Lands", 1, 29, true),
            ("Breath of Inspiration", 1, 29, true),
            ("Water Reflects Light", 3, 34, true),
            ("Gliding Synth Lead", 4, 34, true),
            ("Hydro Sub", 2, 36, true),
            ("Hypnotizing Lead", 1, 36, true),
            ("Rainy Tape Bass", 4, 36, true),
            ("Water Creature Bass", 4, 36, true),
            ("Byzantium Reeds", 2, 36, true),
            ("Short Vox Brass", 4, 36, true),
            ("Trumpet Fusion", 2, 36, true),
            ("Struck Metal Drum", 3, 36, true),
            ("Ice Water Keys", 2, 36, true),
            ("Moon Water Keys", 1, 36, true),
            ("Mallet Sticks", 1, 36, true),
            ("Thumping Loop", 1, 36, true),
            ("Distant Battle Horn", 2, 36, true),
        ]
        for (name, slot, type, editable) in cases {
            let matches = entries.filter { $0.origin == "factory" && $0.name == name }
            try #require(matches.count == 1)
            let entry = matches[0]
            let installed = try AlchemyInstalledPreset(library.read(entry), home: library.home)
            let revision = try #require(AlchemyInstalledRevisions.digest(
                origin: entry.origin, category: entry.category, name: name))
            let fingerprint = try #require(AlchemyInstalledPreset.measuredSounds[revision])
            let key = "effects.1.\(slot).type_5.FilType"
            let stem = "m2x" + String(revision.prefix(12))
            for suffix in ["118.acp", "back118.acp"] {
                let bytes = try Data(contentsOf: root.appendingPathComponent(stem + suffix))
                var patch = try AlchemyPatch(data: bytes)
                try #require(patch.soundFingerprint == fingerprint)
                try #require(installed.matchesControls(in: patch))
                if suffix == "118.acp" && ["Cold Sweat", "Ice Water Keys"].contains(name) {
                    // Keep the pinned sound out of this check. Each individual
                    // row must also affect the independent control comparison.
                    for field in ["FilType", "FilVer", "FilFat", "FilMix", "FilRes", "FilCut", "FilDrive"] {
                        var rows = patch.lines
                        let i = try #require(rows.firstIndex { $0.hasPrefix(field + " = ") })
                        let value: String
                        switch field {
                        case "FilType": value = "21"
                        case "FilVer", "FilFat": value = rows[i].hasSuffix("0.000") ? "1.000" : "0.000"
                        default:
                            var parts = rows[i].split(separator: " ").map(String.init)
                            parts[2] = parts[2] == "0.2500" ? "0.7500" : "0.2500"
                            value = parts.dropFirst(2).joined(separator: " ")
                        }
                        rows[i] = field + " = " + value
                        let changed = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                        #expect(!installed.matchesControls(in: changed), "Replaced rack filter field: \(field)")
                    }
                }
                let indices = patch.lines.indices.filter { patch.lines[$0].hasPrefix("FilType = ") }
                try #require(indices.count == 1)
                let index = indices[0]
                try #require(patch.lines[index] == "FilType = \(type)")
                let saved = try #require(patch.rackFilterSettings[String(key.dropLast(".FilType".count))])
                #expect(saved["FilType"] == String(type))
                #expect(saved["FilVer"] == (editable ? "0.000" : "1.000"))
                #expect(saved["FilFat"] == "0.000")
                if !editable {
                    #expect(patch.fields[key] == nil)
                    #expect(throws: Error.self) { try patch.apply(changes: [key: 4]) }
                    #expect(patch.data == bytes)
                    continue
                }
                try #require(patch.fields[key]?.decoded as? Int == type)
                var lines = patch.lines
                lines[index] = "FilType = 4"
                try patch.apply(changes: [key: 4])
                #expect(patch.lines == lines)
                var reload = try AlchemyPatch(data: patch.data)
                try #require(reload.fields[key]?.decoded as? Int == 4)
                try reload.apply(changes: [key: type])
                #expect(reload.data == bytes)
            }
        }
    }
}
#endif
