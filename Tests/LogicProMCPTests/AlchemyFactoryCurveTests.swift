import Foundation
import Testing
@testable import LogicProMCP

@Test func factoryCurvesPreserveColumnsAndOrdering() throws {
    let triggers = ["MsgTrig = 0", "MsgTrig = 1"]
    #expect(AlchemyInstalledPreset.curveRows(triggers, legacy: true) == ["MsgTrig = 1", "MsgTrig = 2"])
    #expect(AlchemyInstalledPreset.curveRows(triggers, legacy: false) == triggers)
    #expect(AlchemyInstalledPreset.curveRows(["MsgTrig = 2"], legacy: true) == nil)
    let rows = ["<mseg>", "MsgSync = 0", "MsgSnap = 0", "MsgLoop = 1", "MsgLoopS = 0", "MsgLoopE = 1", "MsegEnv = 2 2",
                "0.00000000  1.00000000  ", "1.00000000  0.00000000  ", "0.50000000  0.50000000  ",
                "<modmap>", "MmpSnapX = 4", "MmpSnapY = 0", "MmpMode = 0", "MmpMap = 2 2",
                "0.00000000  1.00000000  ", "1.00000000  0.00000000  ", "0.00000000  0.50000000  "]
    let expected = rows.map { $0.replacingOccurrences(of: "  ", with: "\t") }
    #expect(AlchemyInstalledPreset.curveRows(rows, legacy: true) == expected)
    #expect(AlchemyInstalledPreset.curveRows(rows, legacy: false) != expected)
    #expect(AlchemyInstalledPreset.curveRows(expected, legacy: false) == expected)
    #expect(AlchemyInstalledPreset.curveRows(Array(rows.dropLast()), legacy: true) == nil)
    for i in expected.indices {
        var changed = expected
        changed[i] += "0"
        #expect(AlchemyInstalledPreset.curveRows(changed, legacy: false) != expected)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CURVES"] != nil))
func factoryCurvesMatchNativeExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CURVES"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    let cases = [
        ("Random Phrase", "phrase118", 6),
        ("Clockwork Guitar", "clock118", 6),
        ("Mud Flats", "mud118", 3),
        ("Microscopic Wave Machine", "microscopic118", 2),
        ("Impact Atmosphere", "impact118", 4),
    ]
    for (title, leaf, count) in cases {
        let matches = entries.filter { $0.name == title }
        try #require(matches.count == 1)
        let installed = try AlchemyInstalledPreset(library.read(matches[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
        let verified = installed.matches(native)
        try #require(verified, "Unexpected native conversion in \(title)")
        if title == "Impact Atmosphere" {
            for (key, stored) in [("NmViPho4", 5), ("NmViPad1", 5), ("NmViPad2", 8)] {
                let index = try #require(patch.lines.firstIndex(of: key + " = 4"))
                for value in [3, stored] {
                    var lines = patch.lines
                    lines[index] = key + " = " + String(value)
                    let edited = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                    let accepted = installed.matchesControls(in: edited)
                    #expect(!accepted)
                }
            }
            for n in 1...4 {
                #expect(patch.lines.contains("S\(n)NmVoc = 8"))
            }
        }
        let trigger = try #require(patch.lines.firstIndex { $0.hasPrefix("MsgTrig = ") })
        var raw = patch.lines
        raw[trigger] = "MsgTrig = 0"
        let stale = try AlchemyPatch(data: Data(raw.joined(separator: patch.newline).utf8))
        let acceptedTrigger = installed.matchesControls(in: stale)
        #expect(!acceptedTrigger)
        let indices = patch.lines.indices.filter {
            patch.lines[$0].hasPrefix("MsegEnv = ") || patch.lines[$0].hasPrefix("MmpMap = ")
        }
        try #require(indices.count == count)
        for start in indices {
            for axis in 1...3 {
                var lines = patch.lines
                var values = lines[start + axis].components(separatedBy: "\t")
                if axis == 1 {
                    // Change an ordered axis without making the patch unparseable.
                    // The last component is empty after the trailing tab.
                    let last = values.count - 2
                    try #require(last > 0 && values[last - 1] != values[last])
                    values[last - 1] = values[last]
                } else {
                    values[0] = values[0] == "0.50000000" ? "0.25000000" : "0.50000000"
                }
                lines[start + axis] = values.joined(separator: "\t")
                let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                let accepted = installed.matchesControls(in: changed)
                #expect(!accepted, "Unexpected match in \(title) at row \(start + axis)")
            }
        }
    }
}

/// The two built-in settings use native indices. Exercise the separate
/// legacy path on every revision without decoding the sample library again.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CURVES"] != nil))
func factoryCurvesInstalledInventory() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin != "user" }
    var legacyCount = 0, doubleSpaced = 0, triggerCount = 0
    for entry in entries {
        let preset = try library.read(entry)
        let legacy = preset.origin == "factory" && preset.category.hasPrefix("z_Legacy/")
        let lines = String(decoding: preset.data, as: UTF8.self)
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let rows = try #require(AlchemyInstalledPreset.curveRows(lines, legacy: legacy))
        guard legacy else {
            #expect(rows.contains("MsgTrig = 0"))
            continue
        }
        legacyCount += 1
        let triggers = rows.filter { $0.hasPrefix("MsgTrig = ") }
        #expect(triggers.allSatisfy { $0 == "MsgTrig = 1" || $0 == "MsgTrig = 2" })
        triggerCount += triggers.count
        for i in lines.indices where lines[i].hasPrefix("MsegEnv = ") || lines[i].hasPrefix("MmpMap = ") {
            if lines[i + 1].hasSuffix("  ") { doubleSpaced += 1 }
        }
        for i in rows.indices where rows[i].hasPrefix("MsegEnv = ") || rows[i].hasPrefix("MmpMap = ") {
            let count = try #require(Int(rows[i].split(separator: " ")[2]))
            for vector in rows[(i + 1)...(i + 3)] {
                let values = vector.split(separator: "\t")
                #expect(vector.hasSuffix("\t") && values.count == count && values.allSatisfy { Double($0)?.isFinite == true })
            }
        }
    }
    #expect(entries.count == 458)
    #expect(legacyCount == 456)
    #expect(triggerCount == 898)
    #expect(doubleSpaced == 21)
}

@Test func nativeCurveAxesKeepOffsetsAndRejectBacktracking() throws {
    for envelope in [true, false] {
        let key = envelope ? "MsegEnv" : "MmpMap"
        let section = envelope ? "<mseg>" : "<modmap>"
        let id = envelope ? "mseg.1.times" : "modulation_map.1.positions"
        func parse(_ axis: String) throws -> AlchemyPatch {
            let rows = [section, key + " = 3 2", axis,
                        "1.00000000\t0.25000000\t0.00000000\t",
                        "0.50000000\t0.20000000\t0.50000000\t", ""]
            let text = AlchemyPatchTests().example() + rows.joined(separator: "\r\n")
            return try AlchemyPatch(data: Data(text.utf8))
        }
        // Native maps may exceed one. Time offsets and coincident points are legal.
        let patch = try parse("0.12500000\t0.12500000\t3.00000000\t")
        #expect(patch.fields[id]?.decoded as? [Double] == [0.125, 0.125, 3.0])
        for axis in ["-0.1\t0.5\t1.0\t", "0.2\t0.1\t1.0\t", "0.0\t0.5\t0.25\t",
                     "0.0\tnan\t1.0\t", "0.0\t0.5\tinf\t", "0.0\t\t1.0\t"] {
            #expect(throws: AlchemyPatch.Failure.self) { try parse(axis) }
        }
    }
}
