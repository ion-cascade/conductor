#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySavedEffectTests {
    private let compressor = "effects.1.1.type_22"
    private let wave = "effects.1.2.type_23"
    private let setup = ["WSPrRoll": "0.500", "WSPoRoll": "0.500", "WsBipolr": "1.000"]

    private func fixture() throws -> [String] {
        var lines = try AlchemySampleReadbackTests().patch(source: "", zone: "").lines
        lines.append("<effects>")
        for _ in 0..<5 { lines += ["Slt1On = 1", "Slt2On = 1"] }
        lines += ["NumEffects = 3", "EffectRack = 0", "EffectSlot = 0", "EffectType = 22",
                  "ExtraData = n/a", "AutomatableParams = 6", "NonAutomatableParams = 1",
                  "CoPAttck = 0.7179", "CoPRelse = 0.2935", "CoPThrsh = 0.7604", "CoPRatio = 0.6552",
                  "CoPIGain = 0.3714", "CoPOGain = 0.3862", "CoPBasMd = 0.000"]
        for rack in [0, 4] {
            lines += ["EffectRack = \(rack)", "EffectSlot = 1", "EffectType = 23",
                      "ExtraData = n/a", "AutomatableParams = 5", "NonAutomatableParams = 3",
                      "WSMix = 0.0000", "WSPrGain = 0.3374", "WSPrFreq = 0.5037", "WSPoGain = 0.3335",
                      "WSPoFreq = 0.5000", "WSPrRoll = 0.500", "WSPoRoll = 0.500",
                      rack == 0 ? "WsBipolr = 1.000" : "WsBipolr = 0.000"]
        }
        return lines + ["LegacyMap1 = -1"]
    }

    private func parse(_ rows: [String]) throws -> AlchemyPatch {
        try AlchemyPatch(data: Data(rows.joined(separator: "\r\n").utf8))
    }

    @Test func readOnlySettingsStayInTheirRack() throws {
        let lines = try fixture()
        var patch = try parse(lines)
        let saved = try #require(patch.report()["read_only_effect_settings"] as? [String: [String: String]])
        var last = setup
        last["WsBipolr"] = "0.000"
        #expect(saved == [compressor: ["CoPBasMd": "0.000"], wave: setup, "effects.5.2.type_23": last])
        for (slot, settings) in saved {
            for name in settings.keys {
                let key = slot + "." + name
                #expect(patch.fields[key] == nil)
                #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [key: 1.0]) }
                #expect(patch.lines == lines)
            }
        }
        try patch.apply(changes: [wave + ".WSMix": 0.25])
        var expected = lines
        let index = try #require(lines.firstIndex(of: "WSMix = 0.0000"))
        expected[index] = "WSMix = 0.2500"
        #expect(patch.lines == expected)
        #expect(patch.effectSetup.readOnly == saved)
    }

    @Test func malformedSetupCannotBecomeAnAutomationTarget() throws {
        let original = try fixture()
        for (match, replacement) in [
            ("EffectType = 22", "EffectType = 24"), ("AutomatableParams = 6", "AutomatableParams = 7"),
            ("CoPBasMd = 0.000", "CoPBasMd = 0"), ("CoPBasMd = 0.000", "CoPBasMd = 1.001"),
            ("WSPrRoll = 0.500", "WSPoRoll = 0.500"), ("WSPoRoll = 0.500", "WSPoRoll = 0.500 0.000 1"),
            ("WsBipolr = 1.000", "WsBipolr = 1.000\r\n  Type = 1"),
            ("WsBipolr = 1.000", "WsBipolr = 1.000\r\nWsBipolr = 1.000"),
            ("NonAutomatableParams = 3", "NonAutomatableParams = 2")
        ] {
            var lines = original
            let index = try #require(lines.firstIndex(of: match))
            lines[index] = replacement
            #expect(throws: AlchemyPatch.Failure.self) { try parse(lines) }
        }
    }

    private let vectors = [
        "WaveshaperEnvR0S1 = 3 2",
        "0.00000000\t0.49686310\t1.00000000\t",
        "0.00000000\t0.49605194\t1.00000000\t",
        "0.28070265\t0.67131078\t0.50000000\t",
    ]

    @Test func curveEditsRequireTheMatchingRackAndSlot() throws {
        let original = try fixture() + ["<waveshaperenv>"] + vectors
        var patch = try parse(original)
        for (index, axis) in ["positions", "levels", "curves"].enumerated() {
            let id = wave + "." + axis
            let field = try #require(patch.fields[id])
            #expect(!field.modulatable)
            #expect(field.kind.unit == "normalized_points")
            #expect(patch.fields["effects.5.2.type_23." + axis] == nil)
            let before = try #require(field.decoded as? [Double])
            var after = before
            after[1] = 0.25
            try patch.apply(changes: [id: after])
            let changed = zip(patch.lines, original).filter { $0.0 != $0.1 }
            try #require(changed.count == 1)
            #expect(changed.first?.1 == vectors[index + 1])
            try patch.apply(changes: [id: before])
            #expect(patch.lines == original)
        }
        for bad in [[0, 0, 1], [0, 1, 1], [0, 0.5], [0, -0.1, 1], [0, 0.5, 0.9]] as [[Double]] {
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [wave + ".positions": bad]) }
            #expect(patch.lines == original)
        }
        let unrelated = try parse(fixture() + ["<waveshaperenv>"] +
            ["WaveshaperEnvR1S1 = 3 2"] + Array(vectors.dropFirst()))
        #expect(unrelated.fields[wave + ".levels"] == nil)
        let duplicate = try parse(original + ["<waveshaperenv>"] + vectors)
        #expect(duplicate.fields[wave + ".levels"] == nil)
    }

    @Test func setupEditsOnlyTouchTheIdentifiedWaveshaper() throws {
        let original = try fixture() + ["<waveshaperenv>"] + vectors
        var patch = try parse(original)
        let id = wave + "."
        let updates: [String: Any] = [id + "WSPrRoll": 0.75, id + "WSPoRoll": 0.25, id + "WsBipolr": false]
        for key in updates.keys {
            let field = try #require(patch.fields[key])
            #expect(!field.modulatable)
        }
        #expect(patch.effectSetup.readOnly[wave] == nil)
        #expect(patch.effectSetup.readOnly["effects.5.2.type_23"]?["WsBipolr"] == "0.000")
        try patch.apply(changes: updates)
        var expected = original
        let start = try #require(expected.firstIndex(of: "WSPrRoll = 0.500"))
        expected.replaceSubrange(start...(start + 2), with: ["WSPrRoll = 0.750", "WSPoRoll = 0.250", "WsBipolr = 0.000"])
        #expect(patch.lines == expected)
        try patch.apply(changes: [id + "WSPrRoll": 0.5, id + "WSPoRoll": 0.5, id + "WsBipolr": true])
        #expect(patch.lines == original)
        for changes: [String: Any] in [[id + "WsBipolr": 1], [id + "WSPrRoll": 0.1234],
                                      [id + "WSPoRoll": -0.1], ["effects.5.2.type_23.WsBipolr": true]] {
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: changes) }
            #expect(patch.lines == original)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_WAVE_COPIES"] != nil))
    func reproduceIndependentWaveEdits() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_WAVE_COPIES"])
        let root = URL(fileURLWithPath: path)
        var inodes = Set<UInt64>()
        func read(_ stem: String) throws -> AlchemyPatch {
            let url = root.appendingPathComponent(stem + "118.acp")
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let inode = try #require(attrs[.systemFileNumber] as? NSNumber)
            try #require(inodes.insert(inode.uint64Value).inserted)
            return try AlchemyPatch(data: Data(contentsOf: url))
        }
        var patch = try read("w254base")
        let original = patch.soundFingerprint
        let reopened = try read("w254baseback")
        try #require(original == reopened.soundFingerprint)
        var fingerprints: Set<String> = [original]
        let edits: [(String, Any)] = [
            ("levels", [0.0, 0.75, 1.0]), ("positions", [0.0, 0.25, 1.0]),
            ("curves", [0.875, 0.67131078, 0.5]), ("WSPrRoll", 0.75), ("WSPoRoll", 0.25), ("WsBipolr", false),
        ]
        var restore = [String: Any]()
        for (name, value) in edits {
            let key = wave + "." + name
            let field = try #require(reopened.fields[key])
            var changes = restore
            changes[key] = value
            try patch.apply(changes: changes)
            let before = try read("w255" + name)
            let after = try read("w255" + name + "back")
            #expect(before.soundFingerprint == patch.soundFingerprint)
            #expect(after.soundFingerprint == patch.soundFingerprint)
            #expect(fingerprints.insert(patch.soundFingerprint).inserted)
            restore = [key: field.decoded]
        }
        try patch.apply(changes: restore)
        #expect(patch.soundFingerprint == original)
        for suffix in ["", "back"] {
            let reset = try read("w255reset" + suffix)
            #expect(reset.soundFingerprint == original)
            let probe = try read("w255CoPBasMd" + suffix)
            #expect(probe.effectSetup.readOnly[compressor]?["CoPBasMd"] == "1.000")
            #expect(probe.fields[compressor + ".CoPBasMd"] == nil)
        }
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [compressor + ".CoPBasMd": true]) }
        #expect(patch.soundFingerprint == original)
        #expect(inodes.count == 18)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SETUP_COPIES"] != nil))
    func independentDefaultCopies() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SETUP_COPIES"])
        let root = URL(fileURLWithPath: path)
        var files = Set<UInt64>()
        for name in ["default143118.acp", "default143back118.acp"] {
            let url = root.appendingPathComponent(name)
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            let inode = try #require(attrs[.systemFileNumber] as? NSNumber)
            try #require(files.insert(inode.uint64Value).inserted)
            let bytes = try Data(contentsOf: url)
            var patch = try AlchemyPatch(data: bytes)
            let expected = [compressor: ["CoPBasMd": "0.000"]]
            #expect(patch.fields[wave + ".WSPrRoll"]?.decoded as? Double == 0.5)
            #expect(patch.fields[wave + ".WSPoRoll"]?.decoded as? Double == 0.5)
            #expect(patch.fields[wave + ".WsBipolr"]?.decoded as? Bool == true)
            #expect(patch.effectSetup.readOnly == expected)
            #expect(patch.data == bytes)
            try patch.apply(changes: [compressor + ".CoPAttck": 0.125])
            #expect(patch.effectSetup.readOnly == expected)
            let replay = try AlchemyPatch(data: patch.data)
            #expect(replay.effectSetup.readOnly == expected)
        }
    }
}
#endif
