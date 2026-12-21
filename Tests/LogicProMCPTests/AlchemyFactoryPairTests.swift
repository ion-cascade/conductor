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
        for key in pairs.keys {
            #expect(patch.fields[key] == nil)
            #expect(throws: Error.self) { try patch.apply(changes: [key: 0.25, "master.pan": 0.25]) }
            #expect(patch.data == native.patch.data)
        }
        try patch.apply(changes: ["master.pan": 0.25])
        #expect(patch.readOnlyPairs == pairs)
    }
}
