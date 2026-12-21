import Foundation
import Testing
@testable import LogicProMCP

/// Inspect installed rows directly. The second test uses native Save A Copy As exports.
@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"] != nil))
func alchemyInstalledPairs() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    try #require(entries.count == 456)
    let pairPattern = /[A-Za-z0-9]+ = [0-9]\.[0-9]{4} -?[0-9]\.[0-9]{4}/
    var found = [String: [String]]()
    for entry in entries {
        let file = try library.read(entry)
        let lines = String(decoding: file.data, as: UTF8.self).components(separatedBy: .newlines)
        for line in lines where line.utf8.count <= 64 && line.wholeMatch(of: pairPattern) != nil {
            let key = String(line.prefix { $0 != " " })
            let field = try AlchemyPatch.Field([line], index: 0, key: key, kind: .normalized(4), modulatable: true)
            try #require(field.nativePair?.count == 2)
            try #require(!field.modulatable)
            try #require(field.rendered == [line])
            found[entry.name, default: []].append(key)
        }
    }
    #expect(found == [
        "At The Ruins": ["SStrtch"], "Atlantean Bells": ["SGrDens"],
        "Crypt Crawlers": ["SAmp", "SPan"], "Kaleidoscope Skies": ["SPan"],
        "Aquatic Resonator": ["F1Drive"], "Ashes Of Time": ["F2Cut"],
        "Mystic Stringed Pluck": ["Eq3LoBw"],
    ])
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"] != nil))
func alchemyExportedPairs() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    let cases: [(String, String, [String: [Double]])] = [
        ("At The Ruins", "ruins118", ["source.a.stretch": [0.06, 0.08]]),
        ("Crypt Crawlers", "crypt118", ["source.c.level": [0.405, 0.01], "source.c.pan": [0.5, 0.01]]),
        ("Atlantean Bells", "bells118", ["source.a.granular.density": [0.645, 0.5]]),
        ("Kaleidoscope Skies", "skies118", ["source.a.pan": [0.5, 0.032]]),
        ("Aquatic Resonator", "resonator118", ["filter.1.drive": [0.035, 0.075]]),
        ("Ashes Of Time", "ashes118", ["filter.2.cutoff": [0.995, 0.155]]),
        ("Mystic Stringed Pluck", "stringed118", ["effects.1.1.type_12.Eq3LoBw": [0.135, 0.0033]]),
    ]
    for (title, leaf, pairs) in cases {
        let selection = entries.filter { $0.name == title }
        try #require(selection.count == 1)
        let installed = try AlchemyInstalledPreset(library.read(selection[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        var patch = try AlchemyPatch(data: Data(contentsOf: url))
        let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
        try #require(installed.matches(native))
        #expect(patch.readOnlyPairs == pairs)
        // Remove just the second value. The patch still parses, but the
        // factory comparison must fail independently of any sound pin.
        let pairRows = patch.lines.indices.filter {
            patch.lines[$0].wholeMatch(of: /[A-Za-z0-9]+ = [0-9]\.[0-9]{4} -?[0-9]\.[0-9]{4}/) != nil
        }
        try #require(pairRows.count == pairs.count)
        for row in pairRows {
            var lines = patch.lines
            let split = try #require(lines[row].lastIndex(of: " "))
            lines[row] = String(lines[row][..<split])
            let reduced = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            #expect(reduced.readOnlyPairs.count == pairs.count - 1)
            #expect(!installed.matchesControls(in: reduced))
        }
        for key in pairs.keys {
            #expect(patch.fields[key] == nil)
            #expect(throws: Error.self) { try patch.apply(changes: [key: 0.25, "master.pan": 0.25]) }
            #expect(patch.data == native.patch.data)
        }
        try patch.apply(changes: ["master.pan": 0.25])
        #expect(patch.readOnlyPairs == pairs)
    }
}
