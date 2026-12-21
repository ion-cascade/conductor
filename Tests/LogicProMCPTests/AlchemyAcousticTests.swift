#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

private let acousticKeys = ["AcoQual", "AcoVar", "AcoSize"]
private let acousticPrefix = "effects.1.1.type_11."

private func acousticPatch(_ setup: [String]) throws -> AlchemyPatch {
    let base = try AlchemySampleReadbackTests().patch(source: "", zone: "")
    let controls = """
    AcoHold AcoPreDe AcoWidth AcoGtAm AcoGtAt AcoGtRel AcoTime AcoDiffu AcoEqLoF AcoEqLoG
    AcoEqHiF AcoEqHiG AcoMix AcoDmpLF AcoDmpLA AcoDmpHF AcoDmpHA
    """.split(whereSeparator: { $0.isWhitespace })
    var rows = ["<effects>", "Slt1On = 1"] + Array(repeating: "Slt1On = 0", count: 4)
    rows += ["NumEffects = 1", "EffectRack = 0", "EffectSlot = 0", "EffectType = 11",
             "ExtraData = n/a", "AutomatableParams = 17", "NonAutomatableParams = 3"]
    rows += controls.map { String($0) + " = 0.0000" }
    rows += setup
    var lines = base.lines
    let index = try #require(lines.firstIndex(of: "<extensions>"))
    lines.insert(contentsOf: rows, at: index)
    return try AlchemyPatch(data: Data(lines.joined(separator: base.newline).utf8))
}

@Test func acousticSetupUsesThreeDecimalsWithoutRoutes() throws {
    let setup = ["AcoQual = 1.000", "AcoVar = 0.775", "AcoSize = 1.000"]
    var patch = try acousticPatch(setup)
    let original = patch.data
    for key in acousticKeys {
        let id = acousticPrefix + key
        let field = try #require(patch.fields[id])
        #expect(!field.modulatable)
        for invalid: Any in [true, -0.1, 0.2255, 1.1] {
            #expect(throws: Error.self) { try patch.apply(changes: [id: invalid]) }
            #expect(patch.data == original)
        }
        try patch.apply(changes: [id: 0.225])
        #expect(patch.lines.contains(key + " = 0.225"))
        try patch.apply(changes: [id: field.decoded])
        #expect(patch.data == original)
    }
    for malformed in [Array(setup.reversed()), Array(setup.dropLast()), setup + [setup[1]],
                      ["AcoQual = 2.000"] + setup.dropFirst(), ["AcoQual = 0.300 0.0000 1"] + setup.dropFirst()] {
        #expect(throws: Error.self) { try acousticPatch(Array(malformed)) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_STEPS"] != nil))
func acousticSetupRejectsSubstitutedFactorySettings() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_STEPS"])
    let root = URL(fileURLWithPath: path)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    for (title, file) in [("Aquatic Resonator", "resonator118"), ("Kaleidoscope Skies", "skies118")] {
        let entry = try #require(entries.first { $0.name == title })
        let installed = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        let patch = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent(file + ".acp")))
        try #require(installed.matchesControls(in: patch))
        for key in acousticKeys {
            let id = try #require(patch.fields.keys.first { $0.hasSuffix(".type_11." + key) })
            var copy = patch
            try copy.apply(changes: [id: 0.233])
            #expect(!installed.matchesControls(in: copy))
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ACOUSTIC"] != nil))
func acousticSetupMatchesIndependentExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ACOUSTIC"])
    func read(_ name: String) throws -> AlchemyPatch {
        let url = URL(fileURLWithPath: path).appendingPathComponent(name + ".acp")
        return try AlchemyPatch(data: Data(contentsOf: url))
    }
    var expected = try read("roomfixture118")
    let initial = expected.data
    try expected.apply(changes: [acousticPrefix + "AcoQual": 0.355, acousticPrefix + "AcoVar": 0.045,
                                 acousticPrefix + "AcoSize": 0.235])
    for name in ["roomedit118", "roomback118"] {
        let observed = try read(name)
        #expect(observed.soundFingerprint == expected.soundFingerprint)
    }
    try expected.apply(changes: [acousticPrefix + "AcoQual": 1.0, acousticPrefix + "AcoVar": 0.775,
                                 acousticPrefix + "AcoSize": 1.0])
    #expect(expected.data == initial)
}
#endif
