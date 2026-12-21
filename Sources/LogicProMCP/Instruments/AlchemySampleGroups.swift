import Foundation

extension AlchemyPatch {
    /// In a simple map each group owns one unconditional start rule.
    /// More complex maps have extra rows, e.g. round robin positions.
    /// Never copy, drop or renumber those rules as part of a simple edit.
    struct SampleGroups {
        let countRow: Int
        let groups: Int
        let owners: [Int]

        init?(_ lines: [String], _ source: Section, zones: ArraySlice<Section>) {
            func single(_ section: Section, _ key: String) -> Int? {
                guard let rows = section.fields[key], rows.count == 1 else { return nil }
                return rows[0]
            }
            guard let row = single(source, "GpNum"),
                  let count = Int(lines[row].dropFirst(8)), (1...2).contains(count),
                  lines[row] == "GpNum = \(count)",
                  let zoneCount = single(source, "ZnNum"), lines[zoneCount] == "ZnNum = \(zones.count)",
                  (1...256).contains(zones.count),
                  source.range.contains(row + 7 * count) else { return nil }
            let keys = ["GpName", "GpTrig", "GpFadTim", "GpPoly", "StNum", "StType", "StLgcOp"]
            for (i, key) in keys.enumerated() {
                guard source.fields[key] == (0..<count).map({ row + 7 * $0 + i + 1 }) else { return nil }
            }
            guard source.fields.keys.allSatisfy({ !($0.hasPrefix("St") || $0.hasPrefix("Gp"))
                || keys.contains($0) || $0 == "GpNum" }) else { return nil }
            for n in 0..<count {
                let base = row + 7 * n
                guard ["GpTrig = 1", "GpTrig = 2"].contains(lines[base + 2]),
                      ["GpFadTim = 0.000", "GpFadTim = 0.100"].contains(lines[base + 3]),
                      ["GpPoly = 0", "GpPoly = 1"].contains(lines[base + 4]),
                      lines[base + 5] == "StNum = 1", lines[base + 6] == "StType = 0",
                      lines[base + 7] == "StLgcOp = 0" else { return nil }
            }
            var members = [Int]()
            for zone in zones {
                guard let file = single(zone, "ZnFile"), lines[file] != "ZnFile = ",
                      let owner = single(zone, "ZnGroup"),
                      (0..<count).contains(where: { lines[owner] == "ZnGroup = \($0)" })
                else { return nil }
                members.append(owner)
            }
            groups = count
            countRow = row
            owners = members
        }

        func bind(_ lines: [String], prefix: String, into fields: inout [String: Field]) throws {
            for n in 0..<groups {
                let root = prefix + "group.\(n + 1)."
                let row = countRow + n * 7
                let settings: [(String, String, Kind)] = [
                    ("name", "GpName", .label(allowEmpty: false)), ("trigger", "GpTrig", .index([1, 2])),
                    ("fade_seconds", "GpFadTim", .groupFade), ("polyphony", "GpPoly", .index([0, 1]))
                ]
                for (i, setting) in settings.enumerated() {
                    fields[root + setting.0] = try Field(lines, index: row + i + 1, key: setting.1,
                                                          kind: setting.2, modulatable: false)
                }
            }
            for (i, row) in owners.enumerated() {
                fields[prefix + "zone.\(i + 1).group_index"] = try Field(
                    lines, index: row, key: "ZnGroup", kind: .index(Array(0..<groups)), modulatable: false)
            }
        }
    }

    func sampleGroups(_ source: String) -> SampleGroups? {
        guard let n = Self.sourceIDs.firstIndex(of: source),
              let i = sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == n + 1 }) else { return nil }
        return SampleGroups(lines, sections[i], zones: sections[(i + 1)...].prefix { $0.kind == "zone" })
    }

    /// Move existing zones between two groups without duplicating samples.
    /// Validate the final map, not the intermediate empty second group.
    func regroup(_ source: String, split: Bool, changes: [String: Any]) throws -> Self {
        let prefix = "source." + source + "."
        guard let map = sampleGroups(source), map.groups == (split ? 1 : 2),
              map.owners.count >= 2 else { throw Failure.unavailable(prefix + "group") }
        var rows = lines
        let row = map.countRow
        if split {
            rows[row] = "GpNum = 2"
            rows.insert(contentsOf: ["GpName = Group 2", "GpTrig = 1", "GpFadTim = 0.000", "GpPoly = 0",
                                     "StNum = 1", "StType = 0", "StLgcOp = 0"], at: row + 8)
        } else {
            for owner in map.owners { rows[owner] = "ZnGroup = 0" }
            rows[row] = "GpNum = 1"
            rows.removeSubrange((row + 8)...(row + 14))
        }
        var result = try Self(data: Data(rows.joined(separator: newline).utf8))
        if !changes.isEmpty { try result.apply(changes: changes) }
        try result.validateSampleGroups(source)
        return result
    }

    func validateSampleGroups(_ source: String) throws {
        let prefix = "source." + source + "."
        let id = prefix + "group"
        guard fields[prefix + "enabled"]?.text == "1", fields[prefix + "granular.enabled"]?.text == "1",
              fields[prefix + "granular.mode"]?.text == "1", let map = sampleGroups(source)
        else { throw Failure.unavailable(id) }
        var members = Set<Int>()
        var attacks = [String]()
        var releases = [String]()
        for n in map.owners.indices {
            let zone = prefix + "zone.\(n + 1)."
            guard let group = Int(fields[zone + "group_index"]?.text ?? "") else { throw Failure.unavailable(id) }
            members.insert(group)
            if fields[prefix + "group.\(group + 1).trigger"]?.text == "1" { attacks.append(zone) }
            else { releases.append(zone) }
        }
        guard members.count == map.groups, !attacks.isEmpty else { throw Failure.invalidValue(id) }
        for release in releases {
            guard attacks.contains(where: { attack in
                ["key", "velocity"].allSatisfy { axis in
                    guard let a = Int(fields[attack + "low_" + axis]?.text ?? ""),
                          let b = Int(fields[attack + "high_" + axis]?.text ?? ""),
                          let c = Int(fields[release + "low_" + axis]?.text ?? ""),
                          let d = Int(fields[release + "high_" + axis]?.text ?? "") else { return false }
                    return max(a, c) <= min(b, d)
                }
            }) else { throw Failure.invalidValue(id) }
        }
    }
}
