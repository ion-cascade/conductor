import Foundation

extension AlchemyPatch {
    /// The effect type owns the meaning of the rows that follow. Only the
    /// declared automation block is editable. Skip extra data and retain
    /// nested routing, rack order and non-automatable setup bytes.
    static func bindEffects(_ lines: [String], _ section: Section, into fields: inout [String: Field]) throws {
        let rows = section.range.filter { !lines[$0].hasPrefix(" ") && lines[$0].contains(" = ") }
        func integer(_ position: Int, _ key: String) throws -> Int {
            guard rows.indices.contains(position), lines[rows[position]].hasPrefix(key + " = "),
                  let number = Int(lines[rows[position]].dropFirst(key.count + 3)), number >= 0 else {
                throw Failure.unsupportedLayout(key)
            }
            return number
        }
        guard let index = rows.firstIndex(where: { lines[$0].hasPrefix("NumEffects = ") }) else {
            throw Failure.unsupportedLayout("NumEffects")
        }
        let count = try integer(index, "NumEffects")
        let starts = rows.indices.filter { lines[rows[$0]].hasPrefix("EffectRack = ") }
        guard starts.count == count, count <= 80 else { throw Failure.unsupportedLayout("EffectRack") }
        for (offset, start) in starts.enumerated() {
            let rack = try integer(start, "EffectRack")
            let slot = try integer(start + 1, "EffectSlot")
            let type = try integer(start + 2, "EffectType")
            let controls = try integer(start + 4, "AutomatableParams")
            let end = offset + 1 < starts.count ? starts[offset + 1] : rows.count
            guard rack < 5, slot < 16, controls <= 128, start + 6 + controls <= end,
                  lines[rows[start + 3]].hasPrefix("ExtraData = "),
                  lines[rows[start + 5]].hasPrefix("NonAutomatableParams = ") else {
                throw Failure.unsupportedLayout("effect")
            }
            let key = "Slt\(slot + 1)On"
            let prefix = "effects.\(rack + 1).\(slot + 1)."
            guard let switches = section.fields[key], switches.count == 5, fields[prefix + "enabled"] == nil
            else { throw Failure.unsupportedLayout(key) }
            fields[prefix + "enabled"] = try Field(lines, index: switches[rack], key: key, kind: .toggle, modulatable: false)
            for position in (start + 6)..<(start + 6 + controls) {
                let row = rows[position]
                guard let split = lines[row].range(of: " = ") else { throw Failure.unsupportedLayout("effect") }
                let name = String(lines[row][..<split.lowerBound])
                let id = prefix + "type_\(type)." + name
                guard !name.isEmpty, name.utf8.count <= 32, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
                      fields[id] == nil else { throw Failure.unsupportedLayout("effect_key") }
                fields[id] = try Field(lines, index: row, key: name, kind: .normalized(4), modulatable: true)
            }
        }
    }
}
