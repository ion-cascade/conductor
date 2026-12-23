import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyMIDIExtensionTests {
    private static let path = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_COPIES"]
    private let expected = [
        "MidiMonoMode": "1", "MidiMonoPitchbendRange": "48", "MIDICtrlA": "1", "MIDICtrlB": "3",
        "MIDICtrlC": "73", "MIDICtrlD": "74", "MIDICtrlBipolar": "1", "HasMidiCC74AutoAssignment": "1"
    ]

    @Test(.enabled(if: path != nil))
    func readOnlyMIDIComesFromTheExportAndNeverBecomesAnEdit() throws {
        let directory = URL(fileURLWithPath: try #require(Self.path))
        let data = try Data(contentsOf: directory.appendingPathComponent("Canonical118.acp"))
        var patch = try AlchemyPatch(data: data)
        #expect(patch.report()["read_only_midi_extensions"] as? [String: String] == expected)
        for key in expected.keys {
            #expect(patch.fields[key] == nil)
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [key: 0]) }
            #expect(patch.data == data)
        }

        let index = try #require(patch.lines.firstIndex(of: "MidiMonoPitchbendRange = 48"))
        func altered(_ line: String) throws -> AlchemyPatch {
            var rows = patch.lines
            rows[index] = line
            return try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
        }
        let different = try altered("MidiMonoPitchbendRange = 2")
        var other = expected
        other["MidiMonoPitchbendRange"] = "2"
        #expect(different.report()["read_only_midi_extensions"] as? [String: String] == other)
        #expect(different.soundFingerprint != patch.soundFingerprint)
        for row in ["", "MidiMonoPitchbendRange = -1", "MidiMonoPitchbendRange = 02",
                    "MidiMonoPitchbendRange = 48.0", "MidiMonoPitchbendRange = 48" + patch.newline + "MIDICtrlA = 1"] {
            let result = try altered(row)
            #expect(result.report()["read_only_midi_extensions"] as? [String: String] == [:])
        }
    }

    @Test(.enabled(if: path != nil))
    func bipolarEditsPreserveTheInstanceSettings() throws {
        let directory = URL(fileURLWithPath: try #require(Self.path))
        let data = try Data(contentsOf: directory.appendingPathComponent("Canonical118.acp"))
        let original = try AlchemyPatch(data: data)
        var patch = original
        let id = "midi.controller_bipolar"
        let configuration = try #require(original.midiConfiguration)
        for key in expected.keys {
            var lines = original.lines
            let row = try #require(lines.firstIndex(where: { $0.hasPrefix(key + " = ") }))
            lines[row] = key + " = 0"
            let changed = try AlchemyPatch(data: Data(lines.joined(separator: original.newline).utf8))
            #expect((changed.midiConfiguration == configuration) == (key == "MIDICtrlBipolar"))
            for invalid in ["", key + " = 01", lines[row] + original.newline + lines[row]] {
                lines[row] = invalid
                let malformed = try AlchemyPatch(data: Data(lines.joined(separator: original.newline).utf8))
                #expect(malformed.midiConfiguration == nil)
                #expect(malformed.fields[id] == nil)
            }
        }
        for invalid in [0, 1, "true", "0"] as [Any] {
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: invalid, "master.pan": 0.25]) }
            #expect(patch.data == data)
        }
        try patch.apply(changes: [id: false])
        let expectedData = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "MIDICtrlBipolar = 1", with: "MIDICtrlBipolar = 0")
        #expect(patch.data == Data(expectedData.utf8))
        #expect(patch.midiConfiguration == configuration)
        try patch.apply(changes: [id: true])
        #expect(patch.data == data)
    }
}
