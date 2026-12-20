import Foundation

extension AlchemyPatch {
    static let followerIDs = 1...16
    // Native EfSrc order independently observed in Logic's Controls menu.
    static let followerInputs = ["Source A", "Source B", "Source C", "Source D", "Filter 1",
                                 "Filter 2", "Master PreFX", "Master PostFX", "SideChain"]

    /// A Type 7 route alone can appear editable but lose all three values
    /// on reload. Grow the bank only for explicitly requested consecutive IDs.
    func addingFollowers(for routes: [[String: Any]]) throws -> Self? {
        let additions = Set(routes.compactMap { route -> Int? in
            guard route["action"] as? String == "add", let name = route["source"] as? String,
                  let id = Self.followerIDs.first(where: { name == "envelope_follower.\($0)" }),
                  fields[name + ".gain"] == nil else { return nil }
            return id
        })
        guard let last = additions.max() else { return nil }
        let existing = sections.filter { $0.kind == "envfollow" }
        let size = existing.count
        guard size < last, additions == Set((size + 1)...last),
              existing.allSatisfy({ fields["envelope_follower.\($0.ordinal).gain"] != nil }),
              let bank = sections.first(where: { $0.kind == "modulators" }),
              let count = bank.fields["MmpNum"], count.count == 1, let position = count.first,
              lines[position] == "MmpNum = 1",
              let map = sections.first(where: { $0.kind == "modmap" }),
              sections.last(where: { $0.kind == "modmap" })?.ordinal == 1,
              map.range.lowerBound - 1 > position,
              existing.last.map({ $0.range.upperBound == map.range.lowerBound - 1 }) ?? true
        else { throw Failure.unsupportedLayout("envelope_follower") }

        // Never give an orphaned (possibly nested) route a new meaning.
        for row in lines.indices where lines[row].drop(while: { $0 == " " }) == "Type = 7" {
            let indent = lines[row].prefix(while: { $0 == " " })
            guard lines.indices.contains(row + 1),
                  (0..<size).contains(where: { lines[row + 1] == "\(indent)Id = \($0)" })
            else { throw Failure.unsupportedLayout("envelope_follower_route") }
        }
        var rows = lines
        let section = ["<envfollow>", "EfType = 7", "EfSrc = 7", "EfGain = 0.0900",
                       "EfAttck = 0.2951", "EfRelse = 0.4404", ""]
        rows.insert(contentsOf: Array(repeating: section, count: last - size).joined(), at: map.range.lowerBound - 1)
        if size == 0 {
            guard bank.fields["EfNum"] == nil else { throw Failure.unsupportedLayout("EfNum") }
            rows.insert("EfNum = \(last)", at: position)
        } else {
            guard let index = bank.fields["EfNum"]?.first, index < position else {
                throw Failure.unsupportedLayout("EfNum")
            }
            rows[index] = "EfNum = \(last)"
        }
        let result = try Self(data: Data(rows.joined(separator: newline).utf8))
        guard additions.allSatisfy({ result.fields["envelope_follower.\($0).gain"] != nil }) else {
            throw Failure.unsupportedLayout("envelope_follower")
        }
        return result
    }

    static func measuredFollower(_ lines: [String], _ sections: [Section], _ section: Section) -> Bool {
        guard let size = sections.last(where: { $0.kind == "envfollow" })?.ordinal, followerIDs.contains(size),
              let bank = sections.first(where: { $0.kind == "modulators" }),
              let count = bank.fields["EfNum"], count.count == 1, let row = count.first,
              lines[row] == "EfNum = \(size)" else { return false }
        return ["EfType", "EfSrc"].allSatisfy { key in
            guard let rows = section.fields[key], rows.count == 1, let index = rows.first else { return false }
            if key == "EfType" { return lines[index] == "EfType = 7" }
            return followerInputs.indices.contains { lines[index] == "EfSrc = \($0)" }
        }
    }
}
