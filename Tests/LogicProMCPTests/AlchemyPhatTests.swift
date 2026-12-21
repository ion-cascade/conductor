#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyPhatTests {
    private let compressor = "effects.1.3.type_7.ComPhat"
    private let bass = "effects.1.1.type_8.BEnhPhat"

    private func fixture() throws -> [String] {
        var lines = try AlchemySampleReadbackTests().patch(source: "", zone: "").lines
        lines.append("<effects>")
        for bank in 0..<5 {
            for slot in [1, 3] { lines.append("Slt\(slot)On = " + (bank == 0 ? "1" : "0")) }
        }
        lines += ["NumEffects = 2", "EffectRack = 0", "EffectSlot = 0", "EffectType = 8",
                  "ExtraData = n/a", "AutomatableParams = 2", "NonAutomatableParams = 1",
                  "BEnhAmnt = 0.2950", "BEnhTune = 0.7700", "BEnhPhat = 0.000",
                  "EffectRack = 0", "EffectSlot = 2", "EffectType = 7", "ExtraData = n/a",
                  "AutomatableParams = 2", "NonAutomatableParams = 1",
                  "ComAmnt = 0.4100", "ComRelse = 0.3100", "ComPhat = 1.000", "LegacyMap1 = -1"]
        return lines
    }

    private func parse(_ rows: [String]) throws -> AlchemyPatch {
        try AlchemyPatch(data: Data(rows.joined(separator: "\n").utf8))
    }

    @Test func switchesPreserveOtherSlotAndRefuseNumericValues() throws {
        let lines = try fixture()
        var patch = try parse(lines)
        for (key, flag) in [(bass, false), (compressor, true)] {
            let field = try #require(patch.fields[key])
            #expect(field.decoded as? Bool == flag)
            #expect(!field.modulatable)
            #expect(field.kind.unit == "bool")
            let before = patch.data
            for raw in [1, 0, "1.000", "true"] as [Any] {
                #expect(throws: Error.self) { try patch.apply(changes: [key: raw]) }
                #expect(patch.data == before)
            }
            try patch.apply(changes: [key: !flag])
            var expected = lines
            expected[field.range.lowerBound] = field.key + (flag ? " = 0.000" : " = 1.000")
            #expect(patch.lines == expected)
            try patch.apply(changes: [key: flag])
            #expect(patch.data == before)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
    func installedEffectSwitches() throws {
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin != "user" }
        try #require(entries.count == 458)
        var payloads = 0
        var count = [String: Int]()
        var enabled = [String: Int]()
        for entry in entries {
            let file = try library.read(entry)
            let lines = String(decoding: file.data, as: UTF8.self)
                .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
            let sections = try AlchemyPatch.indexedSections(lines)
            let section = try #require(sections.first { $0.kind == "effects" })
            let payload = section.fields["ExtraData"] ?? []
            #expect(payload.count == (section.fields["EffectRack"]?.count ?? 0))
            #expect(payload.allSatisfy { lines[$0] == "ExtraData = n/a" })
            payloads += payload.count
            if section.fields["ComPhat"] == nil && section.fields["BEnhPhat"] == nil { continue }
            var fields = [String: AlchemyPatch.Field]()
            try AlchemyPatch.bindEffects(lines, section, into: &fields)
            for key in ["ComPhat", "BEnhPhat"] {
                let switches = fields.values.filter { $0.key == key }
                #expect(switches.count == (section.fields[key]?.count ?? 0))
                count[key, default: 0] += switches.count
                enabled[key, default: 0] += switches.filter { $0.decoded as? Bool == true }.count
            }
        }
        #expect(payloads == 1483)
        #expect(count == ["ComPhat": 98, "BEnhPhat": 23])
        #expect(enabled == ["ComPhat": 7, "BEnhPhat": 7])
    }

    private static let exports = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PHAT"]

    @Test(.enabled(if: exports != nil))
    func reopenedSwitchesMatchIndependentLogicCopies() throws {
        let root = URL(fileURLWithPath: try #require(Self.exports), isDirectory: true)
        func read(_ name: String) throws -> AlchemyPatch {
            try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent(name + "118.acp")))
        }
        var patch = try read("thunderraw")
        let initial = patch.soundFingerprint
        let library = AlchemyLibrary()
        let entry = try #require(library.catalog().first { $0.origin == "factory" && $0.name == "Thunder Line" })
        let candidate = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        try #require(candidate.matchesControls(in: patch))
        try #require(patch.fields[bass]?.decoded as? Bool == false)
        try #require(patch.fields[compressor]?.decoded as? Bool == false)
        for (leaf, edits) in [("thunderrawback", [String: Bool]()),
                              ("thunderbassback", [bass: true]),
                              ("thundercompback", [compressor: true]),
                              ("thunderresetback", [bass: false, compressor: false])] {
            if !edits.isEmpty { try patch.apply(changes: edits) }
            let observed = try read(leaf)
            #expect(patch.soundFingerprint == observed.soundFingerprint)
            #expect(candidate.matchesControls(in: observed) == (patch.soundFingerprint == initial))
        }
        #expect(patch.soundFingerprint == initial)
    }

    @Test func rejectsAmbiguousOrTruncatedSwitches() throws {
        let rows = try fixture()
        let i = try #require(rows.firstIndex(of: "BEnhPhat = 0.000"))
        for value in ["BEnhPhat = 1", "BEnhPhat = 0.500", "ComPhat = 0.000", "BEnhPhat = 0.000 0.000 1"] {
            var altered = rows
            altered[i] = value
            #expect(throws: Error.self) { try parse(altered) }
        }
        var missing = rows
        missing.remove(at: i)
        #expect(throws: Error.self) { try parse(missing) }
        var repeated = rows
        repeated.insert(rows[i], at: i)
        #expect(throws: Error.self) { try parse(repeated) }
    }
}
#endif
