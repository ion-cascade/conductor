import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyModeIsolationTests {
    // Locate fields by native section order, independently of the MCP field map.
    private func check(_ original: AlchemyPatch, id: String, key: String,
                       ordinal: Int, count: Int, choices: [String]) throws {
        let rows = original.lines.indices.filter { original.lines[$0].hasPrefix(key + " = ") }
        try #require(rows.count == count)
        let row = rows[ordinal]
        let old = String(original.lines[row].dropFirst(key.count + 3))
        try #require(choices.contains(old))
        for value in choices where value != old {
            var patch = original
            try patch.apply(changes: [id: value])
            var expected = original.lines
            expected[row] = key + " = " + value
            let bytes = Data(expected.joined(separator: original.newline).utf8)
            try #require(patch.data == bytes)
            var reopened = try AlchemyPatch(data: bytes)
            let report = reopened.report()
            let values = try #require(report["parameters"] as? [String: Any])
            #expect(values[id] as? String == value)
            try reopened.apply(changes: [id: old])
            #expect(reopened.data == original.data)
        }
    }

    @Test(arguments: ["a", "b", "c", "d"])
    func eachEngineChangesOnlyItsOwnSource(source: String) throws {
        let sources = ["a", "b", "c", "d"]
        let ordinal = try #require(sources.firstIndex(of: source))
        let base = "source." + source + "."
        var patch = try AlchemyPatch(data: Data(AlchemyPatchTests().example().utf8))
        // Populate all four slots so misdirected edits cannot hide behind a disabled peer.
        for slot in sources {
            let url = URL(fileURLWithPath: "/tmp/Conductor-\(slot).wav")
            try patch.importSample(url: url, frames: 96_000, source: slot, mode: "granular")
            try patch.apply(changes: ["source." + slot + ".additive.enabled": true])
        }
        for (engine, key) in [("granular", "SGrMode"), ("additive", "SAdMode")] {
            let id = base + engine + ".mode"
            var active = patch
            if engine == "additive" {
                // A waveform alone cannot supply a resynthesis zone, even
                // when a different slot has its own analysis.
                var rows = patch.lines
                for index in rows.indices where rows[index].hasPrefix("ZnFile = ") {
                    if !rows[index].hasSuffix("-\(source).wav") {
                        rows[index] = rows[index].replacingOccurrences(of: ".wav", with: ".aaz")
                    }
                }
                var missing = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
                let prior = missing.data
                #expect(throws: AlchemyPatch.Failure.self) {
                    try missing.apply(changes: [id: "1", "morph.mode": "3"])
                }
                #expect(missing.data == prior)
                let zone = try #require(rows.firstIndex(of: "ZnFile = /tmp/Conductor-\(source).wav"))
                rows[zone] = "ZnFile = /tmp/Conductor-\(source).aaz"
                active = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
            }
            try check(active, id: id, key: key, ordinal: ordinal, count: 4, choices: ["0", "1"])
            for toggle in [base + "enabled", base + engine + ".enabled"] {
                var candidate = active
                let changes: [String: Any] = [toggle: false, id: "1", "morph.mode": "3"]
                #expect(throws: AlchemyPatch.Failure.self) { try candidate.apply(changes: changes) }
                #expect(candidate.data == active.data)
            }
        }
    }

    @Test func morphAndLinearModesRemainIndependent() throws {
        let patch = try AlchemyPatch(data: Data(AlchemyPatchTests().example().utf8))
        try check(patch, id: "morph.mode", key: "MorAll", ordinal: 0, count: 1,
                  choices: ["0", "1", "2", "3", "4", "5"])
        try check(patch, id: "morph.linear_mode", key: "MorLinMd", ordinal: 0, count: 1,
                  choices: ["0", "1", "2"])
    }
}
