import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyUnboundRouteTests {
    @Test func unavailableSourcesRetainNativeIDsInParentAndNestedRoutes() throws {
        let text = AlchemyPatchTests().example()
            .replacingOccurrences(of: "  Type = 2\r\n  Id = 0", with: "  Type = 1\r\n  Id = 2")
            .replacingOccurrences(of: "    Type = 6\r\n    Id = 0", with: "    Type = 2\r\n    Id = 1")
        let bytes = Data(text.utf8)
        var patch = try AlchemyPatch(data: bytes)
        let routes = try #require(patch.report()["routes"] as? [[String: Any]])
        let parent = try #require(routes.first)
        let children = try #require(parent["depth_routes"] as? [[String: Any]])
        #expect(parent["source"] as? String == "native.1.2")
        #expect(children.first?["source"] as? String == "native.2.1")
        #expect(patch.availableSources["lfo.1"] != nil)
        for name in ["lfo.3", "native.1.2", "envelope.2", "native.2.1"] {
            #expect(patch.availableSources[name] == nil)
            for action in ["add", "set", "remove"] {
                var request: [String: Any] = ["action": action, "source": name, "destination": "filter.1.cutoff"]
                if action != "remove" { request["depth"] = 0.25 }
                #expect(throws: AlchemyPatch.Failure.self) {
                    try patch.apply(changes: ["routes": [request]])
                }
            }
        }
        for bank in ["lfo", "envelope"] {
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: ["insert_modulators": [bank: 3]])
            }
        }
        #expect(patch.data == bytes)
    }
}
