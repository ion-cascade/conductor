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
}
