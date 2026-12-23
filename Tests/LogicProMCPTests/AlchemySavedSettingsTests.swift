import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySavedSettingsTests {
    private static let root = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"]

    @Test(.enabled(if: root != nil))
    func sourceTimingRequiresTheCompleteModernBank() throws {
        let url = URL(fileURLWithPath: try #require(Self.root)).appendingPathComponent("Canonical118.acp")
        var patch = try AlchemyPatch(data: Data(contentsOf: url))
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["source.a.granular.GrTDel": 0.2]) }
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["source.b.end": 0.2]) }
        for source in ["a", "b", "c", "d"] {
            try patch.importSample(url: url.deletingLastPathComponent().appendingPathComponent(source + ".wav"),
                                   frames: 48000, source: source, mode: "granular")
        }
        let data = patch.data
        var changes = [String: Any]()
        var reset = [String: Any]()
        var expected = patch.lines
        for (index, source) in ["a", "b", "c", "d"].enumerated() {
            for (suffix, name, value) in [("End", "end", 0.25), ("GrTDel", "granular.GrTDel", 0.375),
                                          ("GrTInt", "granular.GrTInt", 0.5)] {
                let id = "source." + source + "." + name
                let key = source.uppercased() + "-" + suffix
                let field = try #require(patch.fields[id])
                #expect(!field.modulatable)
                reset[id] = field.decoded
                let v = value + Double(index) * 0.0625
                changes[id] = v
                let row = try #require(expected.firstIndex { $0.hasPrefix(key + " = ") })
                expected[row] = key + " = " + (try AlchemyPatch.Kind.normalized(4).encode(v, id: id))
                for bad in [true, "0.5", -0.1, 1.01, 0.00001] as [Any] {
                    #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: bad, "master.pan": 0.3]) }
                    #expect(patch.data == data)
                }
            }
        }
        try patch.apply(changes: changes)
        #expect(patch.lines == expected)
        try patch.apply(changes: reset)
        #expect(patch.data == data)
        for (key, bad) in [("HasExtraLoopAndTempoParameters", "0"), ("LegacyCRStartEnd", "1"),
                           ("D-GrTDel", "0.12345"), ("A-End", "1.1000"), ("B-GrTInt", "nan")] {
            var lines = patch.lines
            let row = try #require(lines.firstIndex { $0.hasPrefix(key + " = ") })
            lines[row] = key + " = " + bad
            let malformed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            #expect(changes.keys.allSatisfy { malformed.fields[$0] == nil })
        }
    }

    @Test(.enabled(if: root != nil))
    func sourceTempoRequiresFourCanonicalRowsAndEnabledSources() throws {
        let folder = URL(fileURLWithPath: try #require(Self.root))
        var patch = try AlchemyPatch(data: Data(contentsOf: folder.appendingPathComponent("Canonical118.acp")))
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["source.b.SSTempo": 0.25]) }
        let ids = ["a", "b", "c", "d"]
        for source in ids {
            try patch.importSample(url: folder.appendingPathComponent(source + ".wav"),
                                   frames: 48000, source: source, mode: "sampler")
        }
        let original = patch.data
        let values = [0.125, 0.25, 0.5, 0.75]
        var expected = patch.lines
        var changes = [String: Any]()
        for (index, source) in ids.enumerated() {
            let id = "source." + source + ".SSTempo"
            let key = source.uppercased() + "-SSTempo"
            let field = try #require(patch.fields[id])
            #expect(!field.modulatable)
            let row = try #require(expected.firstIndex(of: key + " = 0.00000000"))
            changes[id] = values[index]
            expected[row] = key + " = " + (try AlchemyPatch.Kind.normalized(8).encode(values[index], id: id))
            for bad in [true, "0.5", -0.1, 1.01, 0.000000001] as [Any] {
                #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: bad, "master.pan": 0.3]) }
                #expect(patch.data == original)
            }
        }
        try patch.apply(changes: changes)
        #expect(patch.lines == expected)
        try patch.apply(changes: changes.mapValues { _ in 0.0 })
        #expect(patch.data == original)
        for bad in ["", "D-SSTempo = 1.10000000", "D-SSTempo = 0.00", "D-SSTempo = nan"] {
            var lines = patch.lines
            let row = try #require(lines.firstIndex(of: "D-SSTempo = 0.00000000"))
            lines[row] = bad
            let partial = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            #expect(changes.keys.allSatisfy { partial.fields[$0] == nil })
            #expect(partial.fields["source.a.end"] != nil)
        }
    }

    @Test(.enabled(if: root != nil))
    func savedRowsAreScopedAndPrivate() throws {
        let url = URL(fileURLWithPath: try #require(Self.root)).appendingPathComponent("Canonical118.acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        let report = try #require(patch.report()["read_only_saved_settings"] as? [String: String])
        #expect(report.count == 49)
        #expect(report["RmOctKey"] == "-1")
        #expect(report["D-SSTempo"] == "0.00000000")
        #expect(report["MaxPartials"] == "256")
        func replacing(_ row: String, with text: String) throws -> AlchemyPatch {
            var lines = patch.lines
            let index = try #require(lines.firstIndex(of: row))
            lines[index] = text
            return try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
        }
        for key in ["PrsetLoc", "DataLoc", "UserData"] {
            #expect(report[key] == "empty")
            let changed = try replacing(key + " = ", with: key + " = private/example")
            var expected = report
            expected[key] = "present"
            #expect(changed.savedSettings == expected)
        }
        let original = "A-GrTInt = 0.5000"
        for invalid in ["", "A-GrTInt = 0.50e0", "A-GrTInt = +1", "A-GrTInt = path",
                        original + patch.newline + original] {
            let changed = try replacing(original, with: invalid)
            #expect(changed.savedSettings.isEmpty)
        }
        for key in report.keys {
            var copy = patch
            #expect(throws: AlchemyPatch.Failure.self) { try copy.apply(changes: [key: 1]) }
            #expect(copy.data == patch.data)
        }
    }
}
