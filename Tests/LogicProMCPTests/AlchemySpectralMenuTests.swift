#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySpectralMenuTests {
    private let first = "source.a.spectral.effect.1."
    private let second = "source.a.spectral.effect.2."
    private let menu = ["Bloom", "Blur", "Cloud", "Freq Shift", "Freq Stretch", "Gate",
                        "Glide", "Metallize", "Shimmer", "Shuffle", "None", "Smear"]

    @Test func menuHasDistinctTypesAndNormalizedDefaults() throws {
        let effects = AlchemyPatch.spectralEffectTypes
        #expect(Set(effects.map(\.name)) == Set(menu))
        #expect(effects.map(\.type).sorted() == Array(0...11))
        for effect in effects {
            #expect(effect.defaults.count == 4)
            for value in effect.defaults {
                _ = try AlchemyPatch.Kind.normalized(4).encode(value, id: effect.name)
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_MENU"] != nil))
    func reproduceBothNativeMenus() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_MENU"])
        func read(_ name: String) throws -> AlchemyPatch {
            let file = URL(fileURLWithPath: path).appendingPathComponent(name + ".acp")
            return try AlchemyPatch(data: Data(contentsOf: file))
        }
        var patch = try read("strumback118")
        for (index, name) in menu.enumerated() {
            let expected = try read("fxname118x\(index + 1)")
            try patch.apply(changes: [first + "type": name, second + "type": name])
            #expect(patch.soundFingerprint == expected.soundFingerprint, "Selected \(name)")
        }
        let original = patch.data
        for value in ["Unknown", "1", "smear", "Bloom "] {
            #expect(throws: Error.self) { try patch.apply(changes: [first + "type": value]) }
            #expect(patch.data == original)
        }
        try patch.apply(changes: [second + "type": "Bloom", second + "parameter.2": 0.1234])
        #expect(patch.fields[first + "type"]?.text == "1")
        #expect(patch.fields[second + "type"]?.text == "4")
        #expect(patch.fields[second + "parameter.2"]?.text == "0.1234")
        try patch.apply(changes: [second + "type": 2])
        #expect(patch.fields[second + "parameter.2"]?.text == "0.1234")
    }
}
#endif
