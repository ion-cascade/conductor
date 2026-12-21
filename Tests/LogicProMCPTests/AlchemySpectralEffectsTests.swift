#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySpectralEffectsTests {
    private let first = "source.a.spectral.effect.1."
    private let second = "source.a.spectral.effect.2."

    private func patch(_ flags: [String] = ["0"], media: String = "Tone.aaz",
                       extra: [String] = [], omit: String? = nil) throws -> AlchemyPatch {
        let fixture = try AlchemySampleReadbackTests().patch(source: media, zone: media)
        var rows = [String]()
        for line in fixture.lines {
            rows.append(line)
            if line == "<extensions>" { rows += flags.map { "LegacySpectralFX = " + $0 } }
            if line == "<source>" {
                rows += ["SSpE1On = 0", "SSpEfT1 = 0", "SSpE2On = 0", "SSpEfT2 = 0"]
                for index in 1...8 where "SSpEP\(index)" != omit {
                    rows.append("SSpEP\(index) = " + (index <= 4 ? "1.0000" : "0.0000"))
                }
                rows += extra
            }
        }
        return try AlchemyPatch(data: Data(rows.joined(separator: fixture.newline).utf8))
    }

    @Test func incompleteAndLegacySlotsStayOpaque() throws {
        for flags in [[], ["1"], ["0", "0"]] as [[String]] {
            let candidate = try patch(flags)
            #expect(candidate.fields[first + "type"] == nil)
        }
        for candidate in [try patch(extra: ["SSpE3On = 0"]), try patch(extra: ["SSpEP12 = 0.0000"]),
                          try patch(omit: "SSpEP8")] {
            #expect(candidate.fields[first + "enabled"] == nil)
            #expect(candidate.fields[second + "type"] == nil)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VARIABLE"] != nil))
    func alteredSpectralSlotsRejectFactoryIdentity() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VARIABLE"])
        let file = URL(fileURLWithPath: path).appendingPathComponent("stringed118.acp")
        let patch = try AlchemyPatch(data: Data(contentsOf: file))
        let library = AlchemyLibrary()
        let catalog = try library.catalog()
        let entry = try #require(catalog.first { $0.origin == "factory" && $0.name == "Mystic Stringed Pluck" })
        let installed = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        try #require(installed.matchesControls(in: patch))
        let slots = patch.fields.filter { $0.key.contains(".spectral.effect.") }
        try #require(slots.count == 48)
        for (id, field) in slots {
            var lines = patch.lines
            let index = field.range.lowerBound
            let value = id.contains(".parameter.") ? "0.3210" : "1"
            lines[index] = field.key + " = " + value
            let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            #expect(!installed.matchesControls(in: changed), "Changed spectral setting \(id)")
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_STRUMS"] != nil))
    func compareReopenedSpectralPreset() throws {
        let folder = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_STRUMS"])
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.name == "Octave Strums" && $0.origin == "factory" }
        try #require(entries.count == 1)
        let preset = try library.read(entries[0])
        let installed = try AlchemyInstalledPreset(preset, home: library.home)
        let pin = try #require(AlchemyInstalledPreset.measuredSounds[AlchemyLibrary.digest(preset.data)])
        for name in ["strumbase118", "strumdry118"] {
            let file = URL(fileURLWithPath: folder).appendingPathComponent(name + ".acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: file))
            let native = try AlchemySampleReadback.observe(patch, exportedAt: file)
            #expect(installed.matches(native))
            #expect(native.patch.soundFingerprint == pin)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_STRUM_SLOTS"] != nil))
    func independentSlotExportsRetainBothBanks() throws {
        let folder = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_STRUM_SLOTS"])
        func read(_ name: String) throws -> AlchemyPatch {
            let file = URL(fileURLWithPath: folder).appendingPathComponent(name + "118.acp")
            return try AlchemyPatch(data: Data(contentsOf: file))
        }
        var candidate = try read("strumdry")
        for (prefix, parameters, name) in [(first, [0.85, 0.32, 0.74, 0.26], "strumone"),
                                           (second, [0.65, 0.52, 0.38, 0.87], "strumboth")] {
            var changes: [String: Any] = [prefix + "type": 1, prefix + "enabled": true]
            for (index, value) in parameters.enumerated() { changes[prefix + "parameter.\(index + 1)"] = value }
            try candidate.apply(changes: changes)
            #expect(try read(name).soundFingerprint == candidate.soundFingerprint)
        }
        #expect(try read("strumback").soundFingerprint == candidate.soundFingerprint)
        try candidate.apply(changes: [first + "enabled": false])
        #expect(try read("strumtwo").soundFingerprint == candidate.soundFingerprint)
    }

    @Test func namedSelectionExpandsInsideTheBatchLimit() throws {
        let candidate = try patch()
        var changes = Dictionary(uniqueKeysWithValues: (1...122).map { ("other.\($0)", 0 as Any) })
        changes[first + "type"] = "Shimmer"
        let resolved = try candidate.resolvingSpectralEffects(changes)
        #expect(resolved.values.count == 128)
        #expect(resolved.resets.isEmpty)
        changes[second + "type"] = "None"
        #expect(throws: Error.self) { _ = try candidate.resolvingSpectralEffects(changes) }
    }

    @Test func namedSelectionsRespectSlotAndSourceAvailability() throws {
        var candidate = try patch()
        for name in ["None", "Bloom"] {
            #expect(throws: Error.self) { try candidate.apply(changes: [first + "type": name]) }
        }
        try candidate.apply(changes: ["source.a.enabled": true])
        #expect(throws: Error.self) { try candidate.apply(changes: [first + "type": "None"]) }
        try candidate.apply(changes: ["source.a.spectral.enabled": true, first + "type": "Bloom",
                                      first + "parameter.3": 0.1234])
        #expect(candidate.fields[first + "enabled"]?.text == "1")
        #expect(candidate.fields[first + "parameter.2"]?.text == "0.7143")
        #expect(candidate.fields[first + "parameter.3"]?.text == "0.1234")
        let before = candidate.data
        for invalid: [String: Any] in [[first + "type": "None", first + "enabled": true],
                                      [first + "type": "None", first + "parameter.1": 0.1],
                                      [first + "type": "Gate", first + "enabled": false],
                                      [first + "type": "Gate", second + "type": "Unknown"]] {
            #expect(throws: Error.self) { try candidate.apply(changes: invalid) }
            #expect(candidate.data == before)
        }
        try candidate.apply(changes: [first + "type": 3])
        #expect(candidate.fields[first + "parameter.3"]?.text == "0.1234")
        try candidate.apply(changes: [first + "type": "None"])
        #expect(candidate.fields[first + "enabled"]?.text == "0")
        #expect(candidate.fields[first + "parameter.1"]?.text == "0.8000")
        #expect(candidate.fields[first + "parameter.3"]?.text == "0.0000")
        #expect(candidate.fields[second + "parameter.1"]?.text == "0.0000")
    }

    @Test func guardActiveEngineAndIndependentSlots() throws {
        var candidate = try patch()
        let edits: [String: Any] = [first + "type": 1, first + "enabled": true, first + "parameter.1": 0.7]
        #expect(throws: Error.self) { try candidate.apply(changes: edits) }
        try candidate.apply(changes: ["source.a.enabled": true])
        #expect(throws: Error.self) { try candidate.apply(changes: edits) }
        try candidate.apply(changes: ["source.a.spectral.enabled": true])
        let initial = candidate.data
        for invalid: [String: Any] in [[first + "enabled": true], [first + "type": 999],
                                      [second + "parameter.1": 0.2], [first + "type": true]] {
            #expect(throws: Error.self) { try candidate.apply(changes: invalid) }
            #expect(candidate.data == initial)
        }
        try candidate.apply(changes: edits)
        #expect(candidate.fields[second + "parameter.1"]?.text == "0.0000")
        #expect(candidate.fields[first + "parameter.1"]?.text == "0.7000")
        #expect(throws: Error.self) { try candidate.apply(changes: [first + "type": 0]) }
        try candidate.apply(changes: [first + "parameter.1": 1.0])
        try candidate.apply(changes: [first + "enabled": false, first + "type": 0])
        #expect(candidate.data == initial)
        var missing = try patch(media: "Other.wav")
        #expect(throws: Error.self) {
            try missing.apply(changes: ["source.a.enabled": true, "source.a.spectral.enabled": true])
        }
    }
}
#endif
