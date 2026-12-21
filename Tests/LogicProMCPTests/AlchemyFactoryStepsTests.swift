import Foundation
import Testing
@testable import LogicProMCP

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_STEPS"] != nil))
func factoryStepsInventory() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin != "user" }
    try #require(entries.count == 458)
    var rejected = [String]()
    for entry in entries {
        let preset = try library.read(entry)
        let lines = String(decoding: preset.data, as: UTF8.self)
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        if AlchemyFactorySteps(lines) == nil { rejected.append(entry.name) }
    }
    #expect(rejected.isEmpty, "Rejected \(rejected.count) presets including \(rejected.prefix(5))")
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_STEPS"] != nil))
func factoryStepsMatchIndependentExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FACTORY_STEPS"])
    let root = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    let cases = [
        ("Mud Flats", "wetmud118"), ("Random Phrase", "phrase118"), ("Clockwork Guitar", "clock118"),
        ("Impact Atmosphere", "impact118"), ("Microscopic Wave Machine", "microscopic118"),
        ("Tools Of Construction", "toolsok118"), ("Mystic Stringed Pluck", "stringed118"),
        ("Pluck Me", "pluckme118"), ("Kaleidoscope Skies", "skies118"),
        ("At The Ruins", "ruins118"), ("Crypt Crawlers", "crypt118"),
        ("Atlantean Bells", "bells118"), ("Aquatic Resonator", "resonator118"),
        ("Ashes Of Time", "ashes118"), ("Water Shredder", "water118"), ("Echo Back Bass", "echo118"),
        ("Another Time-Lapse", "Another"), ("Arp Voyage", "Arp"), ("Coal Scuttler", "Coal"),
        ("Beyond Overdrive Lead", "GuitarFields118")
    ]
    for (title, name) in cases {
        let matches = entries.filter { $0.name == title }
        try #require(matches.count == 1)
        let installed = try AlchemyInstalledPreset(library.read(matches[0]), home: library.home)
        var patch = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent(name + ".acp")))
        let accepted = installed.matchesControls(in: patch)
        try #require(accepted, "Unmodified \(title)")
        let crossfade = try #require(patch.fields["morph.ep_crossfade"]?.decoded as? Bool)
        var changedFade = patch
        try changedFade.apply(changes: ["morph.ep_crossfade": !crossfade])
        #expect(!installed.matchesControls(in: changedFade), "Changed crossfade in \(title)")
        if title == "Mystic Stringed Pluck" {
            let substitute = try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent("pluckme118.acp")))
            let substituted = installed.matchesControls(in: substitute)
            #expect(!substituted)
        }
        let source = try #require(patch.fields["arp.source"])
        let value = try #require(source.decoded as? Int)
        var lines = patch.lines
        lines[source.range.lowerBound] = "ArpSourc = \((value + 1) % 5)"
        let changedSource = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
        let acceptedSource = installed.matchesControls(in: changedSource)
        #expect(!acceptedSource, "Changed arpeggiator source in \(title)")
        let key = "sequencer.1.steps.values"
        var row = try #require(patch.fields[key]?.decoded as? [Double])
        row[0] = row[0] == 1 ? 0.75 : 1
        try patch.apply(changes: [key: row])
        #expect(!installed.matchesControls(in: patch), "Changed sequence in \(title)")
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GRAINS"] != nil))
func granularTimingAndPanMatchIndependentExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_GRAINS"])
    let root = URL(fileURLWithPath: path, isDirectory: true)
    func read(_ file: String) throws -> AlchemyPatch {
        try AlchemyPatch(data: Data(contentsOf: root.appendingPathComponent(file + "118.acp")))
    }
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Mud Flats" }
    try #require(entries.count == 1)
    let installed = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
    var patch = try read("wetmud")
    let original = patch.soundFingerprint
    let previous = try read("mud")
    try #require(previous.soundFingerprint == original)
    try #require(installed.matchesControls(in: patch))
    let time = "source.a.granular.random_time"
    let pan = "source.a.granular.random_pan"
    try #require(patch.fields[time]?.decoded as? Double == 0.335)
    try #require(patch.fields[pan]?.decoded as? Double == 0.915)
    try patch.apply(changes: [time: 0])
    #expect(!installed.matchesControls(in: patch))
    try patch.apply(changes: [pan: 0])
    #expect(!installed.matchesControls(in: patch))
    #expect(try read("mudboth").soundFingerprint == patch.soundFingerprint)
    try patch.apply(changes: [time: 0.335])
    #expect(!installed.matchesControls(in: patch))
    try patch.apply(changes: [pan: 0.915])
    #expect(installed.matchesControls(in: patch))
    #expect(patch.soundFingerprint == original)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VORTEX"] != nil))
func factoryStepsRejectChangedPatternRows() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VORTEX"])
    let url = URL(fileURLWithPath: path)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" && $0.name == "Dimension Vortex" }
    try #require(entries.count == 1)
    let installed = try AlchemyInstalledPreset(library.read(entries[0]), home: library.home)
    let patch = try AlchemyPatch(data: Data(contentsOf: url))
    let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
    let matched = installed.matches(native)
    try #require(matched)
    #expect(patch.fields["arp.source"]?.decoded as? Int == 4)
    let keys = patch.fields.keys.filter { $0.hasPrefix("arp.pattern.") }
    try #require(keys.count == 36)
    for bank in 2...5 {
        let prefix = "arp.pattern.\(bank)."
        let rows = keys.filter { $0.hasPrefix(prefix) }
        try #require(rows.count == 9)
        for key in rows {
            var candidate = patch
            if key.hasSuffix(".ties") {
                var ties = try #require(patch.fields[key]?.decoded as? [Bool])
                ties[0].toggle()
                try candidate.apply(changes: [key: ties])
            } else {
                var values = try #require(patch.fields[key]?.decoded as? [Double])
                values[0] = values[0] == 1 ? 0.5 : 1
                try candidate.apply(changes: [key: values])
            }
            let accepted = installed.matchesControls(in: candidate)
            #expect(!accepted, "Accepted modified \(key)")
        }
    }
}
