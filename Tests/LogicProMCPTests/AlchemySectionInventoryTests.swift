#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Compare real exported setting rows with the parser bindings. Never
/// include values, file paths or preset names in the inventory. Repeated
/// keys stay separate until each occurrence has been checked by position.
private struct AlchemySectionInventory {
    var counts = [String: (bound: Int, other: Int)]()
    var parameters = Set<String>()
    var unkeyed = 0

    mutating func append(_ patch: AlchemyPatch) throws {
        var rows = Set<Int>()
        for (id, field) in patch.fields {
            let position = field.range.lowerBound
            try #require(patch.lines.indices.contains(position))
            try #require(rows.insert(position).inserted)
            parameters.insert(id)
        }
        for section in patch.sections {
            if section.kind == "effects" {
                // Classify an unbound switch as empty only when the rack
                // has no corresponding effect and the switch is off.
                let racks = section.fields["EffectRack"] ?? []
                let slots = section.fields["EffectSlot"] ?? []
                try #require(racks.count == slots.count)
                var occupied = Set<Int>()
                for (rack, slot) in zip(racks, slots) {
                    let bank = try #require(Int(patch.lines[rack].dropFirst("EffectRack = ".count)))
                    let number = try #require(Int(patch.lines[slot].dropFirst("EffectSlot = ".count)))
                    occupied.insert(bank * 16 + number)
                }
                for slot in 0..<16 {
                    let key = "Slt\(slot + 1)On"
                    for (bank, index) in (section.fields[key] ?? []).enumerated() {
                        let present = occupied.contains(bank * 16 + slot)
                        try #require(rows.contains(index) == present)
                        if !present { try #require(patch.lines[index] == key + " = 0") }
                    }
                }
            }
            for (key, indices) in section.fields {
                let name = section.kind + "," + key
                try #require(name.range(of: "^[a-zA-Z0-9_]+,[a-zA-Z0-9_][a-zA-Z0-9_-]*$", options: .regularExpression) != nil)
                for index in indices {
                    if rows.remove(index) != nil {
                        counts[name, default: (0, 0)].bound += 1
                    } else {
                        counts[name, default: (0, 0)].other += 1
                    }
                }
            }
        }
        // Curves and steps can occupy rows without a "key = " prefix.
        for index in rows {
            try #require(!patch.lines[index].contains(" = "))
        }
        unkeyed += rows.count
    }
}

@Test func alchemySectionInventoryCountsRepeatedFieldsIndividually() throws {
    let patch = try AlchemySampleReadbackTests().patch(source: "", zone: "")
    var inventory = AlchemySectionInventory()
    try inventory.append(patch)
    #expect(inventory.counts["source,SAdVol"]?.bound == 4)
    #expect(inventory.counts["source,SFile"]?.other == 4)
    #expect(inventory.counts["extensions,Unmapped"]?.other == 1)
    #expect(inventory.parameters == Set(patch.fields.keys))
}

private let exportsKey = "CONDUCTOR_ALCHEMY_INVENTORY"

@Test(.enabled(if: ProcessInfo.processInfo.environment[exportsKey] != nil))
func alchemySectionInventoryFromExports() throws {
    let paths = try #require(ProcessInfo.processInfo.environment[exportsKey]).components(separatedBy: ":")
    try #require(!paths.isEmpty && Set(paths).count == paths.count)
    var inventory = AlchemySectionInventory()
    for path in paths {
        try #require(path.hasSuffix(".acp"))
        let patch = try AlchemyPatch(data: Data(contentsOf: URL(fileURLWithPath: path)))
        try inventory.append(patch)
    }
    print("ALCHEMY_TOTAL", paths.count, inventory.parameters.count, inventory.unkeyed)
    for key in inventory.counts.keys.sorted() {
        let row = try #require(inventory.counts[key])
        print("ALCHEMY_FIELD \(key),\(row.bound),\(row.other)")
    }
}

/// Each side is parsed independently. Count one side only after agreement.
/// Keep diagnostic pairs separate from the release evidence.
private struct FactorySectionInventory {
    struct Pair: Decodable {
        let revision: String
        let native_exports: [String]
    }

    enum Failure: Error { case inventory, digest(String), mismatch(String) }

    static func compare(folder: URL, ledgers: URL) throws -> String {
        var columns = [[String: (bound: Int, other: Int)]]()
        var revisions = Set<String>()
        var hashes = Set<String>()
        for (ledger, count) in [("factory-evidence", 394), ("historical-diagnostics", 7)] {
            let file = ledgers.appendingPathComponent("alchemy-" + ledger + ".jsonl")
            let records = try Data(contentsOf: file).split(separator: 10)
            guard records.count == count else { throw Failure.inventory }
            var totals = [String: (bound: Int, other: Int)]()
            var parameters = Set<String>()
            var unkeyed = 0
            for record in records {
                let pair = try JSONDecoder().decode(Pair.self, from: Data(record))
                guard revisions.insert(pair.revision).inserted, pair.native_exports.count == 2
                else { throw Failure.inventory }
                let sides = try pair.native_exports.map { hash in
                    try autoreleasepool {
                        guard hash.wholeMatch(of: /[0-9a-f]{64}/) != nil, hashes.insert(hash).inserted
                        else { throw Failure.inventory }
                        let bytes = try Data(contentsOf: folder.appendingPathComponent(hash + ".acp"))
                        guard AlchemyLibrary.digest(bytes) == hash else { throw Failure.digest(hash) }
                        var result = AlchemySectionInventory()
                        try result.append(AlchemyPatch(data: bytes))
                        return result
                    }
                }
                let first = sides[0], second = sides[1]
                guard first.parameters == second.parameters, first.unkeyed == second.unkeyed,
                      first.counts.count == second.counts.count,
                      first.counts.allSatisfy({ key, value in
                          second.counts[key]?.bound == value.bound && second.counts[key]?.other == value.other
                      }) else { throw Failure.mismatch(pair.revision) }
                parameters.formUnion(first.parameters)
                unkeyed += first.unkeyed
                for (key, value) in first.counts {
                    totals[key, default: (0, 0)].bound += value.bound
                    totals[key, default: (0, 0)].other += value.other
                }
            }
            print("ALCHEMY_BINDINGS", ledger, count, parameters.count, unkeyed)
            columns.append(totals)
        }
        let keys = Set(columns.flatMap { $0.keys })
        var csv = "Section,Native key,Factory direct,Factory other,Diagnostic direct,Diagnostic other\n"
        for key in keys.sorted() {
            let cells = columns.map { column in
                let row = column[key] ?? (bound: 0, other: 0)
                return "\(row.bound),\(row.other)"
            }
            csv += key + "," + cells.joined(separator: ",") + "\n"
        }
        return csv
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"] != nil))
func alchemyFactorySectionBindingsMatchOnReopen() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"])
    let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/conductor")
    let actual = try FactorySectionInventory.compare(folder: URL(fileURLWithPath: path), ledgers: docs)
    let expected = try String(contentsOf: docs.appendingPathComponent("alchemy-factory-bindings.csv"), encoding: .utf8)
    #expect(actual == expected)
}
#endif
