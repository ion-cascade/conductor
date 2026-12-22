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
        for index in 0...15 {
            var patch = original
            try patch.apply(changes: [key: index])
            var expected = original.lines
            expected[row] = "PerModWl = \(index)"
            #expect(patch.lines == expected)
            #expect(patch.fields[key]?.decoded as? Int == index)
            try patch.apply(changes: [key: 6])
            #expect(patch.data == original.data)
        }
        let invalid: [Any] = [-1, 16, 17, 28, true, 1.5, "1"]
        for value in invalid {
            var patch = original
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: [key: value, "performance.macro.2": 0.5])
            }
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
}
