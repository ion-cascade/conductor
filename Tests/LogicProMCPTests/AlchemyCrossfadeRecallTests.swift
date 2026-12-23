import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyCrossfadeRecallTests {
    private static let directory = ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CROSSFADE_COPIES"]

    @Test(.enabled(if: directory != nil), arguments: [
        ("Contemporary Villain", "m2x94edc9b5825e", "villainControls219", 19),
        ("Girls Choir-Staccato-Da", "m2x1258f9c446a0", "staccatoControls262", 17),
        ("Girls Choir-Staccato-Ee", "m2xe39f2c1b8038", "staccatoControls263", 15),
        ("Girls Choir-Staccato-Pa", "m2x0f4aa10d55d7", "staccatoControls264", 19),
        ("Nitrogen Port", "m2x6ad46d2ba316", "nitrogenControls229", 17),
        ("Traveller In Time", "m2xbf98259cc146", "staccatoControls274", 1),
        ("Scanners", "m2x96007849bc5b", "staccatoControls267", 1),
        ("The Sad Choir", "s154ff33a07f2bc2", "choirPair162", 1),
        ("Arp Psychedelic Chord", "s154cc20863bfc0c", "chord157", 58),
        ("Endless Strummer", "f147f6ee91716cb6", "endless149", 1),
        ("Streaming Strummer", "fade1217raw", "strum138", 1),
        ("Sequential Acoustics", "fade1216raw", "acfix138", 1),
        ("Sequential Acoustic Morphs", "seqraw", "morph138", 1),
        ("Old Vinyl Piano Mallet", "vinylmalletraw", "mallet139", 1),
        ("Ta Ta Arps", "tata132", "arp139", 17),
        ("Pebble Snare", "fade1212raw", "snare139", 1),
        ("Rock Kicks", "fade1213raw", "rock139", 1),
        ("Those Insects", "fade1215raw", "insects139", 1),
        ("Space Pan Flute", "flute133", "flute139", 1),
        ("Organic Android", "fade1211raw", "organic139", 1),
        ("Vocal Percussion", "fade1214raw", "vocal139", 1)
    ])
    func controlsViewKeepsTheFactoryLoop(title: String, baseline: String, stem: String, zone: Int) throws {
        let root = URL(fileURLWithPath: try #require(Self.directory), isDirectory: true)
        let library = AlchemyLibrary()
        let entry = try #require(try library.catalog().first { $0.origin == "factory" && $0.name == title })
        let preset = try AlchemyInstalledPreset(library.read(entry), home: library.home)
        #expect(preset.losesCrossfadeOnReopen)
        let key = "source.a.zone.\(zone).loop_crossfade"
        for leaf in [baseline, stem, stem + "back"] {
            let url = root.appendingPathComponent(leaf + "118.acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: url))
            let result = try AlchemySampleReadback.observe(patch, exportedAt: url)
            let accepted = preset.matches(result)
            #expect(accepted, "Unmatched native copy of \(title)")
            #expect(AlchemyInstalledPreset.losesCrossfadeOnReopen(patch))
            if title == "Space Pan Flute" {
                #expect(patch.fields[key] == nil)
                let start = try #require(patch.lines.firstIndex(of: "<zone>"))
                let section = patch.lines[(start + 1)...].prefix { !$0.hasPrefix("<") }
                #expect(section.contains("ZnFile = "))
                #expect(section.contains("ZnLoopXE = 1"))
            } else {
                #expect(patch.fields[key]?.decoded as? Bool == true)
            }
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
        ("Arp Psychedelic Chord", "s154cc20863bfc0c", 58),
        ("Contemporary Villain", "m2x94edc9b5825e", 19),
        ("Girls Choir-Staccato-Da", "m2x1258f9c446a0", 17),
        ("Girls Choir-Staccato-Ee", "m2xe39f2c1b8038", 15),
        ("Girls Choir-Staccato-Pa", "m2x0f4aa10d55d7", 19),
        ("Nitrogen Port", "m2x6ad46d2ba316", 17),
        ("Traveller In Time", "m2xbf98259cc146", 1),
        ("Scanners", "m2x96007849bc5b", 1),
        ("The Sad Choir", "s154ff33a07f2bc2", 1),
        ("Endless Strummer", "f147f6ee91716cb6", 1),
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
        let loaded = try AlchemySampleReadback.observe(initial, exportedAt: initialURL)
        #expect(candidate.matches(loaded))
        if name == "The Sad Choir" {
            var lines = initial.lines
            let index = try #require(lines.firstIndex(of: "SF1Res = 1.0000 0.0000 1"))
            try #require(index + 4 < lines.count)
            try #require(Array(lines[(index + 1)...(index + 4)]) ==
                ["  Type = 6", "  Id = 10", "  ModMap = 0", "  Depth = 0.2500"])
            lines[index + 4] = "  Depth = 1.0000"
            let reverted = try AlchemyPatch(data: Data(lines.joined(separator: initial.newline).utf8))
            let result = try AlchemySampleReadback.observe(reverted, exportedAt: nil)
            #expect(result.sourceDigests == loaded.sourceDigests)
            #expect(!candidate.matches(result))
        }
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
