import Foundation
import Testing
@testable import LogicProMCP

extension AlchemyPatchTests {
    @Test func replicatedSourceSelectors() throws {
        let header = (["<source>"] + "ABCD".map { "S\($0)EfxRot = 0" }).joined(separator: "\r\n")
        let input = example().replacingOccurrences(of: "<source>", with: header)
        let original = Data(input.utf8)
        var patch = try AlchemyPatch(data: original)
        let one = "source.a.send_destination"
        let two = "source.b.send_destination"
        for bad: Any in [-1, 9, true, 1.5, "1"] {
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [one: bad]) }
        }
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [one: 1, two: 2]) }
        #expect(patch.data == original)
        for n in 1...8 {
            try patch.apply(changes: [one: n, two: 8 - n, "source.b.enabled": true])
            #expect(patch.lines.filter { $0 == "SAEfxRot = \(n)" }.count == 4)
            #expect(patch.lines.filter { $0 == "SBEfxRot = \(8 - n)" }.count == 4)
            #expect(patch.fields[one]?.decoded as? Int == n)
        }
        try patch.apply(changes: [one: 0])
        try patch.apply(changes: ["source.b.enabled": false])
        #expect(patch.data == original)
        let add: [String: Any] = ["action": "add", "source": "lfo.1",
                                  "destination": "filter.1.cutoff", "depth": 0.75]
        let remove = ["action": "remove", "source": "lfo.1", "destination": "filter.1.cutoff"]
        try patch.apply(changes: [one: 4, "routes": [add]])
        #expect(patch.lines.filter { $0 == "SAEfxRot = 4" }.count == 4)
        try patch.apply(changes: [one: 0, "routes": [remove]])
        #expect(patch.data == original)
        for bad in ["9", "-1", "01", "1.0", "1 0.0000 1"] {
            let invalid = input.replacingOccurrences(of: "SAEfxRot = 0", with: "SAEfxRot = " + bad)
            let unknown = try AlchemyPatch(data: Data(invalid.utf8))
            #expect(unknown.fields[one] == nil)
            #expect(unknown.fields[two] != nil)
        }
        let range = try #require(input.range(of: "SAEfxRot = 0\r\n"))
        for replacement in ["", "SAEfxRot = 1\r\n", "SAEfxRot = 0\r\nSAEfxRot = 0\r\n"] {
            let data = Data(input.replacingCharacters(in: range, with: replacement).utf8)
            var partial = try AlchemyPatch(data: data)
            #expect(partial.fields[one] == nil)
            #expect(partial.fields[two] != nil)
            #expect(throws: AlchemyPatch.Failure.self) { try partial.apply(changes: [one: 1]) }
            #expect(partial.data == data)
        }
    }
}

#if DEBUG
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SEND_COPIES"] != nil))
func sourceSelectorCopiesMatchLogic() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SEND_COPIES"])
    func read(_ label: String) throws -> AlchemyPatch {
        let file = URL(fileURLWithPath: path).appendingPathComponent(label + "118.acp")
        return try AlchemyPatch(data: Data(contentsOf: file))
    }
    var expected = try read("full124")
    var changes: [String: Any] = ["master.volume": 0.25]
    for (index, source) in AlchemyPatch.sourceIDs.enumerated() {
        let id = "source.\(source).send_destination"
        #expect(expected.fields[id]?.decoded as? Int == index + 5)
        changes[id] = index + 1
        if index > 0 { changes["source.\(source).enabled"] = true }
    }
    for (label, delta) in [("full124back", [:]), ("mirror124", ["source.a.send_destination": 0]),
                           ("blend124", changes), ("blend124back", [:])] {
        if !delta.isEmpty { try expected.apply(changes: delta) }
        let actual = try read(label)
        #expect(expected.soundFingerprint == actual.soundFingerprint, "Mismatch at \(label)")
    }
}
#endif
