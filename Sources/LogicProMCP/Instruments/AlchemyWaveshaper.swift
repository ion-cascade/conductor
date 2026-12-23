import Foundation

extension AlchemyPatch {
    /// Logic stores the curve outside the effect block. The native owner
    /// uses zero-based rack and slot indices, independent of section order.
    static func bindWaveshapers(_ lines: [String], sections: [Section], setup: inout EffectSetup,
                                into fields: inout [String: Field]) throws {
        let envelopes = sections.filter { $0.kind == "waveshaperenv" }
        guard !envelopes.isEmpty else { return }
        for id in Array(setup.readOnly.keys) where id.hasSuffix(".type_23") {
            let parts = id.split(separator: ".")
            guard parts.count == 4, let rack = Int(parts[1]), let slot = Int(parts[2]) else {
                throw Failure.unsupportedLayout("waveshaperenv")
            }
            let key = "WaveshaperEnvR\(rack - 1)S\(slot - 1)"
            let matches = envelopes.filter { $0.fields[key] != nil }
            // Keep unrecognized shapes and ambiguous curves untouched.
            guard matches.count == 1, let section = matches.first, let positions = section.fields[key],
                  positions.count == 1, let start = positions.first, section.range.contains(start + 3),
                  lines[start] == key + " = 3 2" else { continue }
            for (axis, name) in ["positions", "levels", "curves"].enumerated() {
                let row = start + 1 + axis
                let kind = Kind.curve(count: 3, horizontal: axis == 0, time: false)
                let field = try Field(lines, index: row, key: key, kind: kind, modulatable: false)
                guard let points = field.decoded as? [Double], points.allSatisfy({ (0...1).contains($0) }),
                      axis != 0 || (points.first == 0 && points.last == 1 && points[1] > 0 && points[1] < 1),
                      try kind.encode(points, id: key) == lines[row]
                else { throw Failure.unsupportedLayout(key) }
                fields[id + "." + name] = field
            }
            let anchor = id + ".WSPoFreq"
            guard let row = fields[anchor]?.range.upperBound, let saved = setup.readOnly[id] else {
                throw Failure.unsupportedLayout(anchor)
            }
            for (offset, name) in ["WSPrRoll", "WSPoRoll", "WsBipolr"].enumerated() {
                guard lines.indices.contains(row + offset), let value = saved[name],
                      lines[row + offset] == name + " = " + value else { throw Failure.unsupportedLayout(name) }
                let kind: Kind = name == "WsBipolr" ? .decimalToggle : .normalized(3)
                fields[id + "." + name] = try Field(lines, index: row + offset, key: name,
                                                    kind: kind, modulatable: false)
            }
            setup.readOnly.removeValue(forKey: id)
        }
    }
}
