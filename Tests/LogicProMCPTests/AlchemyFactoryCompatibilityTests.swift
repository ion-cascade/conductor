#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryCompatibilityTests {
    @Test func rejectShiftedOrReorderedFlags() throws {
        let sections = ["<alchemypreset>", "<arp>", "<morph>"] +
            Array(repeating: "<source>", count: 4) + ["<lfo>", "<lfo>"]
        var rows = sections.flatMap { header in
            [header] + AlchemyFactoryCompatibility.layouts[header]!.map {
                ["LegLogN", "LegXfad"].contains($0) ? $0 + " = 0.000" :
                $0 == "SIntKSw" ? "SIntKSw = 0.0000" : $0 + " = 0"
            }
        }
        rows[rows.count - 1] = "LegLfRGS = 1"
        let expected = try #require(AlchemyFactoryCompatibility(rows))
        #expect(expected.report["LegLfRGS"] == ["0", "1"])
        #expect(expected.report["SIntKSw"] == Array(repeating: "0.0000", count: 4))
        #expect(expected.report.count == 20)
        let legacy = rows.filter { !$0.hasPrefix("LegLogN = ") && !$0.hasPrefix("LegXfad = ") }
        #expect(AlchemyFactoryCompatibility(legacy) == nil)
        #expect(AlchemyFactoryCompatibility(legacy, installed: true) == expected)
        for key in ["LegLogN", "LegXfad"] {
            #expect(expected.report[key] == ["0.000"])
            let incomplete = rows.filter { !$0.hasPrefix(key + " = ") }
            #expect(AlchemyFactoryCompatibility(incomplete, installed: true) == nil)
            #expect(AlchemyFactoryCompatibility(legacy + [key + " = 0.000"], installed: true) == nil)
            let altered = rows.map { $0 == key + " = 0.000" ? key + " = 0.001" : $0 }
            #expect(AlchemyFactoryCompatibility(altered) != expected)
            #expect(AlchemyFactoryCompatibility(altered, installed: true) != expected)
        }
        var moved = rows
        moved.swapAt(rows.count - 1, rows.count - 4)
        #expect(AlchemyFactoryCompatibility(moved) != expected)
        moved = rows
        moved.insert(moved.removeLast(), at: rows.count - 3)
        #expect(AlchemyFactoryCompatibility(moved) == nil)
        for index in rows.indices where !rows[index].hasPrefix("<") {
            var changed = rows
            changed.remove(at: index)
            #expect(AlchemyFactoryCompatibility(changed) == nil)
            changed.insert(rows[index] + " ", at: index)
            #expect(AlchemyFactoryCompatibility(changed) == nil)
            changed[index] = rows[index]
            changed.insert(rows[index], at: index)
            #expect(AlchemyFactoryCompatibility(changed) == nil)
        }
    }

    static let fixtures = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_162"]

    @Test(.enabled(if: fixtures != nil))
    func installedCompatibilityRows() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin != "user" }
        try #require(entries.count == 458)
        var lfos = 0
        var missingMorphPair = 0
        for entry in entries {
            let data = try library.read(entry).data
            let rows = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0.isNewline }).map(String.init)
            let expected = try #require(AlchemyFactoryCompatibility(rows, installed: true))
            if !rows.contains("LegLogN = 0.000") {
                missingMorphPair += 1
                #expect(AlchemyFactoryCompatibility(rows) == nil)
            }
            #expect(expected.report["LegLogN"] == ["0.000"])
            #expect(expected.report["LegXfad"] == ["0.000"])
            lfos += rows.filter { $0 == "<lfo>" }.count
        }
        #expect(lfos == 1592)
        #expect(missingMorphPair == 56)
    }

    @Test(.enabled(if: fixtures != nil))
    func powerDroneRequiresObservedGainFlag() throws {
        let directory = URL(fileURLWithPath: try #require(Self.fixtures))
        let library = AlchemyLibrary()
        let entry = try #require(try library.catalog().first { $0.origin == "factory" && $0.name == "Power Drone" })
        let preset = try library.read(entry)
        let installed = try AlchemyInstalledPreset(preset, home: library.home)
        let data = try Data(contentsOf: directory.appendingPathComponent("powerdrone118.acp"))
        let patch = try AlchemyPatch(data: data)
        #expect(String(decoding: preset.data, as: UTF8.self).contains("LegAdGai = 1"))
        try #require(installed.matchesControls(in: patch))
        var lines = patch.lines
        let index = try #require(lines.firstIndex(of: "LegAdGai = 0"))
        lines[index] = "LegAdGai = 1"
        let wrong = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
        #expect(!installed.matchesControls(in: wrong))
    }

    @Test(.enabled(if: fixtures != nil))
    func nativeCompatibilityRows() throws {
        let directory = URL(fileURLWithPath: try #require(Self.fixtures))
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin == "factory" }
        var mutations = 0
        for (name, stem) in [("Arcadia", "arcfix127"), ("Guitar Machine Chaos", "chaos127"),
                             ("Molecular Vibration", "molecule127"), ("Metallic Percussion", "metal126"),
                             ("Splashy Keys", "splash126"), ("Carrier Wave Goodbye", "carrierfix126")] {
            let entry = try #require(entries.first { $0.name == name })
            let installed = try AlchemyInstalledPreset(library.read(entry), home: library.home)
            for suffix in ["118.acp", "back118.acp"] {
                let data = try Data(contentsOf: directory.appendingPathComponent(stem + suffix))
                let patch = try AlchemyPatch(data: data)
                try #require(installed.matchesControls(in: patch))
                let original = try #require(AlchemyFactoryCompatibility(patch.lines))
                let reported = try #require(patch.report()["read_only_compatibility"] as? [String: [String]])
                #expect(reported == original.report)
                #expect(reported.count == 20)
                for index in patch.lines.indices {
                    let row = patch.lines[index]
                    let key = String(row.prefix { $0 != " " })
                    guard AlchemyFactoryCompatibility.layouts.values.contains(where: { $0.contains(key) }) else { continue }
                    var rows = patch.lines
                    rows[index] = key == "SIntKSw" ? "SIntKSw = 0.1000" : key + (row.hasSuffix("0") ? " = 1" : " = 0")
                    #expect(AlchemyFactoryCompatibility(rows) != original)
                    if key == "LegArpKl" {
                        let altered = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                        #expect(!installed.matchesControls(in: altered))
                    }
                    mutations += 1
                }
            }
        }
        print("Alchemy compatibility mutations", mutations)
        #expect(mutations == 400)
    }
}
#endif
