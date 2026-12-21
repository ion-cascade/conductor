import Foundation
import Testing
@testable import LogicProMCP

@Test func factoryCutoffSignaturesKeepOffsetsAndPairs() {
    let signature = AlchemyInstalledPreset.cutoffSignature
    #expect(signature("0.3600") == signature("0.3600 0.0000 1"))
    #expect(signature("0.3560 0.1600 1") == signature("0.3560 0.1600 2"))
    #expect(signature("0.3560 0.1600 1") != signature("0.3560 0.0000 1"))
    #expect(signature("0.9950 0.1550") != signature("0.9950 0.1550 1"))
    #expect(signature("0.9950 0.1550") != signature("0.9950"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func factoryCutoffSubstitutions() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"])
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    let cases = ["Arp Voyage": "Arp", "Coal Scuttler": "Coal", "Another Time-Lapse": "Another"]
    for (title, leaf) in cases {
        let entry = try #require(entries.first { $0.name == title })
        let candidate = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        let file = URL(fileURLWithPath: path).appendingPathComponent(leaf + ".acp")
        let native = try AlchemyPatch(data: Data(contentsOf: file))
        try #require(candidate.matchesControls(in: native))
        var altered = 0
        for (i, row) in native.lines.enumerated() {
            guard let split = row.range(of: " = "),
                  ["F1Cut", "F2Cut", "SF1Cut", "SF2Cut", "SF3Cut"].contains(String(row[..<split.lowerBound]))
            else { continue }
            let value = row[split.upperBound...]
            let next = value.hasPrefix("0.2500") ? "0.7500" : "0.2500"
            var lines = native.lines
            lines[i] = String(row[..<split.upperBound]) + next + String(value.dropFirst(6))
            let patch = try AlchemyPatch(data: Data(lines.joined(separator: native.newline).utf8))
            try #require(!candidate.matchesControls(in: patch))
            altered += 1
        }
        #expect(altered == 14)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_DRIVE_PAIR"] != nil))
func filterDriveReopenedPair() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_DRIVE_PAIR"])
    let dir = URL(fileURLWithPath: path)
    func patch(_ name: String) throws -> AlchemyPatch {
        try AlchemyPatch(data: Data(contentsOf: dir.appendingPathComponent(name + ".acp")))
    }
    let original = try patch("legacyboth118")
    let reopened = try patch("pairboth118")
    let versions = try #require(reopened.report()["filter_versions"] as? [String: Int])
    #expect(versions.count == 14)
    #expect(versions.filter { $0.value == 0 } == ["filter.1": 0, "source.a.filter.1": 0])
    #expect(versions.values.filter { $0 == 1 }.count == 12)
    var edited = original
    try edited.apply(changes: ["filter.1.fat": false, "source.a.filter.1.fat": false,
                               "filter.1.type": 1, "source.a.filter.1.type": 11])
    let baseline = edited.data
    try edited.apply(changes: ["filter.1.drive": 0.44])
    try edited.apply(changes: ["source.a.filter.1.drive": 0.765])
    #expect(edited.soundFingerprint == reopened.soundFingerprint)
    try edited.apply(changes: ["filter.1.drive": 0, "source.a.filter.1.drive": 0])
    #expect(edited.data == baseline)
}
