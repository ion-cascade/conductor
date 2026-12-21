#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyRoundRobinTests {
    private func order(_ numbers: [Any]) -> [String: Any] {
        ["round_robin": ["source": "a", "order": numbers] as [String: Any]]
    }

    private func bank(_ count: Int) throws -> AlchemyPatch {
        let fixture = try AlchemySampleReadbackTests().patch(source: "A.wav", zone: "A.wav")
        var rows = fixture.lines
        let source = try #require(fixture.sections.first { $0.kind == "source" })
        let zone = try #require(fixture.sections.first { $0.kind == "zone" })
        let maps = (0..<count).flatMap { ["<zone>", "ZnFile = sample\($0).wav", "ZnGroup = \($0)",
                                           "ZnLoKey = 0", "ZnHiKey = 127", "ZnLoVel = 1", "ZnHiVel = 127"] }
        rows.replaceSubrange((zone.range.lowerBound - 1)..<zone.range.upperBound, with: maps)
        for key in ["SOn", "SGrOn", "SGrMode", "ZnNum", "GpNum"] {
            let index = try #require(source.fields[key]?.first)
            rows[index] = key + " = " + (key.hasSuffix("Num") ? String(count) : "1")
        }
        let row = try #require(source.fields["GpNum"]?.first)
        let records = (1...count).flatMap { ["GpName = Sample \($0)", "GpTrig = 1", "GpFadTim = 0.000",
                                            "GpPoly = 0", "StNum = 1", "StType = 0", "StLgcOp = 0"] }
        rows.insert(contentsOf: records, at: row + 1)
        return try AlchemyPatch(data: Data(rows.joined(separator: fixture.newline).utf8))
    }

    @Test func advertisesOrderAndReportsOnlyRecognizedMaps() throws {
        let help = try #require(PluginsDispatcher.tool.description)
        for name in ["round_robin_orders", "split_group", "group_index", "merge_groups"] {
            #expect(help.contains(name))
        }
        var patch = try bank(3)
        #expect(patch.roundRobinOrders == ["a": []])
        try patch.apply(changes: order([2, 3, 1]))
        let orders = try #require(patch.report()["round_robin_orders"] as? [String: [Int]])
        #expect(orders == ["a": [2, 3, 1]])
        #expect(JSONSerialization.isValidJSONObject(patch.report()))
    }

    @Test func incompatibleRequestsPreserveOriginalState() throws {
        var patch = try bank(3)
        let original = patch.data
        let invalid: [[String: Any]] = [
            ["round_robin": ["source": "a", "order": [1, 2, 3], "unknown": true] as [String: Any]],
            ["round_robin": ["source": "b", "order": [1, 2, 3]] as [String: Any]],
            ["round_robin": ["order": [1, 2, 3]]], ["round_robin": "a"],
            order([1, 2, 3]).merging(["source.a.granular.mode": "0"]) { _, b in b },
            order([1, 2, 3]).merging(["source.a.enabled": false]) { _, b in b }
        ]
        for arguments in invalid {
            #expect(throws: Error.self) { try patch.apply(changes: arguments) }
            #expect(patch.data == original)
        }
    }

    @Test func orderIsACompletePermutationInPlaybackOrder() throws {
        for numbers in [[2, 1], [2, 3, 1], [4, 2, 1, 3]] {
            var patch = try bank(numbers.count)
            let before = patch.data
            try patch.apply(changes: order(numbers))
            #expect(patch.roundRobinOrders["a"] == numbers)
            let positions = patch.lines.filter { $0.hasPrefix("StRRPos = ") }
            for (i, group) in numbers.enumerated() {
                #expect(positions[group - 1] == "StRRPos = \(i + 1)")
            }
            try patch.apply(changes: order(Array(numbers.reversed())))
            #expect(patch.roundRobinOrders["a"] == Array(numbers.reversed()))
            try patch.apply(changes: order([]))
            #expect(patch.data == before)
        }
    }

    @Test func addingAndMergingGroupsNeverDropsZones() throws {
        var patch = try bank(4)
        let zones = patch.samples
        try patch.apply(changes: ["merge_groups": "a"])
        let original = patch.data
        for number in 2...4 {
            try patch.apply(changes: ["split_group": "a", "source.a.zone.\(number).group_index": number - 1])
            #expect(patch.sampleGroups("a")?.groups == number)
            #expect(patch.samples == zones)
        }
        #expect(throws: Error.self) { try patch.apply(changes: ["split_group": "a"]) }
        try patch.apply(changes: order([4, 1, 3, 2]))
        #expect(throws: Error.self) { try patch.apply(changes: ["merge_groups": "a"]) }
        try patch.apply(changes: order([]))
        try patch.apply(changes: ["merge_groups": "a"])
        #expect(patch.data == original)
    }

    @Test func invalidSequencesAndConditionalGroupsFailAtomically() throws {
        var patch = try bank(2)
        try patch.apply(changes: order([1, 2]))
        let before = patch.data
        for bad in [order([2]), order([1, 2, 3]), order([1, 1]), order([2, 0]), order([2, true]),
                    order([1, 1.5]), order([1, "2"]), ["merge_groups": "a"],
                    ["source.a.group.1.trigger": 2], ["source.a.zone.2.group_index": 0],
                    order([2, 2]).merging(["master.pan": 0.2]) { _, b in b }] {
            #expect(throws: Error.self) { try patch.apply(changes: bad) }
            #expect(patch.data == before)
        }
        let text = String(decoding: before, as: UTF8.self)
        for value in ["StRRPos = 1", "StRRPos = 3", "StRRPos = 02", "StUnknown = 2"] {
            let raw = text.replacingOccurrences(of: "StRRPos = 2", with: value)
            var invalid = try AlchemyPatch(data: Data(raw.utf8))
            #expect(invalid.roundRobinOrders["a"] == nil)
            #expect(throws: Error.self) { try invalid.apply(changes: order([])) }
            #expect(invalid.data == Data(raw.utf8))
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GROUPS"] != nil))
    func independentSamplerExports() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GROUPS"])
        func read(_ name: String) throws -> AlchemyPatch {
            let url = URL(fileURLWithPath: path).appendingPathComponent(name + ".acp")
            let text = try String(contentsOf: url, encoding: .utf8)
                .replacingOccurrences(of: "/" + name + "/", with: "/MEDIA/")
            return try AlchemyPatch(data: Data(text.utf8))
        }
        var first = try read("grprrbase118")
        let second = try read("grprr118out")
        var changes = order([1, 2])
        changes["split_group"] = "a"
        changes["source.a.zone.2.group_index"] = 1
        changes["source.a.zone.2.low_key"] = 44
        changes["source.a.zone.2.key"] = 48
        changes["source.a.zone.1.high_key"] = 60
        try first.apply(changes: changes)
        #expect(first.soundFingerprint == second.soundFingerprint)
    }
}
#endif
