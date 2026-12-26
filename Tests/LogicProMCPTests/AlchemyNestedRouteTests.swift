import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyNestedRouteTests {
    private let request: [String: Any] = [
        "action": "set", "destination": "filter.1.cutoff",
        "via": ["envelope.1"], "source": "macro.1", "depth": 0.3125,
    ]

    @Test func depthChangesOnlyTheNamedChildAndRoundTrips() throws {
        let original = AlchemyPatchTests().example()
        var patch = try AlchemyPatch(data: Data(original.utf8))
        try patch.apply(changes: ["routes": [request]])
        let edited = original.replacingOccurrences(of: "    Depth = 0.6700", with: "    Depth = 0.3125")
        #expect(patch.data == Data(edited.utf8))
        let reports = try #require(patch.report()["routes"] as? [[String: Any]])
        let children = try #require(reports.first?["depth_routes"] as? [[String: Any]])
        #expect(children.first?["depth"] as? Double == 0.3125)
        var reset = request
        reset["depth"] = 0.67
        try patch.apply(changes: ["routes": [reset]])
        #expect(patch.data == Data(original.utf8))
    }

    @Test func malformedOrUnboundPathsCannotChangeThePatch() throws {
        let original = Data(AlchemyPatchTests().example().utf8)
        var patch = try AlchemyPatch(data: original)
        let invalid: [(String, Any)] = [
            ("via", [] as [String]), ("via", Array(repeating: "lfo.1", count: 8)),
            ("via", "envelope.1"), ("via", ["lfo.1"]), ("via", ["native.2.0"]),
            ("source", "macro.2"), ("source", "native.6.0"), ("depth", 1.01),
            ("action", "add"), ("action", "remove"), ("unexpected", 0),
        ]
        for (key, value) in invalid {
            var wrong = request
            wrong[key] = value
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [wrong]]) }
        }
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [request, request]]) }
        #expect(patch.data == original)
    }

    @Test func ambiguousParentOrChildRefusesEvenIfOtherRowsDiffer() throws {
        let text = AlchemyPatchTests().example()
        let extra = "\r\n  Type = 2\r\n  Id = 0\r\n  ModMap = 2\r\n  Depth = 0.1250"
        let child = extra.replacingOccurrences(of: "\r\n  ", with: "\r\n    ")
            .replacingOccurrences(of: "Type = 2", with: "Type = 6")
        for (row, addition) in [("F1Cut = 0.0100 0.0000 1", extra), ("  Depth = 0.3300 0.0000 1", child)] {
            let altered = text.replacingOccurrences(of: row, with: String(row.dropLast()) + "2")
                .replacingOccurrences(of: "    Depth = 0.6700", with: "    Depth = 0.6700" + addition)
            var patch = try AlchemyPatch(data: Data(altered.utf8))
            #expect(throws: AlchemyPatch.Failure.routeConflict("filter.1.cutoff")) {
                try patch.apply(changes: ["routes": [request]])
            }
            #expect(patch.data == Data(altered.utf8))
        }
    }
}
