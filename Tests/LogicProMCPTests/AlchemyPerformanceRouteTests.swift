import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyPerformanceRouteTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PERFORMANCE"]

    @Test(.enabled(if: directory != nil))
    func verifiedNativeSourcesRoundTripWithoutGuessingPanelNames() throws {
        let root = URL(fileURLWithPath: try #require(Self.directory))
        let original = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent("Canonical118.acp")))
        let destination = "source.a.pan"
        func route(_ action: String, _ name: String, _ depth: Double? = nil) -> [String: Any] {
            var entry: [String: Any] = ["source": name, "destination": destination, "action": action]
            if let depth { entry["depth"] = depth }
            return entry
        }
        let ids = (8...15).map { (6, $0) } + [(5, 0), (5, 5), (5, 11)]
        for (type, index) in ids {
            var patch = original
            let raw = "native.\(type).\(index)"
            let source = try #require(patch.availableSources[raw])
            #expect(source == AlchemyPatch.Modulator(type: type, index: index))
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
        for name in ["native.5.00", "native.5.05", "native.5.4", "native.5.6", "native.5.10", "native.5.12", "native.6.7", "native.6.16", "native.6.08", "performance.pad.1.x", "performance.attack"] {
            var patch = original
            #expect(patch.availableSources[name] == nil)
            #expect(throws: AlchemyPatch.Failure.self) {
                try patch.apply(changes: ["routes": [route("add", name, 1)]])
            }
            #expect(patch.data == original.data)
        }
    }

    private static let panDirectory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_NATIVE_PAN"]

    @Test(.enabled(if: panDirectory != nil))
    func nativePanMatchesIndependentLogicExports() throws {
        let root = URL(fileURLWithPath: try #require(Self.panDirectory))
        func copy(_ name: String) throws -> AlchemyPatch {
            let path = root.appendingPathComponent(name + "118.acp")
            return try AlchemyPatch(data: Data(contentsOf: path))
        }
        let original = try copy("base141")
        for (index, label) in [(0, "nativezero"), (11, "nativeeleven")] {
            var patch = original
            let route = ["source": "native.5.\(index)", "destination": "source.a.pan"]
            var addition: [String: Any] = route
            addition["action"] = "add"
            addition["depth"] = 1.0
            try patch.apply(changes: ["routes": [addition]])
            for suffix in ["", "back"] {
                let saved = try copy(label + "141" + suffix)
                #expect(saved.soundFingerprint == patch.soundFingerprint)
            }
            var removal = route
            removal["action"] = "remove"
            try patch.apply(changes: ["routes": [removal]])
            #expect(patch.data == original.data)
        }
        let restored = try copy("restored141")
        #expect(restored.soundFingerprint == original.soundFingerprint)
    }
}
