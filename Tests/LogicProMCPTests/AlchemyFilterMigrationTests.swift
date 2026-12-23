import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFilterMigrationTests {
    @Test(arguments: [
        ("Arpeggiated", "Power Chords", "F2", false),
        ("Arpeggiated", "The Rhythms", "F2", false),
        ("Guitars", "Beyond Overdrive Lead", "F2", false),
        ("Guitars", "Plucked Then Bowed Guitar", "F2", false),
        ("Mallets", "Chrysalis", "F2", false),
        ("Keyboard", "Reservoir Rhodes", "F1", true),
        ("Drums", "Water Jug Drums", "F1", false),
        ("Mallets", "Baroque", "F2", false),
        ("Rhythmic", "Hold Me", "F2", true),
        ("Mallets", "Mallet Sticks", "F2", false),
        ("Rhythmic", "Robotic Groove", "F2", false),
        ("Soundscapes", "Hit Me", "F2", true),
        ("Vocals", "Sound Cloud", "F2", true),
        ("Pad", "Icarus", "F2", true)
    ])
    func filterConversionRequiresTheExactRevisionAndLayout(
        bank: String, name: String, stem: String, modulated: Bool
    ) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/" + bank, name: name))
        let suffix = modulated ? " 0.0000 1" : ""
        let input = [stem + "Ver": ["0"], stem + "Type": ["36"], stem + "Res": ["0.0000" + suffix],
                     "F1Cut": ["0.2300"], "F2Cut": ["0.4450"]]
        var expected = input
        expected[stem + "Res"] = ["1.0000" + suffix]
        var observed = input
        try AlchemyInstalledPreset.migrateFilterResonance(in: &observed, revision: revision)
        #expect(observed == expected)
        var unknown = input
        try AlchemyInstalledPreset.migrateFilterResonance(in: &unknown, revision: String(repeating: "0", count: 64))
        #expect(unknown == input)

        for (key, values) in [("Type", ["35"]), ("Type", ["36", "36"]), ("Ver", ["1"]),
                              ("Res", ["0.5000" + suffix]), ("Res", [modulated ? "0.0000" : "0.0000 0.0000 1"])] {
            var rows = input
            rows[stem + key] = values
            let before = rows
            #expect(throws: AlchemyLibrary.Failure.self) {
                try AlchemyInstalledPreset.migrateFilterResonance(in: &rows, revision: revision)
            }
            #expect(rows == before)
        }
    }

    @Test(arguments: [
        ("Distant Ocean Pad", "0.6800", "0.6600"),
        ("Glassy Sheen Pad", "0.5000", "0.7500")
    ])
    func nonzeroPadResonanceRequiresItsOriginalValue(
        name: String, installed: String, saved: String
    ) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Pad", name: name))
        let input = ["F2Ver": ["0"], "F2Type": ["36"], "F2Res": [installed], "F1Res": ["0.0000 0.0000 1"]]
        var observed = input
        try AlchemyInstalledPreset.migrateFilterResonance(in: &observed, revision: revision)
        var expected = input
        expected["F2Res"] = [saved]
        #expect(observed == expected)

        for invalid in [["0.0000"], [saved], [installed, installed], [installed + " 0.0000 1"]] {
            var rows = input
            rows["F2Res"] = invalid
            let before = rows
            #expect(throws: AlchemyLibrary.Failure.self) {
                try AlchemyInstalledPreset.migrateFilterResonance(in: &rows, revision: revision)
            }
            #expect(rows == before)
        }
    }

    @Test(arguments: [
        ("Mallets", "Caught In A Deep Thought", "SF3", 0, ["36", "34", "4", "4"],
         ["0.2650", "0.3350", "0.0000", "0.0000"], "0.8675"),
        ("Mallets", "Dreamy Bells", "SF3", 0, ["36", "34", "4", "4"],
         ["0.2650", "0.3350", "0.0000", "0.0000"], "0.8675"),
        ("Rhythmic", "Marching Forward", "SF1", 1, ["4", "36", "4", "21"],
         ["0.0000", "0.0550", "0.0000", "0.0000"], "0.9725"),
        ("Rhythmic", "Messages From Space", "SF1", 0, ["36", "4", "4", "4"],
         ["1.0000", "1.0000", "0.0000", "0.0000"], "0.5000"),
        ("Rhythmic", "Thumping Loop", "SF1", 2, ["4", "4", "36", "4"],
         ["0.0000", "0.0000", "0.0000", "0.0000"], "1.0000"),
        ("Rhythmic", "Water Gear", "SF2", 2, ["4", "21", "36", "4"],
         ["0.0000", "0.0000", "0.3050 0.0000 1", "0.0000"], "0.8475 0.0000 1"),
        ("Soundscapes", "Distant Battle Horn", "SF2", 0, ["36", "4", "4", "4"],
         ["0.0000", "0.0000", "0.0000", "0.0000"], "1.0000"),
        ("Soundscapes", "Water Reflects Light", "SF2", 0, ["36", "32", "33", "4"],
         ["1.0000", "1.0000", "1.0000", "0.0000"], "0.5000"),
        ("Mallets", "Watery Bells", "SF1", 0, ["36", "4", "4", "4"],
         ["0.0000 0.0000 1", "0.0000", "0.0000", "0.0000"], "1.0000 0.0000 1"),
        ("Keyboard", "Watery Electric Piano", "SF1", 1, ["4", "36", "4", "4"],
         ["0.0000", "0.0000", "0.0000", "0.0000"], "1.0000"),
        ("Arpeggiated", "Arp Psychedelic Chord", "SF1", 0, ["36", "4", "28", "4"],
         ["0.0000", "0.0000", "0.6800", "0.0000"], "1.0000"),
        ("Keyboard", "Ice Water Keys", "SF2", 1, ["4", "36", "4", "4"],
         ["0.0000", "0.0000", "0.0000", "0.0000"], "1.0000"),
        ("Bass", "Water Shredder", "SF3", 2, ["4", "21", "36", "21"],
         ["0.0000", "0.0000", "1.0000", "0.2850"], "0.5000")
    ])
    func sourceConversionPreservesUnrelatedRows(
        bank: String, name: String, slot: String, source: Int,
        types: [String], installed: [String], saved: String
    ) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/" + bank, name: name))
        let versions = Array(repeating: "0", count: 4)
        let input = [slot + "Type": types, slot + "Res": installed, slot + "Ver": versions,
                     (slot == "SF1" ? "SF2Res" : "SF1Res"): installed, "FilRes": ["0.2800"]]
        var rows = input
        try AlchemyInstalledPreset.migrateSourceResonance(in: &rows, revision: String(repeating: "0", count: 64))
        #expect(rows == input)
        try AlchemyInstalledPreset.migrateSourceResonance(in: &rows, revision: revision)
        var expected = input
        expected[slot + "Res"]?[source] = saved
        #expect(rows == expected)

        var swapped = types
        swapped.swapAt((source + 1) % 4, source)
        var newer = versions
        newer[source] = "1"
        var altered = installed
        altered[source] = installed[source].contains(" ") ? "0.0000" : installed[source] + " 0.0000 1"
        for (key, values) in [("Res", altered), ("Type", swapped), ("Ver", newer), ("Ver", Array(versions.dropLast())),
                              ("Res", installed + ["0.0000"]), ("Res", Array(installed.dropFirst()))] {
            var invalid = input
            invalid[slot + key] = values
            let before = invalid
            #expect(throws: AlchemyLibrary.Failure.self) {
                try AlchemyInstalledPreset.migrateSourceResonance(in: &invalid, revision: revision)
            }
            #expect(invalid == before)
        }
    }

    @Test(arguments: ["Deep Space Drone", "Ring Mod Atmosphere"])
    func pairedSourceFiltersRequireBothLegacyRows(name: String) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Soundscapes", name: name))
        let input = ["SF1Type": ["36", "36", "4", "4"], "SF1Res": Array(repeating: "0.0000", count: 4),
                     "SF1Ver": ["0", "0", "0", "0"], "SF2Res": ["0.5000", "0.5000", "0.0000", "0.0000"]]
        var expected = input
        expected["SF1Res"] = ["1.0000", "1.0000", "0.0000", "0.0000"]
        var rows = input
        try AlchemyInstalledPreset.migrateSourceResonance(in: &rows, revision: revision)
        #expect(rows == expected)
        for source in 0...1 {
            for (key, value) in [("SF1Type", "4"), ("SF1Res", "1.0000"), ("SF1Ver", "1")] {
                var invalid = input
                invalid[key]?[source] = value
                let before = invalid
                #expect(throws: AlchemyLibrary.Failure.self) {
                    try AlchemyInstalledPreset.migrateSourceResonance(in: &invalid, revision: revision)
                }
                #expect(invalid == before)
            }
        }
    }

    @Test func sourceFilterConversionsRespectDifferentSourcesAndModulation() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Vocals", name: "The Sad Choir"))
        let versions = Array(repeating: "0", count: 4)
        let input = [
            "SF1Type": ["28", "36", "4", "4"], "SF1Ver": versions,
            "SF2Type": ["36", "4", "4", "4"], "SF2Ver": versions,
            "SF1Res": ["0.6550", "0.0000 0.0000 1", "0.0000", "0.0000"],
            "SF2Res": ["0.0000", "0.0000 0.0000 1", "0.0000", "0.0000"]
        ]
        var expected = input
        expected["SF1Res"]?[1] = "1.0000 0.0000 1"
        expected["SF2Res"]?[0] = "1.0000"
        var rows = input
        try AlchemyInstalledPreset.migrateSourceResonance(in: &rows, revision: revision)
        #expect(rows == expected)
        for key in ["SF1Res", "SF2Res"] {
            var invalid = input
            invalid[key]?[1] = "0.0000"
            let before = invalid
            #expect(throws: AlchemyLibrary.Failure.self) {
                try AlchemyInstalledPreset.migrateSourceResonance(in: &invalid, revision: revision)
            }
            #expect(invalid == before)
        }
    }

    @Test func sourceFilterChangesAreAtomicAcrossAllThreeSlots() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Pad", name: "The Cave"))
        let slots = ["SF1", "SF2", "SF3"]
        var original = [
            "SF1Type": ["21", "13", "36", "4"], "SF2Type": ["4", "33", "36", "4"],
            "SF3Type": ["4", "33", "36", "4"], "FilRes": ["0.2800"]
        ]
        for (slot, other) in zip(slots, ["0.0000", "0.9250", "0.9800"]) {
            original[slot + "Res"] = ["0.0000", other, "1.0000", "0.0000"]
            original[slot + "Ver"] = ["0", "0", "0", "0"]
        }
        var expected = original
        for slot in slots { expected[slot + "Res"]?[2] = "0.5000" }
        var rows = original
        try AlchemyInstalledPreset.migrateSourceResonance(in: &rows, revision: revision)
        #expect(rows == expected)

        for slot in slots {
            for (field, value) in [("Ver", "1"), ("Type", "35"), ("Res", "0.5000")] {
                var invalid = original
                invalid[slot + field]?[2] = value
                let before = invalid
                #expect(throws: AlchemyLibrary.Failure.self) {
                    try AlchemyInstalledPreset.migrateSourceResonance(in: &invalid, revision: revision)
                }
                #expect(invalid == before)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"] != nil))
    func cloudsMigrationKeepsElevenMapsAndAppendsFourInOrder() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter {
            $0.origin == "factory" && $0.category == "z_Legacy/Soundscapes" && $0.name == "Flying Through Clouds"
        }
        try #require(entries.count == 1)
        let file = try library.read(entries[0])
        let revision = AlchemyLibrary.digest(file.data)
        let lines = String(decoding: file.data, as: UTF8.self).components(separatedBy: .newlines)
        let rows = try #require(AlchemyInstalledPreset.curveRows(lines, legacy: true))
        let start = try #require(rows.firstIndex(of: "<modmap>"))
        try #require(rows.count == start + 88)
        let result = try AlchemyInstalledPreset.installedCurves(rows, revision: revision)
        try #require(result.count == rows.count + 32)
        #expect(result.prefix(rows.count).elementsEqual(rows))
        #expect(result[rows.count + 6] == "0.01552683\t0.98447317\t")
        for i in 1...3 {
            #expect(result[rows.count + 8 * i + 6] == "0.02473634\t0.97526366\t")
        }
        #expect(try AlchemyInstalledPreset.installedCurves(rows, revision: "other") == rows)
        for i in 0..<11 {
            var changed = rows
            changed[start + i * 8 + 3] = "MmpMode = 9"
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(changed, revision: revision)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"] != nil))
    func europaMigrationPreservesMiddleMapsAndRequiresTheOriginalSix() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter {
            $0.origin == "factory" && $0.category == "z_Legacy/Soundscapes" && $0.name == "Europa X-12"
        }
        try #require(entries.count == 1)
        let file = try library.read(entries[0])
        let revision = AlchemyLibrary.digest(file.data)
        let lines = String(decoding: file.data, as: UTF8.self).components(separatedBy: .newlines)
        let rows = try #require(AlchemyInstalledPreset.curveRows(lines, legacy: true))
        let start = try #require(rows.firstIndex(of: "<modmap>"))
        try #require(rows.count == start + 48)
        let result = try AlchemyInstalledPreset.installedCurves(rows, revision: revision)
        try #require(result.count == start + 64)
        #expect(result.prefix(start) == rows.prefix(start))
        #expect(result[(start + 8)..<rows.count] == rows[(start + 8)...])
        #expect(result[start..<(start + 8)] == result[rows.count..<(rows.count + 8)])
        #expect(result[start + 6] == "0.00000006\t0.99999994\t")
        #expect(result[result.count - 2] == "0.02473634\t0.97526366\t")
        #expect(try AlchemyInstalledPreset.installedCurves(rows, revision: "other") == rows)
        for i in 0..<6 {
            var changed = rows
            changed[start + i * 8 + 3] = "MmpMode = 9"
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(changed, revision: revision)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"] != nil))
    func iceFracturesRequiresAllNineOriginalMaps() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter {
            $0.origin == "factory" && $0.category == "z_Legacy/Drums" && $0.name == "Ice Fractures Kit"
        }
        try #require(entries.count == 1)
        let file = try library.read(entries[0])
        let revision = AlchemyLibrary.digest(file.data)
        let lines = String(decoding: file.data, as: UTF8.self).components(separatedBy: .newlines)
        let rows = try #require(AlchemyInstalledPreset.curveRows(lines, legacy: true))
        let result = try AlchemyInstalledPreset.installedCurves(rows, revision: revision)
        #expect(Array(result.prefix(rows.count)) == rows)
        #expect(result.count == rows.count + 8)
        #expect(result.suffix(8).first == "<modmap>")
        #expect(result[result.count - 2] == "0.06364095\t0.93635905\t")
        let start = try #require(rows.firstIndex(of: "<modmap>"))
        for i in 0..<9 {
            var changed = rows
            changed[start + i * 8 + 3] = "MmpMode = 9"
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(changed, revision: revision)
            }
        }
        #expect(throws: AlchemyLibrary.Failure.self) {
            _ = try AlchemyInstalledPreset.installedCurves(result, revision: revision)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"] != nil))
    func icelandicChoirReplacesOnlyFirstMap() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter {
            $0.origin == "factory" && $0.category == "z_Legacy/Drums" && $0.name == "Icelandic Choir SFX Kit"
        }
        try #require(entries.count == 1)
        let file = try library.read(entries[0])
        let revision = AlchemyLibrary.digest(file.data)
        let lines = String(decoding: file.data, as: UTF8.self).components(separatedBy: .newlines)
        let rows = try #require(AlchemyInstalledPreset.curveRows(lines, legacy: true))
        let result = try AlchemyInstalledPreset.installedCurves(rows, revision: revision)
        let start = try #require(rows.firstIndex(of: "<modmap>"))
        #expect(result.count == rows.count)
        #expect(result.prefix(start) == rows.prefix(start))
        #expect(result.dropFirst(start + 8) == rows.dropFirst(start + 8))
        #expect(result[start + 4] == "MmpMap = 2 2")
        #expect(result[start + 6] == "0.06364095\t0.93635905\t")
        #expect(throws: AlchemyLibrary.Failure.self) {
            _ = try AlchemyInstalledPreset.installedCurves(result, revision: revision)
        }
    }

    @Test func rockPercussionPreservesFirstMapAndAppendsSecond() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Drums", name: "Rock Percussion"))
        let axis = "0.00000000\t1.00000000\t"
        let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2", axis]
        let initial = header + [axis, "0.89999998\t0.50000000\t"]
        let appended = header + ["0.00014585\t0.99985415\t", "0.50000000\t0.50000000\t"]
        let output = try AlchemyInstalledPreset.installedCurves(initial, revision: revision)
        #expect(output == initial + appended)
        for changed in [appended, output, initial + initial] {
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(changed, revision: revision)
            }
        }
    }

    @Test func happySplashesReplacesBothAxesBeforeDuplicatingTheMap() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Arpeggiated", name: "Happy Splashes"))
        let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2"]
        let axis = "0.00000000\t1.00000000\t"
        let midpoint = "0.50000000\t0.50000000\t"
        let initial = header + ["0.03144654\t1.00000000\t", "1.00000000\t1.00000000\t", midpoint]
        let saved = header + [axis, "0.02473634\t0.97526366\t", midpoint]
        let prefix = ["<mseg>", "MsgTrig = 2"]
        let converted = try AlchemyInstalledPreset.installedCurves(prefix + initial, revision: revision)
        #expect(converted == prefix + saved + saved)
        for index in [5, 6] {
            var altered = initial
            altered[index] = axis
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(altered, revision: revision)
            }
        }
        for altered in [saved, initial + initial, initial + ["extra"]] {
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(altered, revision: revision)
            }
        }
    }

    @Test func glidingLeadRequiresOneExactMapAndPreservesTheEnvelope() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Synth", name: "Gliding Synth Lead"))
        try checkFirstMap(revision, axisAfterLoad: "0.01625782\t0.98374218\t", duplicates: true)
    }

    @Test(arguments: ["Dreamtime Pluck", "Monet's Garden"])
    func guitarReplacesOneMapWithoutAppendingAnother(name: String) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Guitars", name: name))
        try checkFirstMap(revision, axisAfterLoad: "0.00000006\t0.99999994\t", duplicates: false)
    }

    @Test func springBoingReplacesExactlyOneMap() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Rhythmic", name: "Spring Boing"))
        try checkFirstMap(revision, axisAfterLoad: "0.00000006\t0.99999994\t", duplicates: false)
    }

    @Test func beneathTheWavesKeepsThreeLaterMaps() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Pad", name: "Beneath The Waves"))
        let tail = (1...3).flatMap { index in
            ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2",
             "0.00000000\t1.00000000\t", "0.00000000\t1.00000000\t", "0.\(index)0000000\t0.50000000\t"]
        }
        try checkFirstMap(revision, axisAfterLoad: "0.27659574\t0.72340429\t", duplicates: false, tail: tail)
    }

    @Test(arguments: ["Jupiter Red", "Luscious Ambient Patterns"])
    func padReplacesExactlyOneMap(name: String) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Pad", name: name))
        try checkFirstMap(revision, axisAfterLoad: "0.01625782\t0.98374218\t", duplicates: false)
    }

    @Test func orientalNightsKeepsTheSecondCurve() throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Guitars", name: "Oriental Nights"))
        let second = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 3 2",
                      "0.00000000\t0.50000000\t1.00000000\t", "1.00000000\t1.00000000\t0.80198020\t",
                      "0.52475250\t0.52475250\t0.50000000\t"]
        try checkFirstMap(revision, axisAfterLoad: "0.01552683\t0.98447317\t", duplicates: false, tail: second)
    }

    private func checkFirstMap(_ revision: String, axisAfterLoad: String, duplicates: Bool,
                               tail: [String] = []) throws {
        let axis = "0.00000000\t1.00000000\t"
        let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2", axis]
        let original = header + [axis, "0.50000000\t0.50000000\t"]
        let saved = header + [axisAfterLoad, "0.50000000\t0.50000000\t"]
        let prefix = ["<mseg>", "MsgTrig = 2"]
        let result = try AlchemyInstalledPreset.installedCurves(prefix + original + tail, revision: revision)
        #expect(result == prefix + saved + tail + (duplicates ? saved : []))
        for invalid in [prefix, prefix + saved + tail, original + original + tail, original + ["extra"] + tail,
                        header + [axis, "0.63366336\t0.50000000\t"] + tail] {
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(invalid, revision: revision)
            }
        }
    }

    @Test(arguments: ["Caught In A Deep Thought", "Dreamy Bells"])
    func malletMapConversionRequiresTheExactFirstCurve(name: String) throws {
        let revision = try #require(AlchemyInstalledRevisions.digest(
            origin: "factory", category: "z_Legacy/Mallets", name: name))
        let axis = "0.00000000\t1.00000000\t"
        let header = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2", axis]
        let initial = header + [axis, "0.63366336\t0.50000000\t"]
        let saved = header + ["0.04090464\t0.95909536\t", "0.50000000\t0.50000000\t"]
        let others = (2...11).flatMap { ["<modmap>", "map-\($0)"] }
        let prefix = ["<mseg>", "MsgTrig = 2"]
        let rows = prefix + initial + others
        let converted = try AlchemyInstalledPreset.installedCurves(rows, revision: revision)
        #expect(converted == prefix + saved + others + saved)
        let untouched = try AlchemyInstalledPreset.installedCurves(rows, revision: "unknown")
        #expect(untouched == rows)
        for invalid in [prefix + saved + others, rows + saved, prefix + initial, [String]()] {
            #expect(throws: AlchemyLibrary.Failure.self) {
                _ = try AlchemyInstalledPreset.installedCurves(invalid, revision: revision)
            }
        }
    }
}
