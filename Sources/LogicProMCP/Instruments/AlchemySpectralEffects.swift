import Foundation

extension AlchemyPatch {
    // Keep the legacy three-slot format opaque. Never infer type names
    // from the order of the effect descriptions in the user guide.
    static func bindSpectralEffects(_ lines: [String], _ section: Section, prefix: String,
                                    into result: inout [String: Field]) throws {
        guard section.fields.keys.filter({ $0.hasPrefix("SSpE") }).count == 12 else { return }
        var fields = [String: Field]()
        for slot in 1...2 {
            let base = prefix + "spectral.effect.\(slot)."
            let pairs = [("enabled", "SSpE\(slot)On"), ("type", "SSpEfT\(slot)")] +
                (1...4).map { ("parameter.\($0)", "SSpEP\((slot - 1) * 4 + $0)") }
            for (suffix, key) in pairs {
                guard let rows = section.fields[key], rows.count == 1 else { return }
                let kind: Kind
                switch suffix {
                case "enabled": kind = .toggle
                case "type": kind = .index([0, 1])
                default: kind = .normalized(4)
                }
                let field = try Field(lines, index: rows[0], key: key, kind: kind, modulatable: false)
                if case .index(let choices) = kind {
                    guard let value = Int(field.text), choices.contains(value), String(value) == field.text else { return }
                }
                fields[base + suffix] = field
            }
        }
        for (id, field) in fields { result[id] = field }
    }
}
