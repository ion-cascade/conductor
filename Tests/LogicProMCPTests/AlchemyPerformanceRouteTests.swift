import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyPerformanceRouteTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PERFORMANCE"]

    @Test(.enabled(if: directory != nil))
    func verifiedWheelSourcesRoundTripWithoutGuessingPanelNames() throws {
        let root = URL(fileURLWithPath: try #require(Self.directory))
        let original = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent("Canonical118.acp")))
        let destination = "source.a.pan"
        func route(_ action: String, _ name: String, _ depth: Double? = nil) -> [String: Any] {
            var entry: [String: Any] = ["source": name, "destination": destination, "action": action]
            if let depth { entry["depth"] = depth }
            return entry
        }
        for index in 8...15 {
            var patch = original
            let raw = "native.6.\(index)"
            let source = try #require(patch.availableSources[raw])
            #expect(source == AlchemyPatch.Modulator(type: 6, index: index))
            try patch.apply(changes: ["routes": [route("add", raw, 1)]])
            let reread = try AlchemyPatch(data: patch.data)
            let result = try #require(reread.fields[destination]?.routes.first)
            #expect(result.source == source)
            #expect(result.report(destination: destination, sources: reread.availableSources)["source"] as? String == raw)
            let before = patch.data
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: ["routes": [route("set", raw, 0.4), route("remove", raw)]])
            }
            #expect(patch.data == before)
            try patch.apply(changes: ["routes": [route("set", raw, 0.25)]])
            #expect(patch.fields[destination]?.routes.first?.depth == "0.2500")
            try patch.apply(changes: ["routes": [route("remove", raw)]])
            #expect(patch.data == original.data)
        }
        for name in ["native.6.7", "native.6.16", "native.6.08", "performance.pad.1.x", "performance.attack"] {
            var patch = original
            #expect(patch.availableSources[name] == nil)
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: ["routes": [route("add", name, 1)]])
            }
            #expect(patch.data == original.data)
        }
    }
}
