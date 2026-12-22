import Foundation
import Testing
@testable import LogicProMCP

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MARKERS"] != nil))
func alchemyLongMarkerExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MARKERS"])
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    for (name, leaf) in [("Aquaponics", "aqua118"), ("At The Ruins", "ruins118")] {
        let matches = entries.filter { $0.name == name }
        try #require(matches.count == 1)
        let candidate = try AlchemyInstalledPreset(library.read(matches[0]), home: library.home)
        let url = directory.appendingPathComponent(leaf + ".acp")
        var patch = try AlchemyPatch(data: Data(contentsOf: url))
        let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
        try #require(candidate.matches(native))
        if name == "At The Ruins" {
            let pair = "SStrtch = 0.0600 0.0800"
            let index = try #require(patch.lines.firstIndex(of: pair))
            #expect(patch.fields["source.a.stretch"] == nil)
            #expect(patch.fields["source.b.stretch"] != nil)
            #expect(throws: Error.self) { try patch.apply(changes: ["source.a.stretch": 0.5]) }
            try patch.apply(changes: ["master.pan": 0.25])
            #expect(patch.lines[index] == pair)
            for bad in ["SStrtch = 0.0600 0.0801", pair + patch.newline + "  Id = 1"] {
                var rows = patch.lines
                rows[index] = bad
                #expect(throws: Error.self) { _ = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8)) }
            }
        }
    }
}

@Test func alchemyMarkerProjectionUsesLoopIndices() throws {
    let rows = ["ZnFile = ", "ZnLoopE = 5", "ZnLoopS = 2"]
    let old = rows + ["ZnWarpMk = 7 1", "0 1 2 3 4 5 6", "0 0 0 0 0 0 0", "ZnSlceMk = 0 1", "", ""]
    let fresh = rows + ["ZnWarpMk = 4 1", "0 2 5 6", "0 0 0 0", "ZnSlceMk = 7 1", "0 1 2 3 4 5 6", "0 0 0 0 0 0 0"]
    let expected = try #require(AlchemyFactoryMarkers(old))
    let native = try #require(AlchemyFactoryMarkers(fresh))
    #expect(expected.matches(native))
    #expect(native.matches(native))
    for (index, change) in [(4, "0 2 3 6"), (7, "0 1 2 3.5 4 5 6"), (8, "0 1 0 0 0 0 0")] {
        var changed = fresh
        changed[index] = change
        let altered = try #require(AlchemyFactoryMarkers(changed))
        #expect(!expected.matches(altered))
    }
    for value in ["0 2 5", "0 nan 5 6", "0 2 infinity 6", "0 5 2 6", "-1 2 5 6"] {
        var invalid = fresh
        invalid[4] = value
        #expect(AlchemyFactoryMarkers(invalid) == nil)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MARKERS"] != nil))
func alchemyInstalledMarkerInventory() throws {
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin != "user" }
    try #require(entries.count == AlchemyInstalledRevisions.byLocation.count)
    var total = 0, extended = 0
    var fivePointPresets = 0, morphPresets = 0, morphZones = 0
    var measuredMorphs = Set<String>()
    var longest = [String: Int]()
    for entry in entries {
        let file = try library.read(entry)
        let text = try #require(String(data: file.data, encoding: .utf8))
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let markers = try #require(AlchemyFactoryMarkers(lines))
        if entry.origin == "factory" {
            let fivePoints = markers.zones.allSatisfy { $0.warp.times.count == 5 }
            if fivePoints { fivePointPresets += 1 }
            if lines.contains("MorAll = 3") {
                #expect(fivePoints)
                morphPresets += 1
                morphZones += markers.zones.count
                if AlchemyInstalledPreset.measuredSounds[AlchemyLibrary.digest(file.data)] != nil {
                    measuredMorphs.insert(entry.name)
                }
            }
        }
        for zone in markers.zones {
            if entry.origin == "factory" {
                try #require(zone.slices.times.isEmpty)
                try #require(zone.start > 0 && zone.start < zone.end && zone.end < zone.warp.times.count - 1)
                total += 1
                if zone.warp.times.count > 5 { extended += 1 }
                if zone.warp.times.count > 88 {
                    try #require(zone.warp.times.count == 507)
                    longest[entry.name, default: 0] += 1
                }
            } else {
                try #require(!zone.slices.times.isEmpty)
            }
        }
    }
    #expect(fivePointPresets == 395)
    #expect(morphPresets == 23)
    #expect(morphZones == 671)
    #expect(measuredMorphs == ["Prismatic Bell", "90s Luscious Pad", "Liquid Chaos", "Waves of Enlightenment",
                               "Unstoppable Loop", "Oceanic Interference", "Icarus", "Living History",
                               "The Retreat", "Weather Pipes", "Ebb and Flow",
                               "Through the Void",
                               "Dust of Yesteryear",
                               "Art Shimmer", "Crow Girls",
                               "Plucked Into Echoes",
                               "Power Chords",
                               "The Rhythms",
                               "Strange Stringed Thing",
                               "Clockwork Grooves",
                               "Anastacia Phrase Morphs"])
    #expect(total == 9962)
    #expect(extended == 1199)
    #expect(longest == ["Sweet Bell": 29, "Pluck Me": 29])
}

@Test func alchemyMarkerSnapRequiresZoneRateAndNearbyFrame() throws {
    let rows = ["ZnFile = test.wav", "ZnLoopE = 2", "ZnLoopS = 1"]
    func tables(_ start: Double, _ end: Double, legacy: Bool = false) -> [String] {
        let values = ["0 \(start) \(end) 3", "0 0 0 0"]
        return rows + ["ZnWarpMk = 4 1"] + values + (legacy ? ["ZnSlceMk = 0 1", "", ""] : ["ZnSlceMk = 4 1"] + values)
    }
    let source = tables(1, 2, legacy: true)
    let installed = try #require(AlchemyFactoryMarkers(source + source))
    let fixed = tables(1, 2)
    let rate = 44100.0
    let snapped = try #require(AlchemyFactoryMarkers(fixed + tables(1 - 1 / rate, 2 + 1 / rate)))
    #expect(installed.matches(snapped, rates: [48000, rate]))
    #expect(!installed.matches(snapped, rates: [rate, 48000]))
    #expect(!installed.matches(snapped, rates: [rate]))
    #expect(!installed.matches(snapped, rates: [rate, nil]))
    #expect(!installed.matches(snapped))
    for (start, end) in [(1.0, 2.25), (1.0, 2 + 0.5 / rate), (1.0, 2 + 3 / rate),
                         (1.0, 2 - 1 / rate), (1 + 2 / rate, 2.0)] {
        let altered = try #require(AlchemyFactoryMarkers(fixed + tables(start, end)))
        #expect(!installed.matches(altered, rates: [rate, rate]))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FRAME_EXPORTS"] != nil))
func alchemyMarkerFrameExports() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_FRAME_EXPORTS"])
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    for (title, file) in [("Blacksmith", "blacksmith118.acp"), ("Musical Box", "musicalbox118.acp")] {
        let selection = entries.filter { $0.name == title }
        try #require(selection.count == 1)
        let preset = try library.read(selection[0])
        let candidate = try AlchemyInstalledPreset(preset, home: library.home)
        let rows = String(decoding: preset.data, as: UTF8.self)
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let installed = try #require(AlchemyFactoryMarkers(rows))
        let url = folder.appendingPathComponent(file)
        let patch = try AlchemyPatch(data: Data(contentsOf: url))
        let original = try AlchemySampleReadback.observe(patch, exportedAt: url)
        try #require(candidate.matches(original))

        // Preserve the link between both native tables. Move the start
        // time earlier by four frames, keeping the rows sorted.
        let markers = try #require(AlchemyFactoryMarkers(patch.lines))
        try #require(markers.zones.count == installed.zones.count)
        var expanded = 0
        for (old, new) in zip(installed.zones, markers.zones) {
            let start = old.warp.times[old.start], end = old.warp.times[old.end]
            if start == new.warp.times[1] && end == new.warp.times[2] { continue }
            try #require(start == end)
            let frame = (start * 44100).rounded(.down)
            #expect(abs(new.warp.times[1] * 44100 - frame) < 1e-7)
            #expect(abs(new.warp.times[2] * 44100 - (frame + 1)) < 1e-7)
            expanded += 1
        }
        #expect(expanded == (title == "Blacksmith" ? 1 : 10))
        let files = patch.lines.filter { $0.hasPrefix("ZnFile = ") }
        let index = try #require(files.firstIndex { $0.contains("LOGIC_CONTENT/") })
        let zone = markers.zones[index]
        let adjusted = zone.warp.times[1] - 4.0 / 44100
        try #require(adjusted > zone.slices.times[zone.start - 1])
        var lines = patch.lines
        for (header, column) in [("ZnWarpMk = ", 1), ("ZnSlceMk = ", zone.start)] {
            let rows = lines.indices.filter { lines[$0].hasPrefix(header) }
            try #require(rows.count == markers.zones.count)
            let row = rows[index] + 1
            var values = lines[row].components(separatedBy: "\t")
            try #require(values.indices.contains(column))
            values[column] = String(adjusted)
            lines[row] = values.joined(separator: "\t")
        }
        let moved = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
        let changed = try #require(AlchemyFactoryMarkers(moved.lines))
        #expect(changed.zones[index].warp.times[1] == adjusted)
        #expect(changed.zones[index].slices.times[zone.start] == adjusted)
        #expect(!candidate.matchesControls(in: moved))

        // A cutoff substitution must now fail the control check as well.
        var control = patch.lines
        let cutoff = try #require(control.firstIndex { $0.hasPrefix("F1Cut = ") })
        let cells = control[cutoff].components(separatedBy: " ")
        let value = try #require(Double(cells[2]))
        control[cutoff] = (["F1Cut", "=", value < 0.5 ? "0.7500" : "0.2500"] + cells.dropFirst(3)).joined(separator: " ")
        let changedPatch = try AlchemyPatch(data: Data(control.joined(separator: patch.newline).utf8))
        try #require(!candidate.matchesControls(in: changedPatch))
        try #require(changedPatch.soundFingerprint != patch.soundFingerprint)
        let copy = scratch.appendingPathComponent(file)
        try changedPatch.data.write(to: copy, options: .withoutOverwriting)
        let changedSound = try AlchemySampleReadback.observe(changedPatch, exportedAt: copy)
        #expect(changedSound.sourceDigests == original.sourceDigests)
        #expect(!candidate.matches(changedSound))
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MORPH_MARKERS"] != nil))
func alchemyMorphMarkerCopies() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MORPH_MARKERS"])
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    let library = AlchemyLibrary()
    let entries = try library.catalog().filter { $0.origin == "factory" }
    for (name, count, files) in [
        ("Chrysalis", 43, ["chrys136118", "chrys136back118"]),
        ("Plucked Then Bowed Guitar", 32, ["pluck136118", "pluck136back118"]),
        ("Through the Void", 17, ["voidraw118", "voidrawback118"]),
        ("Dust of Yesteryear", 4, ["dustraw118", "dustrawback118"]),
        ("Art Shimmer", 4, ["artshimmerraw118", "artshimmerrawback118"]),
        ("Crow Girls", 22, ["crowraw118", "crowrawback118"]),
        ("Plucked Into Echoes", 16, ["pechoesraw118", "pechoesrawback118"]),
        ("Power Chords", 170, ["chordsraw118", "chordsrawback118"]),
        ("The Rhythms", 85, ["rhythmsraw118", "rhythmsrawback118"]),
        ("Strange Stringed Thing", 63, ["stringthingraw118", "stringthingrawback118"]),
        ("Clockwork Grooves", 25, ["clockgroovesraw118", "clockgroovesrawback118"]),
        ("Anastacia Phrase Morphs", 111, ["anastaciaraw118", "anastaciarawback118"]),
        ("The Retreat", 4, ["retreatraw118", "retreatrawback118"]),
        ("Weather Pipes", 4, ["weatherraw118", "weatherrawback118"]),
        ("Ebb and Flow", 36, ["ebbraw118", "ebbrawback118"]),
        ("Living History", 33, ["livinghistoryraw118", "livinghistoryrawback118"]),
        ("Icarus", 4, ["icarusraw118", "icarusrawback118"]),
        ("Oceanic Interference", 17, ["oceanicraw118", "oceanicrawback118"]),
        ("Unstoppable Loop", 4, ["unstoppableraw118", "unstoppablerawback118"]),
        ("Liquid Chaos", 4, ["liquidraw118", "liquidrawback118"]),
        ("Old Vinyl Piano Mallet", 15, ["vinylmalletraw118", "vinylmalletrawback118"]),
        ("Sequential Acoustic Morphs", 4, ["seqraw118", "seqrawback118"]),
        ("Waves of Enlightenment", 4, ["wavesraw118", "wavesrawback118"]),
        ("90s Luscious Pad", 4, ["padmorph118", "padmorphback118"]),
        ("Prismatic Bell", 21, ["bellrefusal118", "bellafter118"])
    ] {
        let entry = try #require(entries.first { $0.name == name })
        let file = try library.read(entry)
        let candidate = try AlchemyInstalledPreset(file, home: library.home)
        let rows = String(decoding: file.data, as: UTF8.self)
            .split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).map(String.init)
        let source = try #require(AlchemyFactoryMarkers(rows))
        try #require(source.zones.count == count)
        for leaf in files {
            let url = folder.appendingPathComponent(leaf + ".acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: url))
            let result = try AlchemySampleReadback.observe(patch, exportedAt: url)
            let native = try #require(AlchemyFactoryMarkers(patch.lines))
            try #require(native.zones.count == count)
            for (index, pair) in zip(source.zones, native.zones).enumerated() {
                let (before, after) = pair
                if name == "Old Vinyl Piano Mallet" && index < 13 {
                    var expected = before.warp.times
                    expected[2] = floor(expected[2] * 44100) / 44100
                    expected[3] = ceil(expected[3] * 44100) / 44100
                    #expect(after.warp.times == expected)
                    #expect(before.warp.offsets == after.warp.offsets)
                } else if name == "Icarus" || name == "Crow Girls" {
                    let frames: [(Int, Int)] = name == "Icarus" ? [
                        (179712, 516098), (169728, 371714), (198144, 575235), (172800, 518081)
                    ] : [
                        (54086, 206013), (41387, 211412), (45917, 183517), (57797, 184919),
                        (48988, 156223), (75674, 188912), (68252, 202204), (58467, 211459),
                        (56111, 149782), (64615, 171599), (57491, 165935), (68332, 188868),
                        (153273, 204217), (67758, 157484), (81769, 190122), (58102, 177546),
                        (55104, 184783), (82680, 182642), (63044, 154140), (83284, 204497),
                        (64774, 361153), (318006, 1736788)
                    ]
                    try #require(frames.count == count && before.warp.times.count == 5)
                    var expected = before.warp.times
                    expected[2] = Double(frames[index].0) / 44100
                    expected[3] = Double(frames[index].1) / 44100
                    #expect(after.warp.times == expected)
                    #expect(before.warp.offsets == after.warp.offsets)
                } else {
                    #expect(before.warp == after.warp)
                }
                #expect(before.slices.times.isEmpty)
                #expect(after.slices.times.count == 4)
            }
            if ["Power Chords", "The Rhythms", "Plucked Then Bowed Guitar", "Chrysalis"].contains(name) {
                let index = try #require(patch.lines.firstIndex(of: "F2Res = 1.0000"))
                var lines = patch.lines
                lines[index] = "F2Res = 0.0000"
                let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(!candidate.matchesControls(in: changed))
            }
            if name == "Icarus" {
                // The v166 migration changes both the resonance and its
                // modulation depth. Neither change alone is sufficient.
                let index = try #require(patch.lines.firstIndex(of: "F2Res = 1.0000 0.0000 1"))
                try #require(patch.lines.count > index + 4)
                try #require(patch.lines[index + 4] == "  Depth = 0.2500")
                for (offset, replacement) in [(0, "F2Res = 0.0000 0.0000 1"), (4, "  Depth = 1.0000")] {
                    var lines = patch.lines
                    lines[index + offset] = replacement
                    let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                    #expect(!candidate.matchesControls(in: changed))
                }
            }
            if name == "Living History" {
                let times = native.zones[0].slices.times
                let frames = [0, 242888, 282310, 282311]
                let expected = frames.map { Double($0) / 44100 }
                #expect(times == expected)
            }
            if name == "Oceanic Interference" {
                // Source A uses 44.1 kHz CAF regions. Source C has 48 kHz WAV
                // loops with inclusive ends. The project rate is not a proxy.
                for (index, rate, frames) in [(0, 44100.0, [0, 135548, 273113, 286632]),
                                              (7, 48000.0, [0, 244902, 382103, 382105])] {
                    let times = native.zones[index].slices.times
                    #expect(times.count == frames.count)
                    for (time, frame) in zip(times, frames) {
                        #expect(abs(time * rate - Double(frame)) < 1e-7)
                    }
                }
            }
            #expect(!source.matches(native))
            let accepted = candidate.matches(result)
            let lost = ["Sequential Acoustic Morphs", "Old Vinyl Piano Mallet"].contains(name)
            #expect(candidate.losesCrossfadeOnReopen == lost)
            if name == "Old Vinyl Piano Mallet" {
                #expect(accepted == (leaf == "vinylmalletraw118"))
                let flag = leaf == "vinylmalletraw118" ? "1" : "0"
                #expect(patch.fields["source.a.zone.1.loop_crossfade"]?.text == flag)
                continue
            }
            if leaf == "seqrawback118" {
                #expect(!accepted)
                #expect(!candidate.matchesControls(in: patch))
                #expect(patch.fields["source.a.zone.1.loop_crossfade"]?.text == "0")
                continue
            }
            try #require(accepted, "Rejected unchanged native copy of \(name)")
            let map = try #require(AlchemyFactoryMap(patch.lines, installed: false))
            for key in ["ZnSmpOff", "ZnSmpEnd", "ZnLoopS", "ZnLoopE"] {
                var rows = patch.lines
                let prefix = key + " = "
                let index = try #require(rows.lastIndex { $0.hasPrefix(prefix) })
                rows[index] = prefix + (rows[index] == prefix + "0" ? "1" : "0")
                let changed = try #require(AlchemyFactoryMap(rows, installed: false))
                #expect(changed != map)
            }
            for header in ["ZnWarpMk = 5 1", "ZnSlceMk = 4 1"] {
                let start = try #require(patch.lines.lastIndex(of: header))
                var lines = patch.lines
                let zero = try #require(lines[start + 2].range(of: "0.0000000000000000"))
                lines[start + 2].replaceSubrange(zero, with: "0.0001000000000000")
                let changed = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
                #expect(!candidate.matchesControls(in: changed))
            }
        }
    }
}
