#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySampleGroupTests {
    private let a = "source.a."
    private let split: [String: Any] = [
        "split_group": "a", "source.a.group.1.name": "Attack",
        "source.a.group.1.fade_seconds": 0.1, "source.a.group.1.polyphony": 1,
        "source.a.group.2.name": "Release", "source.a.group.2.trigger": 2,
        "source.a.zone.2.group_index": 1, "source.a.zone.2.key": 48, "source.a.zone.2.low_key": 44
    ]

    private func example() throws -> AlchemyPatch {
        let fixture = try AlchemySampleReadbackTests().patch(source: "A.wav", zone: "A.wav")
        var rows = fixture.lines
        let first = try #require(fixture.sections.first { $0.kind == "source" })
        let zone = try #require(fixture.sections.first { $0.kind == "zone" })
        var added = [String]()
        for n in 0...1 {
            added += ["<zone>", "ZnFile = " + (n == 0 ? "A.wav" : "B.wav"), "ZnGroup = 0",
                      "ZnKey = " + (n == 0 ? "48" : "55"), "ZnLoKey = " + (n == 0 ? "44" : "52"),
                      "ZnHiKey = " + (n == 0 ? "51" : "60"), "ZnLoVel = 1", "ZnHiVel = 127"]
        }
        rows.replaceSubrange((zone.range.lowerBound - 1)..<zone.range.upperBound, with: added)
        for key in ["SOn", "SGrOn", "SGrMode", "ZnNum"] {
            let index = try #require(first.fields[key]?.first)
            rows[index] = key + " = " + (key == "ZnNum" ? "2" : "1")
        }
        let index = try #require(first.fields["GpNum"]?.first)
        rows.insert(contentsOf: ["GpName = Group", "GpTrig = 1", "GpFadTim = 0.000", "GpPoly = 0",
                                 "StNum = 1", "StType = 0", "StLgcOp = 0"], at: index + 1)
        return try AlchemyPatch(data: Data(rows.joined(separator: fixture.newline).utf8))
    }

    @Test func roundTripKeepsMediaAndRequiresAnAttack() throws {
        var patch = try example()
        let original = patch
        try patch.apply(changes: split)
        #expect(patch.samples == original.samples)
        #expect(patch.fields[a + "group.2.trigger"]?.text == "2")
        #expect(patch.fields[a + "zone.2.group_index"]?.text == "1")
        let before = patch.data
        for invalid: [String: Any] in [
            [a + "group.1.trigger": 2], [a + "zone.2.low_key": 52], [a + "zone.2.group_index": 0],
            [a + "group.2.name": "x\nGpPoly = 1"], [a + "group.2.polyphony": true],
            [a + "group.1.fade_seconds": 0.2], [a + "group.1.trigger": 0],
            [a + "zone.1.high_velocity": 60, a + "zone.2.low_velocity": 61],
            [a + "group.1.name": "Muted", a + "enabled": false],
            [a + "group.1.name": "Muted", a + "granular.mode": "0"],
            ["split_group": "a"], ["merge_groups": "a", "split_group": "a"]
        ] {
            #expect(throws: Error.self) { try patch.apply(changes: invalid) }
            #expect(patch.data == before)
        }
        try patch.apply(changes: ["merge_groups": "a", a + "group.1.name": "Group",
                                  a + "group.1.fade_seconds": 0, a + "group.1.polyphony": 0,
                                  a + "zone.2.key": 55, a + "zone.2.low_key": 52])
        #expect(patch.data == original.data)
    }

    @Test func malformedOrConditionalGroupsRemainOpaque() throws {
        let patch = try example()
        let raw = String(decoding: patch.data, as: UTF8.self)
        for (old, new) in [("StType = 0", "StType = 1"), ("GpName = Group", "GpName = Group\nGpName = Extra"),
                           ("GpNum = 1", "GpNum = 2"), ("ZnGroup = 0", "ZnGroup = 1"),
                           ("StLgcOp = 0", "StLgcOp = 0\nStRRPos = 1")] {
            let replacement = new.replacingOccurrences(of: "\n", with: patch.newline)
            var other = try AlchemyPatch(data: Data(raw.replacingOccurrences(of: old, with: replacement).utf8))
            #expect(other.fields[a + "group.1.name"] == nil)
            #expect(throws: Error.self) { try other.apply(changes: split) }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GROUPS"] != nil))
    func reproduceNativePair() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GROUPS"])
        func read(_ name: String) throws -> AlchemyPatch {
            let file = URL(fileURLWithPath: path).appendingPathComponent(name + ".acp")
            let text = try String(contentsOf: file, encoding: .utf8)
                .replacingOccurrences(of: "/" + name + "/", with: "/MEDIA/")
            return try AlchemyPatch(data: Data(text.utf8))
        }
        var patch = try read("grpbase118")
        try patch.apply(changes: split)
        #expect(try read("grpvalid118out").soundFingerprint == patch.soundFingerprint)
    }
}
#endif
