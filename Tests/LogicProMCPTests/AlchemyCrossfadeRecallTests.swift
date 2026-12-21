import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyCrossfadeRecallTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CROSSFADE_COPIES"]

    @Test(.enabled(if: directory != nil), arguments: ["seq", "vinylmallet"])
    func nativeCopyStillLosesTheFirstFlag(stem: String) throws {
        let root = URL(fileURLWithPath: try #require(Self.directory), isDirectory: true)
        func read(_ name: String) throws -> AlchemyPatch {
            try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent(name + "118.acp")))
        }
        let key = "source.a.zone.1.loop_crossfade"
        let original = try read(stem + "raw")
        let reopened = try read(stem + "rawback")
        let copy = try read(stem + "canon121")
        let copyBack = try read(stem + "canon121back")
        #expect(original.soundFingerprint == copy.soundFingerprint)
        #expect(reopened.soundFingerprint == copyBack.soundFingerprint)
        for patch in [original, copy] {
            #expect(AlchemyInstalledPreset.losesCrossfadeOnReopen(patch))
            let flag = try #require(patch.fields[key])
            #expect(flag.decoded as? Bool == true)
            var rows = patch.lines
            let name = try #require(rows.firstIndex { $0.hasPrefix("Name = ") })
            rows[name] = "Name = Renamed export"
            let renamed = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
            #expect(AlchemyInstalledPreset.losesCrossfadeOnReopen(renamed))
            rows[flag.range.lowerBound] = "ZnLoopXE = 0"
            let changed = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
            #expect(changed.soundFingerprint == reopened.soundFingerprint)
            #expect(!AlchemyInstalledPreset.losesCrossfadeOnReopen(changed))
        }
        for patch in [reopened, copyBack] {
            #expect(patch.fields[key]?.decoded as? Bool == false)
            #expect(!AlchemyInstalledPreset.losesCrossfadeOnReopen(patch))
        }
        // Power Chords also has the flag on with looping off, yet retains it.
        let control = try read("chordsraw")
        #expect(control.fields[key]?.decoded as? Bool == true)
        #expect(!AlchemyInstalledPreset.losesCrossfadeOnReopen(control))
    }
}
