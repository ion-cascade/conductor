import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryPerformanceTests {
    @Test func onlyTheInstalledBankMayMigrate() throws {
        var rows = ["SnapUpd = 0", "<perform>", "PerNum = 8", "PerCur = 0", "SnapUpd = 0"]
        rows += ["PerOctav = 0", "PerModWl = 6", "PerTime = 0.000", "_RemixX = 0.000", "_RemixY = 1.000"]
        rows += (1...8).map { "Cont\($0)Lbl = Tone " }
        rows += ["_XyPad1x = ", "_XyPad1y = Rate ", "_XyPad2x = Depth", "_XyPad2y = Pan"]
        rows += Array(repeating: "PerVol = 0.500", count: 194)
        rows.append("<filters>")
        let expected = try #require(AlchemyFactoryPerformance(rows, installed: true))
        #expect(AlchemyFactoryPerformance(rows, installed: false) == nil)
        rows[0] = "SnapUpd = 1"
        #expect(AlchemyFactoryPerformance(rows, installed: true) == nil)
        rows[4] = "SnapUpd = 1"
        #expect(AlchemyFactoryPerformance(rows, installed: false) != expected)
        for i in 10...17 { rows[i].removeLast() }
        rows[19].removeLast()
        #expect(AlchemyFactoryPerformance(rows, installed: false) == expected)
        #expect(expected.header == ["PerNum": "8", "PerCur": "0", "PerOctav": "0",
                                    "PerModWl": "6", "PerTime": "0.000"])
        for (index, value) in [(3, "PerCur = "), (5, "PerModWl = 0"), (6, "PerModWl = NaN"),
                               (7, "PerTime = 0.00x"), (22, "PerTime = 0.000")] {
            var changed = rows
            changed[index] = value
            #expect(AlchemyFactoryPerformance(changed, installed: false) == nil)
        }
        var bundled = rows
        bundled[2] = "PerNum = 7"
        let other = try #require(AlchemyFactoryPerformance(bundled, installed: false))
        #expect(other != expected)
        #expect(AlchemyFactoryPerformance(bundled, installed: true) == other)
        for (index, value) in [(2, "PerNum = 6"), (2, "PerNum = 08"), (22, "PerNum = 8")] {
            var changed = rows
            changed[index] = value
            #expect(AlchemyFactoryPerformance(changed, installed: true) == nil)
            #expect(AlchemyFactoryPerformance(changed, installed: false) == nil)
        }
        rows[22] += " "
        #expect(AlchemyFactoryPerformance(rows, installed: true) != expected)
        rows.remove(at: 22)
        #expect(AlchemyFactoryPerformance(rows, installed: false) == nil)
        #expect(AlchemyFactoryPerformance(rows + rows, installed: true) == nil)
    }

    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PERFORMANCE"]

    @Test(.enabled(if: directory != nil))
    func performanceTimeAndOctavePreflight() throws {
        let file = URL(fileURLWithPath: try #require(Self.directory)).appendingPathComponent("Canonical118.acp")
        let original = try AlchemyPatch(data: Data(contentsOf: file))
        let id = "performance.time"
        let row = try #require(original.lines.firstIndex(of: "PerTime = 0.000"))
        #expect(original.hasSupportedPerformanceOctave)
        for (value, text) in [(0.0, "0.000"), (0.123, "0.123"), (0.5, "0.500"), (1.0, "1.000")] {
            var patch = original
            try patch.apply(changes: [id: value])
            var rows = original.lines
            rows[row] = "PerTime = " + text
            #expect(patch.lines == rows)
            #expect(patch.fields[id]?.decoded as? Double == value)
            try patch.apply(changes: [id: 0])
            #expect(patch.data == original.data)
        }
        for invalid: Any in [true, -0.1, 1.001, 0.0001, "0.5"] as [Any] {
            var patch = original
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: [id: invalid, "master.pan": 0.25])
            }
            #expect(patch.data == original.data)
        }
        let index = try #require(original.lines.firstIndex(of: "PerOctav = 0"))
        for raw in ["1", "-1", "00", "0" + original.newline + "PerOctav = 0"] {
            var rows = original.lines
            rows[index] = "PerOctav = " + raw
            let other = try AlchemyPatch(data: Data(rows.joined(separator: original.newline).utf8))
            #expect(!other.hasSupportedPerformanceOctave)
        }
        for raw in ["0.0", "0.0000", "1.001", "0.000" + original.newline + "PerTime = 0.000"] {
            var rows = original.lines
            rows[row] = "PerTime = " + raw
            let other = try AlchemyPatch(data: Data(rows.joined(separator: original.newline).utf8))
            #expect(other.fields[id] == nil)
        }
    }

    @Test(.enabled(if: directory != nil))
    func allInstalledPerformanceBanks() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin != "user" }
        try #require(entries.count == 458)
        var converted = 0
        var wheelValues = Set<String>()
        for entry in entries {
            let data = try library.read(entry).data
            let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0.isNewline }).map(String.init)
            let bank = try #require(AlchemyFactoryPerformance(lines, installed: true))
            #expect(bank.header["PerCur"] == "0")
            #expect(bank.header["PerOctav"] == "0")
            #expect(bank.header["PerTime"] == "0.000")
            wheelValues.insert(try #require(bank.header["PerModWl"]))
            if lines.contains("SnapUpd = 0") { converted += 1 }
        }
        #expect(converted == 304)
        #expect(wheelValues.count == 22)
    }

    @Test(.enabled(if: directory != nil))
    func performanceRowsMatchExportsAndRejectSubstitution() throws {
        let root = URL(fileURLWithPath: try #require(Self.directory))
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin == "factory" }
        for (title, file) in [("Power Drone", "powerdrone118"), ("Water Jug Smack Bass", "jug118"),
                              ("Dimension Vortex", "vortex118")] {
            let entry = try #require(entries.first { $0.name == title })
            let installed = try AlchemyInstalledPreset(library.read(entry), home: library.home)
            let data = try Data(contentsOf: root.appendingPathComponent(file + ".acp"))
            let patch = try AlchemyPatch(data: data)
            let accepted = installed.matchesControls(in: patch)
            try #require(accepted, "Original export of \(title)")
            let bank = try #require(AlchemyFactoryPerformance(patch.lines, installed: false))
            let reported = try #require(patch.report()["read_only_performance"] as? [String: String])
            #expect(reported == bank.header)
            #expect(reported.count == 5)
            let start = try #require(patch.lines.firstIndex(of: "<perform>"))
            let end = try #require(patch.lines.firstIndex(of: "<filters>"))
            let indices = ((start + 1)..<end).filter { !patch.lines[$0].isEmpty }
            try #require(indices.count == 214)
            for i in indices {
                var changed = patch.lines
                changed[i] += "0"
                let different = AlchemyFactoryPerformance(changed, installed: false) != bank
                #expect(different, "Row \(i) in \(title)")
            }
            var changed = patch.lines
            let volumes = indices.filter { changed[$0].hasPrefix("PerVol = ") }
            try #require(volumes.count == 9)
            changed[volumes[8]] = changed[volumes[8]] == "PerVol = 0.000" ? "PerVol = 1.000" : "PerVol = 0.000"
            let substitute = try AlchemyPatch(data: Data(changed.joined(separator: patch.newline).utf8))
            #expect(!installed.matchesControls(in: substitute))
            changed = patch.lines
            changed[indices[8]] += " "
            #expect(AlchemyFactoryPerformance(changed, installed: false) != bank)
            changed = patch.lines
            changed[try #require(changed.firstIndex(of: "SnapUpd = 1"))] = "SnapUpd = 0"
            #expect(AlchemyFactoryPerformance(changed, installed: false) == nil)
        }
    }
}

extension AlchemyFactoryPerformanceTests {
    private static let corner = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CORNER"]

    @Test(.enabled(if: corner != nil))
    func transformCornerRequiresMatchingSelectionAndEveryOtherRow() throws {
        let directory = URL(fileURLWithPath: try #require(Self.corner))
        func read(_ name: String) throws -> AlchemyPatch {
            try AlchemyPatch(data: Data(contentsOf: directory.appendingPathComponent(name + "118.acp")))
        }
        let start = try read("ps171back")
        let native = try read("pobs171back")
        let keys: Set<String> = ["performance.x", "performance.y"]
        var submitted = start
        try submitted.apply(changes: ["performance.x": 1.0, "performance.y": 0.0])
        let expected = try submitted.expectedTransformSelection(from: start, keys: keys)
        #expect(expected.soundFingerprint == native.soundFingerprint)
        #expect(submitted.soundFingerprint != native.soundFingerprint)
        #expect(try submitted.expectedTransformSelection(from: native, keys: keys).snapshot == submitted.snapshot)
        #expect(try submitted.expectedTransformSelection(from: start, keys: keys.union(["performance.attack"])).snapshot == submitted.snapshot)
        var other = submitted
        try other.apply(changes: ["performance.attack": 0.132])
        #expect(try other.expectedTransformSelection(from: start, keys: keys).soundFingerprint != native.soundFingerprint)
    }
}
