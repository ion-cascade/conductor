import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySavedSettingsTests {
    private static let root = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"]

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
