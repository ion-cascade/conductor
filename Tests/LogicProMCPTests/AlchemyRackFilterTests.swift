import Foundation
import Testing
@testable import LogicProMCP

extension AlchemyPatchTests {
    @Test func rackFilterSetupIsSlotAndVersionSpecific() throws {
        var rows = ["<effects>"] + Array(repeating: "Slt2On = 1", count: 5)
        rows += ["NumEffects = 2"]
        for rack in [0, 2] {
            rows += ["EffectRack = \(rack)", "EffectSlot = 1", "EffectType = 5", "ExtraData = n/a",
                     "AutomatableParams = 4", "NonAutomatableParams = 3", "FilCut = 0.5000",
                     "FilRes = 0.2000", "FilDrive = 0.0000", "FilMix = 1.0000",
                     "FilType = 4", rack == 0 ? "FilVer = 0.000" : "FilVer = 1.000", "FilFat = 0.000"]
        }
        rows += ["LegacyMap1 = -1", ""]
        let input = example() + rows.joined(separator: "\r\n")
        let original = Data(input.utf8)
        var patch = try AlchemyPatch(data: original)
        let id = "effects.1.2.type_5."
        let other = "effects.3.2.type_5."
        #expect(patch.fields[other + "FilCut"]?.decoded as? Double == 0.5)
        #expect(patch.fields[id + "FilType"]?.modulatable == false)
        #expect(patch.fields[id + "FilFat"] == nil)
        for key in [other + "FilType", other + "FilFat", id + "FilVer"] {
            #expect(patch.fields[key] == nil)
        }
        for (key, invalid) in [(id + "FilType", 17 as Any), (id + "FilFat", true),
                               (id + "FilVer", true), (other + "FilType", 21)] {
            #expect(throws: Error.self) { try patch.apply(changes: [key: invalid, id + "FilRes": 0.9]) }
            #expect(patch.data == original)
        }
        try patch.apply(changes: [id + "FilType": 21])
        var edited = try AlchemyPatch(data: patch.data)
        #expect(edited.fields[id + "FilType"]?.decoded as? Int == 21)
        #expect(edited.fields[id + "FilFat"] == nil)
        try edited.apply(changes: [id + "FilType": 4])
        #expect(edited.data == original)
        let unknown = input.replacingOccurrences(of: "FilType = 4", with: "FilType = 36")
        let preserved = try AlchemyPatch(data: Data(unknown.utf8))
        #expect(preserved.fields[id + "FilType"] == nil)
        #expect(preserved.fields[id + "FilFat"] == nil)
        #expect(preserved.data == Data(unknown.utf8))
        let active = input.replacingOccurrences(of: "FilFat = 0.000", with: "FilFat = 1.000")
        var enabled = try AlchemyPatch(data: Data(active.utf8))
        try enabled.apply(changes: [id + "FilType": 21])
        try enabled.apply(changes: [id + "FilType": 4])
        #expect(enabled.data == Data(active.utf8))
        let malformed = input.replacingOccurrences(of: "FilFat = 0.000", with: "FilFat = 0.500")
        let unreadable = try AlchemyPatch(data: Data(malformed.utf8))
        #expect(unreadable.fields[id + "FilType"] == nil)
        for replacement in ["", "FilFat = 0.000\r\n  Type = 6",
                            "FilFat = 0.000\r\nFilType = 4"] {
            let invalid = input.replacingOccurrences(of: "FilFat = 0.000", with: replacement)
            #expect(throws: Error.self) { try AlchemyPatch(data: Data(invalid.utf8)) }
        }
    }
}
