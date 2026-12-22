import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyCrossfadeRecallTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CROSSFADE_COPIES"]

    @Test(.enabled(if: directory != nil), arguments: ["strum138", "acfix138", "morph138"])
    func controlsViewKeepsTheFactoryLoop(stem: String) throws {
        let root = URL(fileURLWithPath: try #require(Self.directory), isDirectory: true)
        let cases = [
            "strum138": ("Streaming Strummer", "fade1217raw"),
            "acfix138": ("Sequential Acoustics", "fade1216raw"),
            "morph138": ("Sequential Acoustic Morphs", "seqraw"),
        ]
        let (title, baseline) = try #require(cases[stem])
        let library = AlchemyLibrary()
        let entry = try #require(try library.catalog().first { $0.origin == "factory" && $0.name == title })
        let preset = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        let expected = try #require(preset.controlsRecallSound)
        #expect(preset.losesCrossfadeOnReopen)
        for key in [baseline, stem, stem + "back"] {
            let url = root.appendingPathComponent(key + "118.acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: url))
            #expect(patch.soundFingerprint == expected)
            #expect(patch.fields["source.a.zone.1.loop_crossfade"]?.decoded as? Bool == true)
            #expect(AlchemyInstalledPreset.losesCrossfadeOnReopen(patch))
        }
    }

    @Test(.enabled(if: directory != nil))
    func emptyFluteZoneStillAffectsRecall() throws {
        let root = URL(fileURLWithPath: try #require(Self.directory))
        let library = AlchemyLibrary()
        let entry = try #require(try library.catalog().first { $0.origin == "factory" && $0.name == "Space Pan Flute" })
        let preset = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        #expect(preset.losesCrossfadeOnReopen)
        let initial = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent("flute133118.acp")))
        let reopened = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent("flute133back118.acp")))
        #expect(AlchemyInstalledPreset.losesCrossfadeOnReopen(initial))
        #expect(!AlchemyInstalledPreset.losesCrossfadeOnReopen(reopened))
        #expect(initial.fields["source.a.zone.1.loop_crossfade"] == nil)
        var rows = initial.lines
        let zone = try #require(rows.firstIndex(of: "<zone>"))
        let next = try #require(rows[(zone + 1)...].firstIndex { $0.hasPrefix("<") })
        let section = rows[(zone + 1)..<next]
        #expect(section.contains("ZnFile = "))
        let flag = try #require(section.firstIndex(of: "ZnLoopXE = 1"))
        rows[flag] = "ZnLoopXE = 0"
        let changed = try AlchemyPatch(data: Data(rows.joined(separator: initial.newline).utf8))
        #expect(changed.soundFingerprint == reopened.soundFingerprint)
    }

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

    @Test(.enabled(if: directory != nil), arguments: [
        ("Organic Android", "fade1211raw", 1),
        ("Pebble Snare", "fade1212raw", 1),
        ("Rock Kicks", "fade1213raw", 1),
        ("Vocal Percussion", "fade1214raw", 1),
        ("Those Insects", "fade1215raw", 1),
        ("Sequential Acoustics", "fade1216raw", 1),
        ("Streaming Strummer", "fade1217raw", 1),
        ("Ta Ta Arps", "tata132", 17)
    ])
    func factoryExportLosesOnlyTheRecordedFlag(name: String, stem: String, zone: Int) throws {
        let root = URL(fileURLWithPath: try #require(Self.directory), isDirectory: true)
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == name }
        try #require(entries.count == 1)
        let file = try library.read(entries[0])
        let candidate = try AlchemyInstalledPreset(file, home: library.home)
        try #require(candidate.losesCrossfadeOnReopen)
        let key = "source.a.zone.\(zone).loop_crossfade"
        let initialURL = root.appendingPathComponent(stem + "118.acp")
        let reopenedURL = root.appendingPathComponent(stem + "back118.acp")
        let initial = try AlchemyPatch(data: Data(contentsOf: initialURL))
        let reopened = try AlchemyPatch(data: Data(contentsOf: reopenedURL))
        try #require(AlchemyInstalledPreset.losesCrossfadeOnReopen(initial))
        let flag = try #require(initial.fields[key])
        try #require(flag.decoded as? Bool == true)
        try #require(reopened.fields[key]?.decoded as? Bool == false)
        var rows = initial.lines
        rows[flag.range.lowerBound] = "ZnLoopXE = 0"
        let changed = try AlchemyPatch(data: Data(rows.joined(separator: initial.newline).utf8))
        #expect(changed.soundFingerprint == reopened.soundFingerprint)
        #expect(!AlchemyInstalledPreset.losesCrossfadeOnReopen(reopened))
        let observed = try AlchemySampleReadback.observe(reopened, exportedAt: reopenedURL)
        #expect(!candidate.matches(observed))
    }
}
