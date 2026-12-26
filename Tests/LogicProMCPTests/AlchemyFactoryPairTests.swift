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

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"] != nil))
func pairedSourceMixPreservesTheSecondToken() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"])
    let data = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("crypt118.acp"))
    var patch = try AlchemyPatch(data: data)
    let original = patch.lines
    let level = "source.c.level.primary", pan = "source.c.pan.primary"
    #expect(patch.fields[level]?.decoded as? Double == 0.405)
    #expect(patch.fields[pan]?.decoded as? Double == 0.5)
    for id in [level, pan] {
        #expect(patch.fields[id]?.modulatable == false)
        for bad in [true, "0.4", 0.12345, 1.1, -0.1] as [Any] {
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: bad, "master.pan": 0.1]) }
            #expect(patch.lines == original)
        }
        #expect(throws: AlchemyPatch.Failure.self) {
            try patch.apply(changes: ["routes": [["action": "add", "source": "macro.1", "destination": id, "depth": 1]]])
        }
        #expect(patch.lines == original)
    }
    let a = try #require(original.firstIndex(of: "SAmp = 0.4050 0.0100"))
    let b = try #require(original.firstIndex(of: "SPan = 0.5000 0.0100"))
    var expected = original
    expected[a] = "SAmp = 0.7500 0.0100"
    expected[b] = "SPan = 0.2500 0.0100"
    try patch.apply(changes: [level: 0.75, pan: 0.25])
    #expect(patch.lines == expected)
    #expect(patch.readOnlyPairs["source.c.pan"] == [0.25, 0.01])
    #expect(patch.readOnlyPairs["source.c.level"] == [0.75, 0.01])
    try patch.apply(changes: [level: 0.405, pan: 0.5])
    #expect(patch.data == data)
    for bad in ["0.7500 0.0101", "0.75 0.0100", "1.1000 0.0100", "0.7500 0.0100 1"] {
        var rows = expected
        rows[a] = "SAmp = " + bad
        #expect(throws: AlchemyPatch.Failure.self) {
            try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"] != nil))
func pairedSourceAPreservesTheSecondToken() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"])
    for (leaf, name, key, initial, suffix) in [
        ("skies118", "pan", "SPan", "0.5000", "0.0320"),
        ("bells118", "granular.density", "SGrDens", "0.6450", "0.5000"),
        ("ruins118", "stretch", "SStrtch", "0.0600", "0.0800"),
    ] {
        var data = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent(leaf + ".acp"))
        let id = "source.a." + name + ".primary"
        if leaf == "skies118" {
            var legacy = try AlchemyPatch(data: data)
            #expect(legacy.readOnlyPairs["source.a.pan"] == [0.5, 0.032])
            #expect(legacy.fields[id] == nil)
            #expect(throws: Error.self) { try legacy.apply(changes: [id: 0.25, "master.pan": 0.1]) }
            #expect(legacy.data == data)
            data = Data(String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: "LegSpVol = 1", with: "LegSpVol = 0").utf8)
        }
        var patch = try AlchemyPatch(data: data)
        let original = patch.lines
        let row = try #require(original.firstIndex(of: "\(key) = \(initial) \(suffix)"))
        #expect(patch.fields[id]?.modulatable == false)
        #expect(throws: Error.self) { try patch.apply(changes: [id: 0.12345, "master.pan": 0.1]) }
        #expect(patch.lines == original)
        try patch.apply(changes: [id: 0.25])
        var expected = original
        expected[row] = "\(key) = 0.2500 \(suffix)"
        #expect(patch.lines == expected)
        #expect(patch.fields[id]?.decoded as? Double == 0.25)
        try patch.apply(changes: [id: try #require(Double(initial))])
        #expect(patch.data == data)
        for bad in ["0.2500 0.0101", "0.25 " + suffix, "1.1000 " + suffix, "0.2500 " + suffix + "\n  orphan"] {
            var lines = expected
            lines[row] = key + " = " + bad
            #expect(throws: Error.self) {
                try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            }
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_DRIVE"] != nil))
func pairedResonatorDrive() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_DRIVE"])
    let data = try Data(contentsOf: URL(fileURLWithPath: path))
    var patch = try AlchemyPatch(data: data)
    let id = "filter.1.drive.primary"
    #expect(patch.fields[id]?.decoded as? Double == 0.035)
    #expect(patch.fields[id]?.modulatable == false)
    #expect(patch.fields["filter.1.drive"] == nil)
    let original = patch.lines
    let index = try #require(original.firstIndex(of: "F1Drive = 0.0350 0.0750"))
    for bad in [true, "0.4", 0.12345, 1.1, -0.1] as [Any] {
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: bad, "master.pan": 0.1]) }
        #expect(patch.lines == original)
    }
    #expect(throws: AlchemyPatch.Failure.self) {
        try patch.apply(changes: ["routes": [["action": "add", "source": "macro.1", "destination": id, "depth": 1]]])
    }
    #expect(patch.lines == original)
    var expected = original
    expected[index] = "F1Drive = 0.8500 0.0750"
    try patch.apply(changes: [id: 0.85])
    #expect(patch.lines == expected)
    #expect(patch.readOnlyPairs["filter.1.drive"] == [0.85, 0.075])
    try patch.apply(changes: [id: 0.035])
    #expect(patch.data == data)
    let other = original.map { $0 == "F1Type = 6" ? "F1Type = 4" : $0 }
    let alternate = try AlchemyPatch(data: Data(other.joined(separator: patch.newline).utf8))
    #expect(alternate.fields[id] == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"] != nil))
func pairedAshesCutoff() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"])
    let url = URL(fileURLWithPath: path).appendingPathComponent("ashes118.acp")
    let data = try Data(contentsOf: url)
    var patch = try AlchemyPatch(data: data)
    let id = "filter.2.cutoff.primary"
    #expect(patch.fields[id]?.decoded as? Double == 0.995)
    #expect(patch.fields[id]?.modulatable == false)
    #expect(patch.fields["filter.2.cutoff"] == nil)
    let original = patch.lines
    let index = try #require(original.firstIndex(of: "F2Cut = 0.9950 0.1550"))
    for bad in [true, "0.4", 0.12345, 1.1, -0.1] as [Any] {
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: bad, "filter.2.enabled": true]) }
        #expect(patch.lines == original)
    }
    #expect(throws: AlchemyPatch.Failure.self) {
        try patch.apply(changes: ["routes": [["action": "add", "source": "macro.1", "destination": id, "depth": 1]]])
    }
    #expect(patch.lines == original)
    try patch.apply(changes: ["filter.2.enabled": true])
    var expected = patch.lines
    expected[index] = "F2Cut = 0.2500 0.1550"
    try patch.apply(changes: [id: 0.25])
    #expect(patch.lines == expected)
    #expect(patch.readOnlyPairs["filter.2.cutoff"] == [0.25, 0.155])
    try patch.apply(changes: [id: 0.995, "filter.2.enabled": false])
    #expect(patch.data == data)
    let other = original.map { $0 == "F2Type = 4" ? "F2Type = 6" : $0 }
    let alternate = try AlchemyPatch(data: Data(other.joined(separator: patch.newline).utf8))
    #expect(alternate.fields[id] == nil)
    for value in ["0.2500 0.1551", "0.25 0.1550", "1.1000 0.1550"] {
        var rows = original
        rows[index] = "F2Cut = " + value
        #expect(throws: AlchemyPatch.Failure.self) {
            _ = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
        }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"] != nil))
func pairedStringedLowWidth() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_PAIRS"])
    let url = URL(fileURLWithPath: path).appendingPathComponent("stringed118.acp")
    let data = try Data(contentsOf: url)
    var patch = try AlchemyPatch(data: data)
    let base = "effects.1.1.type_12.Eq3LoBw"
    let id = base + ".primary"
    #expect(patch.fields[id]?.decoded as? Double == 0.135)
    #expect(patch.fields[id]?.modulatable == false)
    #expect(patch.fields[base] == nil)
    let original = patch.lines
    let index = try #require(original.firstIndex(of: "Eq3LoBw = 0.1350 0.0033"))
    for bad in [true, "0.4", 0.12345, 1.1, -0.1] as [Any] {
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: [id: bad, "master.pan": 0.1]) }
        #expect(patch.lines == original)
    }
    #expect(throws: AlchemyPatch.Failure.self) {
        try patch.apply(changes: ["routes": [["action": "add", "source": "macro.1", "destination": id, "depth": 1]]])
    }
    #expect(patch.lines == original)
    var expected = original
    expected[index] = "Eq3LoBw = 0.8500 0.0033"
    try patch.apply(changes: [id: 0.85])
    #expect(patch.lines == expected)
    #expect(patch.readOnlyPairs[base] == [0.85, 0.0033])
    try patch.apply(changes: [id: 0.135])
    #expect(patch.data == data)
    let other = original.map { $0.hasPrefix("SFile = LOGIC_CONTENT/") ? "SFile = " : $0 }
    let alternate = try AlchemyPatch(data: Data(other.joined(separator: patch.newline).utf8))
    #expect(alternate.fields[id] == nil)
    for value in ["0.8500 0.0034", "0.85 0.0033", "1.1000 0.0033"] {
        var rows = original
        rows[index] = "Eq3LoBw = " + value
        #expect(throws: AlchemyPatch.Failure.self) {
            _ = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
        }
    }
}
