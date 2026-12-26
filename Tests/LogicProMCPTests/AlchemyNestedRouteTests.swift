import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyNestedRouteTests {
    private let request: [String: Any] = [
        "action": "set", "destination": "filter.1.cutoff",
        "via": ["envelope.1"], "source": "macro.1", "depth": 0.3125,
    ]

    @Test func depthChangesOnlyTheNamedChildAndRoundTrips() throws {
        let original = AlchemyPatchTests().example()
        var patch = try AlchemyPatch(data: Data(original.utf8))
        try patch.apply(changes: ["routes": [request]])
        let edited = original.replacingOccurrences(of: "    Depth = 0.6700", with: "    Depth = 0.3125")
        #expect(patch.data == Data(edited.utf8))
        let reports = try #require(patch.report()["routes"] as? [[String: Any]])
        let children = try #require(reports.first?["depth_routes"] as? [[String: Any]])
        #expect(children.first?["depth"] as? Double == 0.3125)
        var reset = request
        reset["depth"] = 0.67
        try patch.apply(changes: ["routes": [reset]])
        #expect(patch.data == Data(original.utf8))
    }

    @Test func malformedOrUnboundPathsCannotChangeThePatch() throws {
        let original = Data(AlchemyPatchTests().example().utf8)
        var patch = try AlchemyPatch(data: original)
        let invalid: [(String, Any)] = [
            ("via", [] as [String]), ("via", Array(repeating: "lfo.1", count: 8)),
            ("via", "envelope.1"), ("via", ["lfo.1"]), ("via", ["native.2.0"]),
            ("source", "macro.2"), ("source", "native.6.0"), ("depth", 1.01),
            ("action", "add"), ("action", "remove"), ("unexpected", 0),
        ]
        for (key, value) in invalid {
            var wrong = request
            wrong[key] = value
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [wrong]]) }
        }
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [request, request]]) }
        #expect(patch.data == original)
    }

    @Test func ambiguousParentOrChildRefusesEvenIfOtherRowsDiffer() throws {
        let text = AlchemyPatchTests().example()
        let extra = "\r\n  Type = 2\r\n  Id = 0\r\n  ModMap = 2\r\n  Depth = 0.1250"
        let child = extra.replacingOccurrences(of: "\r\n  ", with: "\r\n    ")
            .replacingOccurrences(of: "Type = 2", with: "Type = 6")
        for (row, addition) in [("F1Cut = 0.0100 0.0000 1", extra), ("  Depth = 0.3300 0.0000 1", child)] {
            let altered = text.replacingOccurrences(of: row, with: String(row.dropLast()) + "2")
                .replacingOccurrences(of: "    Depth = 0.6700", with: "    Depth = 0.6700" + addition)
            var patch = try AlchemyPatch(data: Data(altered.utf8))
            #expect(throws: AlchemyPatch.Failure.routeConflict("filter.1.cutoff")) {
                try patch.apply(changes: ["routes": [request]])
            }
            #expect(patch.data == Data(altered.utf8))
        }
    }
}

extension AlchemyNestedRouteTests {
    @Test func rawDepthIDsRequireTheExactExistingBranch() throws {
        let original = AlchemyPatchTests().example()
            .replacingOccurrences(of: "  Type = 2\r\n  Id = 0", with: "  Type = 5\r\n  Id = 16")
            .replacingOccurrences(of: "    Type = 6\r\n    Id = 0", with: "    Type = 5\r\n    Id = 3")
        var patch = try AlchemyPatch(data: Data(original.utf8))
        var edit = request
        edit["via"] = ["native.5.16"]
        edit["source"] = "native.5.3"
        #expect(patch.availableSources["native.5.16"] == nil)
        #expect(patch.availableSources["native.5.3"] == nil)
        for (key, value) in [("via", ["native.5.3"] as Any), ("source", "native.5.03"),
                             ("source", "native.5.6"), ("destination", "filter.2.cutoff"),
                             ("action", "remove"), ("action", "add")] {
            var invalid = edit
            invalid[key] = value
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [invalid]]) }
        }
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [edit, edit]]) }
        #expect(patch.data == Data(original.utf8))
        try patch.apply(changes: ["routes": [edit]])
        let expected = original.replacingOccurrences(of: "    Depth = 0.6700", with: "    Depth = 0.3125")
        #expect(patch.data == Data(expected.utf8))
    }

    @Test func missingModulesAndUnmeasuredIDsStayReadOnlyInPaths() throws {
        for (type, index) in [(1, 2), (2, 1), (5, 99), (8, 1), (9, 0)] {
            let original = AlchemyPatchTests().example()
                .replacingOccurrences(of: "  Type = 2\r\n  Id = 0", with: "  Type = \(type)\r\n  Id = \(index)")
            var patch = try AlchemyPatch(data: Data(original.utf8))
            var edit = request
            edit["via"] = ["native.\(type).\(index)"]
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [edit]]) }
            #expect(patch.data == Data(original.utf8))
        }
    }
}

private struct NativePathCase: Sendable {
    let name: String
    let destination: String
    let parent: String
    let child: String
    let header: String
    let parentType: Int
    let parentID: Int
    let parentDepth: String
    let childType: Int
    let childID: Int
    let childMap: Int
    var parentMap = 0
    var original = "1.0000"
    var occurrences: [Int] = []

    func check(_ bytes: Data) throws {
        let prefix = [header, "  Type = \(parentType)", "  Id = \(parentID)", "  ModMap = \(parentMap)",
                      "  Depth = \(parentDepth) 0.0000 1", "    Type = \(childType)", "    Id = \(childID)",
                      "    ModMap = \(childMap)", "    Depth = "].joined(separator: "\r\n")
        let parts = String(decoding: bytes, as: UTF8.self).components(separatedBy: prefix + original + "\r\n")
        try #require(parts.count == 2)
        var patch = try AlchemyPatch(data: bytes)
        var route: [String: Any] = ["action": "set", "destination": destination, "via": [parent],
                                    "source": child, "depth": 0.05]
        if !occurrences.isEmpty {
            #expect(throws: AlchemyPatch.Failure.routeConflict(destination)) {
                try patch.apply(changes: ["routes": [route]])
            }
            #expect(patch.data == bytes)
            route["occurrences"] = occurrences
        }
        if destination == "arp.level" {
            #expect(patch.fields[destination]?.modulatable == false)
            var direct = route
            direct.removeValue(forKey: "via")
            direct["source"] = parent
            for action in ["add", "remove"] {
                direct["action"] = action
                if action == "remove" { direct.removeValue(forKey: "depth") }
                #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [direct]]) }
            }
            #expect(patch.data == bytes)
            var root = route
            root.removeValue(forKey: "via")
            root["source"] = parent
            var copy = patch
            try copy.apply(changes: ["routes": [root]])
            let changed = prefix.replacingOccurrences(of: "  Depth = " + parentDepth + " 0.0000 1",
                                                       with: "  Depth = 0.0500 0.0000 1")
            #expect(copy.data == Data(parts.joined(separator: changed + original + "\r\n").utf8))
            root["depth"] = try #require(Double(parentDepth))
            try copy.apply(changes: ["routes": [root]])
            #expect(copy.data == bytes)
        }
        try patch.apply(changes: ["routes": [route]])
        let expected = parts.joined(separator: prefix + "0.0500\r\n")
        #expect(patch.data == Data(expected.utf8))
        var reopened = try AlchemyPatch(data: patch.data)
        route["depth"] = try #require(Double(original))
        try reopened.apply(changes: ["routes": [route]])
        #expect(reopened.data == bytes)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"] != nil))
func archivedDepthPathsPreserveMapsAndSiblings() throws {
    struct Record: Decodable {
        let preset: String
        let native_exports: [String]
    }
    let cases = [
        NativePathCase(name: "C64 Multiplexer", destination: "source.a.tune_coarse",
                       parent: "lfo.1", child: "macro.7",
                       header: ["STunCrs = 0.5000 0.0000 2", "  Type = 1", "  Id = 0",
                                "  ModMap = 1", "  Depth = 0.5620"].joined(separator: "\r\n"),
                       parentType: 1, parentID: 0, parentDepth: "0.5000", childType: 6, childID: 6,
                       childMap: 3, parentMap: 2, original: "0.5420", occurrences: [2, 1]),
        NativePathCase(name: "Acoustic Cascades", destination: "source.c.tune_fine",
                       parent: "lfo.2", child: "native.5.3", header: "STunFin = 0.5000 0.0000 1",
                       parentType: 1, parentID: 1, parentDepth: "0.6150", childType: 5, childID: 3, childMap: 0),
        NativePathCase(name: "Alchemists Choir", destination: "morph.x",
                       parent: "native.5.6", child: "macro.3", header: "MorAllX = 0.0000 0.0000 2",
                       parentType: 5, parentID: 6, parentDepth: "0.5000", childType: 6, childID: 2, childMap: 0),
        NativePathCase(name: "Analog Glide Arpeggiation", destination: "arp.level",
                       parent: "native.8.0", child: "macro.3", header: "ArpAmp = 1.0000 0.0000 4",
                       parentType: 8, parentID: 0, parentDepth: "0.5000", childType: 6, childID: 2, childMap: 1),
    ]
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"])
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let ledger = repo.appendingPathComponent("docs/conductor/alchemy-factory-evidence.jsonl")
    let records = try Data(contentsOf: ledger).split(separator: 10).map {
        try JSONDecoder().decode(Record.self, from: Data($0))
    }
    var seen = Set<String>()
    for item in cases {
        let matches = records.filter { $0.preset == item.name }
        try #require(matches.count == 1 && matches[0].native_exports.count == 2)
        for hash in matches[0].native_exports {
            let unique = seen.insert(hash).inserted
            try #require(unique && hash.wholeMatch(of: /[0-9a-f]{64}/) != nil)
            let bytes = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent(hash + ".acp"))
            try #require(AlchemyLibrary.digest(bytes) == hash)
            try item.check(bytes)
        }
    }
}

extension AlchemyNestedRouteTests {
    @Test func savedEnvelopeDepthDoesNotEnableNewDestinations() throws {
        let rows = ["AhdDecay = 0.9000 0.0000 1",
                    "  Type = 5", "  Id = 12", "  ModMap = 0", "  Depth = 0.7500 0.0000 1",
                    "    Type = 6", "    Id = 0", "    ModMap = 1", "    Depth = 0.1250"]
        let original = AlchemyPatchTests().example()
            .replacingOccurrences(of: "AhdDecay = 0.9000",
                                  with: rows.joined(separator: "\r\n"))
        var patch = try AlchemyPatch(data: Data(original.utf8))
        let destination = "envelope.1.decay"
        #expect(patch.fields[destination]?.modulatable == false)
        var edit = request
        edit["destination"] = destination
        edit["via"] = ["native.5.12"]
        try patch.apply(changes: ["routes": [edit]])
        let expected = Data(original.replacingOccurrences(of: "    Depth = 0.1250", with: "    Depth = 0.3125").utf8)
        #expect(patch.data == expected)
        edit.removeValue(forKey: "via")
        edit["source"] = "native.5.12"
        try patch.apply(changes: ["routes": [edit]])
        let parent = String(decoding: expected, as: UTF8.self)
            .replacingOccurrences(of: "  Depth = 0.7500 0.0000 1", with: "  Depth = 0.3125 0.0000 1")
        #expect(patch.data == Data(parent.utf8))
        edit["depth"] = 0.75
        try patch.apply(changes: ["routes": [edit]])
        #expect(patch.data == expected)
        edit["source"] = "native.5.13"
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [edit]]) }
        edit["source"] = "native.5.12"
        edit["action"] = "remove"
        edit.removeValue(forKey: "depth")
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [edit]]) }
        edit["depth"] = 0.3125
        edit["action"] = "add"
        edit["source"] = "macro.1"
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [edit]]) }
        #expect(patch.data == expected)
    }
}

extension AlchemyNestedRouteTests {
    private func repeatedRoutes() -> String {
        let child = ["    Type = 6", "    Id = 0", "    ModMap = 0", "    Depth = 0.6700"]
        let branch = ["  Type = 2", "  Id = 0", "  ModMap = 1", "  Depth = 0.3300 0.0000 2"] + child + child
        let other = ["  Type = 1", "  Id = 0", "  ModMap = 0", "  Depth = 0.1250"]
        let replacement = ["F1Cut = 0.0100 0.0000 3"] + branch + other + branch
        let text = AlchemyPatchTests().example()
        let original = ["F1Cut = 0.0100 0.0000 1", "  Type = 2", "  Id = 0", "  ModMap = 1",
                        "  Depth = 0.3300 0.0000 1"] + child
        return text.replacingOccurrences(of: original.joined(separator: "\r\n"),
                                         with: replacement.joined(separator: "\r\n"))
    }

    @Test func repeatedParentsAndChildrenCountOnlyMatchingSources() throws {
        let original = repeatedRoutes()
        var patch = try AlchemyPatch(data: Data(original.utf8))
        var direct: [String: Any] = ["action": "set", "destination": "filter.1.cutoff",
                                     "source": "envelope.1", "occurrences": [2], "depth": 0.875]
        var first = request, second = request
        first["occurrences"] = [1, 1]
        second["occurrences"] = [2, 2]
        second["depth"] = 0.0625
        let payload = try JSONSerialization.data(withJSONObject: [direct, first, second])
        try patch.apply(changes: ["routes": try JSONSerialization.jsonObject(with: payload)])
        var lines = original.components(separatedBy: "\r\n")
        let start = try #require(lines.firstIndex(of: "F1Cut = 0.0100 0.0000 3"))
        lines[start + 8] = "    Depth = 0.3125"
        lines[start + 20] = "  Depth = 0.8750 0.0000 2"
        lines[start + 28] = "    Depth = 0.0625"
        #expect(patch.data == Data(lines.joined(separator: "\r\n").utf8))
        var restored = try AlchemyPatch(data: patch.data)
        direct["depth"] = 0.33
        first["depth"] = 0.67
        second["depth"] = 0.67
        try restored.apply(changes: ["routes": [second, first, direct]])
        #expect(restored.data == Data(original.utf8))
    }

    @Test func occurrenceMustMatchEveryLevelAndNeverAuthorizesCreation() throws {
        let original = Data(repeatedRoutes().utf8)
        var patch = try AlchemyPatch(data: original)
        var valid = request
        valid["occurrences"] = [1, 2]
        let bad: [Any] = [[], [1], [1, 2, 1], [1, 0], [3, 1], [2, 3], [1, -1],
                          [true, 2] as [Any], [1.5, 2], [1, 65], ["1", "2"], "1,2", NSNull()]
        for input in bad {
            var change = request
            change["occurrences"] = input
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [valid, change]]) }
        }
        for action in ["add", "remove", "set"] {
            var change = valid
            change["action"] = action
            if action == "remove" { change.removeValue(forKey: "depth") }
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [valid, change]]) }
        }
        #expect(patch.data == original)
        var unique = try AlchemyPatch(data: Data(AlchemyPatchTests().example().utf8))
        valid["occurrences"] = [1, 1]
        #expect(throws: AlchemyPatch.Failure.self) { try unique.apply(changes: ["routes": [valid]]) }
    }
}

extension AlchemyNestedRouteTests {
    @Test func existingEnvelopeDepthDoesNotGrantNewRoutes() throws {
        let base = "AhdAttck = 0.9000"
        let parent = "  Type = 1\r\n  Id = 0\r\n  ModMap = 3\r\n  Depth = "
        let child = " 0.0000 1\r\n    Type = 6\r\n    Id = 0\r\n    ModMap = 1\r\n    Depth = 0.7000"
        func data(_ depth: String) -> Data {
            let group = base + " -0.1250 2\r\n" + parent + "0.4000\r\n" + parent + depth + child
            return Data(AlchemyPatchTests().example().replacingOccurrences(of: base, with: group).utf8)
        }
        let original = data("0.4000")
        var patch = try AlchemyPatch(data: original)
        let dest = "envelope.1.attack"
        try #require(patch.fields[dest]?.modulatable == false)
        var edit: [String: Any] = ["destination": dest, "source": "lfo.1", "action": "set", "depth": 0.75]
        for (key, value) in [("action", "add" as Any), ("source", "macro.1"), ("source", "lfo.1"),
                             ("occurrences", [3]), ("destination", "envelope.1.release")] {
            var invalid = edit
            invalid[key] = value
            #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [invalid]]) }
        }
        edit["occurrences"] = [2]
        #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [edit, edit]]) }
        #expect(patch.data == original)
        try patch.apply(changes: ["routes": [edit]])
        #expect(patch.data == data("0.7500"))
        edit["depth"] = 0.4
        try patch.apply(changes: ["routes": [edit]])
        #expect(patch.data == original)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"] != nil))
func archivedEnvelopeDepthsKeepOtherRoutesAndModulators() throws {
    struct Record: Decodable {
        let preset: String
        let sound: String
        let native_exports: [String]
    }
    let folder = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"])
    let ledger = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/conductor/alchemy-factory-evidence.jsonl")
    let fixtures = ["High Tension": ("0.4850", "0.6750"), "Ha-Ha Vocals": ("0.1550", "0.7700")]
    var seen = Set<String>()
    var hashes = Set<String>()
    for line in try Data(contentsOf: ledger).split(separator: 10) {
        let record = try JSONDecoder().decode(Record.self, from: Data(line))
        guard let (attack, depth) = fixtures[record.preset] else { continue }
        let unique = seen.insert(record.preset).inserted
        try #require(unique && record.native_exports.count == 2)
        for hash in record.native_exports {
            let fresh = hashes.insert(hash).inserted
            try #require(fresh && hash.wholeMatch(of: /[0-9a-f]{64}/) != nil)
            let path = URL(fileURLWithPath: folder).appendingPathComponent(hash + ".acp")
            let bytes = try Data(contentsOf: path)
            try #require(AlchemyLibrary.digest(bytes) == hash)
            var patch = try AlchemyPatch(data: bytes)
            let destination = "envelope.2.attack"
            try #require(patch.soundFingerprint == record.sound && patch.fields[destination]?.modulatable == false)
            let prefix = ["AhdAttck = " + attack + " 0.0000 1", "  Type = 6", "  Id = 2",
                          "  ModMap = 0", "  Depth = "].joined(separator: "\r\n")
            let parts = String(decoding: bytes, as: UTF8.self).components(separatedBy: prefix + depth + "\r\n")
            try #require(parts.count == 2)
            for action in ["add", "remove", "set"] {
                var invalid: [String: Any] = ["action": action, "destination": destination,
                                               "source": action == "remove" ? "macro.3" : "macro.2"]
                if action != "remove" { invalid["depth"] = 0.05 }
                #expect(throws: AlchemyPatch.Failure.self) { try patch.apply(changes: ["routes": [invalid]]) }
                #expect(patch.data == bytes)
            }
            var edit: [String: Any] = ["action": "set", "source": "macro.3", "destination": destination, "depth": 0.05]
            try patch.apply(changes: ["routes": [edit]])
            #expect(patch.data == Data(parts.joined(separator: prefix + "0.0500\r\n").utf8))
            var reopened = try AlchemyPatch(data: patch.data)
            edit["depth"] = try #require(Double(depth))
            try reopened.apply(changes: ["routes": [edit]])
            #expect(reopened.data == bytes)
        }
    }
    #expect(seen == Set(fixtures.keys))
    #expect(hashes.count == 4)
}
