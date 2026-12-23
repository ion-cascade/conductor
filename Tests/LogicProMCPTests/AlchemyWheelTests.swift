import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyWheelTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PERFORMANCE"]

    @Test(.enabled(if: directory != nil))
    func wheelTargetIsOneRowInACompletePerformanceBank() throws {
        let directory = URL(fileURLWithPath: try #require(Self.directory))
        let data = try Data(contentsOf: directory.appendingPathComponent("Canonical118.acp"))
        let original = try AlchemyPatch(data: data)
        let key = "performance.mod_wheel_target"
        let current = try #require(original.fields[key])
        #expect(current.decoded as? Int == 6)
        #expect(!current.modulatable)
        let row = try #require(original.lines.firstIndex(of: "PerModWl = 6"))
        let writable = Array(0...15) + [17]
        #expect(current.kind.choices as? [Int] == writable)
        for index in writable {
            var patch = original
            try patch.apply(changes: [key: index])
            var expected = original.lines
            expected[row] = "PerModWl = \(index)"
            #expect(patch.lines == expected)
            #expect(patch.fields[key]?.decoded as? Int == index)
            try patch.apply(changes: [key: 6])
            #expect(patch.data == original.data)
        }
        let invalid: [Any] = [-1, 16, 18, 20, 22, 28, true, 1.5, "1"]
        for value in invalid {
            var patch = original
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: [key: value, "performance.macro.2": 0.5])
            }
            #expect(patch.data == original.data)
        }
        for index in [18, 19, 21, 23, 24, 25, 26, 27] {
            var rows = original.lines
            rows[row] = "PerModWl = \(index)"
            var patch = try AlchemyPatch(data: Data(rows.joined(separator: original.newline).utf8))
            let field = try #require(patch.fields[key])
            #expect(field.decoded as? Int == index)
            #expect(field.kind.choices as? [Int] == writable)
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [key: index]) }
            #expect(patch.lines == rows)
            try patch.apply(changes: [key: 6])
            #expect(patch.data == original.data)
        }
        for variant in ["PerModWl = 06", "PerModWl = 16", "PerModWl = 29", "PerModWl = 6" + original.newline + "PerModWl = 1",
                        "PerModWl = 6" + original.newline + "PerTime = 0.000"] {
            var rows = original.lines
            rows[row] = variant
            let patch = try AlchemyPatch(data: Data(rows.joined(separator: original.newline).utf8))
            #expect(patch.fields[key] == nil)
            #expect(patch.availableSources["native.6.8"] == nil)
        }
    }

    private static let exports = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_WHEEL_COPIES"]

    @Test(.enabled(if: exports != nil))
    func replaceStoredWheelTargetsInReopenedFactoryCopies() throws {
        let directory = URL(fileURLWithPath: try #require(Self.exports))
        let key = "performance.mod_wheel_target"
        for (index, stem) in [(18, "bx120braw"), (19, "m2x756f1d4ad363"), (21, "staccatoControls267"),
                              (23, "m2x13128b91dd5c"), (24, "m2xbe33b4c8325a"), (25, "m2x0a51eb30fb41"),
                              (26, "m2xa37bad9a1c01"), (27, "m2x64439fbbb30c")] {
            for suffix in ["118.acp", "back118.acp"] {
                let data = try Data(contentsOf: directory.appendingPathComponent(stem + suffix))
                let original = try AlchemyPatch(data: data)
                let field = try #require(original.fields[key])
                #expect(field.decoded as? Int == index)
                let row = try #require(original.lines.firstIndex(of: "PerModWl = \(index)"))
                for replacement in [0, 15, 17] {
                    var patch = original
                    try patch.apply(changes: [key: replacement])
                    var expected = original.lines
                    expected[row] = "PerModWl = \(replacement)"
                    #expect(patch.lines == expected)
                }
            }
        }
    }
}
