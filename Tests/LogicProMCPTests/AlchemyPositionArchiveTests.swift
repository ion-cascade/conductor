#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Offline control for #73. Exercise both sides of each archived pair without
/// loading a restricted preset or treating a modified sound as a factory pass.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"] != nil))
func sourceAPositionDepthIsIsolatedAcrossNativeCopies() throws {
    struct Record: Decodable {
        let preset: String
        let sound: String
        let native_exports: [String]
    }
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"])
    let ledgers = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/conductor")
    // Original depth and zero-based route slot, independently read from SPos.
    let cases: [String: (String, Int)] = [
        "Deep Air Patterns": ("0.5035", 0), "Endless Didgeridoo 03": ("0.8750", 0),
        "Ice Piano": ("0.5150", 0), "Nightfall": ("0.6500", 0),
        "Organic Android": ("0.6650", 1), "Struck Metal Drum": ("0.5000", 1),
        "Sweet Flute Pad": ("1.0000", 0), "Watery Bells": ("1.0000", 0),
        "Kaleidoscope Skies": ("1.0000", 0),
    ]
    func change(_ depth: Double) -> [String: Any] {
        let request: [String: Any] = [
            "action": "set", "destination": "source.a.position", "source": "native.5.11", "depth": depth,
        ]
        return ["routes": [request]]
    }
    var seen = Set<String>()
    var hashes = Set<String>()
    for file in ["alchemy-factory-evidence.jsonl", "alchemy-historical-diagnostics.jsonl"] {
        let data = try Data(contentsOf: ledgers.appendingPathComponent(file))
        for line in data.split(separator: 10) {
            let row = try JSONDecoder().decode(Record.self, from: Data(line))
            guard let (depth, slot) = cases[row.preset] else { continue }
            let unique = seen.insert(row.preset).inserted
            try #require(unique && row.native_exports.count == 2)
            for hash in row.native_exports {
                let fresh = hashes.insert(hash).inserted
                try #require(fresh && hash.wholeMatch(of: /[0-9a-f]{64}/) != nil)
                let bytes = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent(hash + ".acp"))
                try #require(AlchemyLibrary.digest(bytes) == hash)
                var patch = try AlchemyPatch(data: bytes)
                try #require(patch.soundFingerprint == row.sound)
                var lines = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\r\n")
                let start = try #require(lines.firstIndex { $0.hasPrefix("SPos = ") })
                let index = start + 4 * (slot + 1)
                try #require(lines.indices.contains(index))
                try #require(Array(lines[(index - 3)..<index]) == ["  Type = 5", "  Id = 11", "  ModMap = 0"])
                let prefix = "  Depth = " + depth
                try #require(lines[index].hasPrefix(prefix))
                lines[index] = "  Depth = 0.0000" + lines[index].dropFirst(prefix.count)
                try patch.apply(changes: change(0))
                #expect(patch.data == Data(lines.joined(separator: "\r\n").utf8))
                var reparsed = try AlchemyPatch(data: patch.data)
                let original = try #require(Double(depth))
                try reparsed.apply(changes: change(original))
                #expect(reparsed.data == bytes)
            }
        }
    }
    #expect(seen == Set(cases.keys))
    #expect(hashes.count == 18)
}
#endif
