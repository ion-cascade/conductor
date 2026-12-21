#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

@Test func installedMediaCoversEveryRevision() {
    let table = AlchemyInstalledMedia.byRevision
    #expect(Set(table.keys) == Set(AlchemyInstalledRevisions.byLocation.values))
    #expect(table.count == 458)
    #expect(table.values.filter { $0 == AlchemyLibrary.digest(Data()) }.count == 18)
    #expect(table.values.allSatisfy { $0.count == 64 && $0.allSatisfy(\.isHexDigit) })
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FIXTURES"] != nil))
func installedMediaRejectsValidReplacementAtSamePath() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Chimes Of Our Life" }
    try #require(entries.count == 1)
    let preset = try library.read(entries[0])
    let folder = "Music/Logic Pro Library.bundle/Samples/Alchemy Samples/"
    let path = folder + "Synth/Single Samples/Wavetables/Harmonic Bells 01.wav"
    let fixture = AlchemySampleReadbackTests()
    try fixture.fixture { home, _, _, _ in
        let manager = FileManager.default
        let copy = home.appendingPathComponent(path)
        try manager.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.copyItem(at: library.home.appendingPathComponent(path), to: copy)
        let original = try AlchemyInstalledPreset(preset, home: home)
        try #require(original.mediaUnchanged())
        try manager.removeItem(at: copy)
        try fixture.audio(copy, changed: true)
        _ = try AlchemySampleReadback.Decoder().audio(copy, factoryWave: true)
        #expect(!original.mediaUnchanged())
        #expect(throws: AlchemySampleReadback.Failure.mismatch) {
            try AlchemyInstalledPreset(preset, home: home)
        }
        try manager.removeItem(at: copy)
        #expect(throws: AlchemySampleReadback.Failure.path) {
            try AlchemyInstalledPreset(preset, home: home)
        }
    }
}
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CHIMES"] != nil))
func installedMediaMatchesChimesExport() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CHIMES"])
    let file = URL(fileURLWithPath: path)
    let patch = try AlchemyPatch(data: Data(contentsOf: file))
    let observed = try AlchemySampleReadback.observe(patch, exportedAt: file)
    let library = AlchemyLibrary()
    let bank = try library.catalog().filter { $0.origin == "factory" && $0.category == "z_Legacy/Arpeggiated" }
    try #require(bank.count > 1)
    var matches = [String]()
    for entry in bank {
        let selected = try library.read(entry)
        let candidate = try AlchemyInstalledPreset(selected, home: library.home)
        if candidate.matches(observed) { matches.append(entry.name) }
    }
    #expect(matches == ["Chimes Of Our Life"])
    print("Arpeggiated presets checked", bank.count)
}
#endif
