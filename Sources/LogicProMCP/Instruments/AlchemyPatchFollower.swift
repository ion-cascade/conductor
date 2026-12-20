import Foundation

extension AlchemyPatch {
    /// Logic 13.0.1 writes the first follower before the modulation maps.
    /// A Type 7 route alone can appear editable but lose all three values
    /// on reload. Require the measured source configuration and a real bank.
    func insertingFollower() throws -> Self {
        guard let bank = sections.first(where: { $0.kind == "modulators" }),
              bank.fields["EfNum"] == nil, !sections.contains(where: { $0.kind == "envfollow" }),
              let count = bank.fields["MmpNum"], count.count == 1, let position = count.first,
              lines[position] == "MmpNum = 1",
              let map = sections.first(where: { $0.kind == "modmap" }),
              sections.last(where: { $0.kind == "modmap" })?.ordinal == 1,
              map.range.lowerBound - 1 > position,
              !lines.contains(where: { $0.drop(while: { $0 == " " }) == "Type = 7" })
        else { throw Failure.unsupportedLayout("envelope_follower") }
        var rows = lines
        rows.insert(contentsOf: ["<envfollow>", "EfType = 7", "EfSrc = 7", "EfGain = 0.0900",
                                 "EfAttck = 0.2951", "EfRelse = 0.4404", ""], at: map.range.lowerBound - 1)
        rows.insert("EfNum = 1", at: position)
        return try Self(data: Data(rows.joined(separator: newline).utf8))
    }

    static func measuredFollower(_ lines: [String], _ sections: [Section], _ section: Section) -> Bool {
        guard section.ordinal == 1, sections.last(where: { $0.kind == "envfollow" })?.ordinal == 1,
              let bank = sections.first(where: { $0.kind == "modulators" }),
              let count = bank.fields["EfNum"], count.count == 1, let row = count.first,
              lines[row] == "EfNum = 1" else { return false }
        return ["EfType", "EfSrc"].allSatisfy { key in
            guard let rows = section.fields[key], rows.count == 1, let index = rows.first else { return false }
            return lines[index] == "\(key) = 7"
        }
    }
}
