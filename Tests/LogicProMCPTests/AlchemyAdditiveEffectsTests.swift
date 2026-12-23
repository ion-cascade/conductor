#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyAdditiveEffectsTests {
    private func patch(_ flags: [String], omitLast: Bool = false) throws -> AlchemyPatch {
        let fixture = try AlchemySampleReadbackTests().patch(source: "", zone: "")
        var rows = [String]()
        for line in fixture.lines {
            rows.append(line)
            if line == "<extensions>" { rows.append(contentsOf: flags.map { "NewAdditiveEffects = " + $0 }) }
            if line == "<source>" {
                rows += ["SAdAmpS = ", "SAdPitS = ", "SAdPanS = "]
                for index in 1...3 {
                    rows += ["SAdE\(index)On = 0", "SAdEfT\(index) = 0"]
                }
                for index in 1...(omitLast ? 11 : 12) { rows.append("SAdEP\(index) = 0.0000") }
            }
        }
        var patch = try AlchemyPatch(data: Data(rows.joined(separator: fixture.newline).utf8))
        try patch.apply(changes: ["source.b.enabled": true, "source.b.additive.enabled": true,
                                  "source.c.enabled": true, "source.d.additive.enabled": true,
                                  "source.d.enabled": true])
        try patch.apply(changes: ["source.d.enabled": false])
        return patch
    }

    @Test func reportsOnlyCompleteSlotsOnActiveSources() throws {
        var candidate = try patch(["1"])
        let slots = try #require(candidate.additiveEffectSlots["b"])
        #expect(candidate.additiveEffectSlots.count == 1)
        #expect(slots.count == 3)
        for (n, role) in ["amplitude", "pitch", "pan"].enumerated() {
            let info = try #require(slots[role])
            let prefix = "source.b.additive.effect.\(n + 1)."
            #expect(info["enabled"] as? Bool == false)
            #expect(info["enabled_id"] as? String == prefix + "enabled")
            #expect(info["type_id"] as? String == prefix + "type")
            #expect(info["legacy_shape_id"] as? String == "source.b.additive." + role + "_shape")
            #expect(info["parameter_ids"] as? [String] == (1...4).map { prefix + "parameter.\($0)" })
        }
        try candidate.apply(changes: ["source.b.additive.effect.2.type": 9,
                                      "source.b.additive.effect.2.enabled": true])
        let pitch = try #require(candidate.additiveEffectSlots["b"]?["pitch"])
        #expect(pitch["type"] as? Int == 9)
        #expect(pitch["enabled"] as? Bool == true)
        #expect(try patch(["1"], omitLast: true).additiveEffectSlots["b"]?["pan"] == nil)
        #expect(JSONSerialization.isValidJSONObject(candidate.report()))
    }

    @Test func legacyOrAmbiguousModeNeverAdvertisesNewEffects() throws {
        for flags: [String] in [[], ["0"], ["1", "1"], ["0", "1"], ["unknown"]] {
            #expect(try patch(flags).additiveEffectSlots.isEmpty)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PARTIALS"] != nil))
    func compareIndependentPartialExports() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PARTIALS"])
        func read(_ file: String) throws -> AlchemyPatch {
            let url = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent(file)
            return try AlchemyPatch(data: Data(contentsOf: url))
        }
        var patch = try read("Canonical118.acp")
        try #require(patch.isInitialized)
        try patch.apply(changes: [
            "source.a.oscillator.enabled": false, "source.a.additive.enabled": true,
            "source.a.additive.level": 0.55, "source.a.additive.amplitude": 0.78,
            "source.a.additive.pitch": 0.67, "source.a.additive.pan": 0.81,
            "source.a.additive.amplitude_shape": "OddEven",
            "source.a.additive.pan_shape": "OddEven", "source.a.additive.pitch_shape": "Dbl-Odds"
        ])
        #expect(try read("partialpitch118.acp").soundFingerprint == patch.soundFingerprint)
        try patch.apply(changes: [
            "source.a.additive.amplitude_shape": "Fundamental",
            "source.a.additive.pan_shape": "Unison", "source.a.additive.pitch_shape": "Harmonic"
        ])
        let slots = try #require(patch.additiveEffectSlots["a"])
        let edits: [(String, Int, [Double])] = [
            ("amplitude", 2, [0.33]), ("pan", 15, [0.86, 0.47, 0.3, 0.38]), ("pitch", 9, [0.68, 0.35])
        ]
        for (role, type, values) in edits {
            let slot = try #require(slots[role])
            let typeID = try #require(slot["type_id"] as? String)
            let toggleID = try #require(slot["enabled_id"] as? String)
            let ids = try #require(slot["parameter_ids"] as? [String])
            var changes: [String: Any] = [typeID: type, toggleID: true]
            for (id, value) in zip(ids, values) { changes[id] = value }
            try patch.apply(changes: changes)
        }
        #expect(try read("fxpitch118.acp").soundFingerprint == patch.soundFingerprint)
    }
}
#endif
