import Foundation

extension AlchemyPatch {
    struct SpectralEffect: Sendable {
        let name: String
        let type: Int
        let defaults: [Double]

        var report: [String: Any] {
            ["name": name, "type": type, "defaults": defaults]
        }
    }

    // Each entry was selected separately in both native menus. The order
    // of the menu items is different from the numbers in the ACP.
    static let spectralEffectTypes: [SpectralEffect] = [
        .init(name: "None", type: 0, defaults: [0.8, 0.0, 0.0, 0.0]),
        .init(name: "Smear", type: 1, defaults: [0.8, 0.1379, 0.0, 1.0]),
        .init(name: "Freq Shift", type: 2, defaults: [0.8, 0.35, 0.0, 1.0]),
        .init(name: "Blur", type: 3, defaults: [0.8, 0.0909, 0.1, 0.0]),
        .init(name: "Bloom", type: 4, defaults: [0.8, 0.7143, 0.2, 0.5]),
        .init(name: "Cloud", type: 5, defaults: [0.8, 0.34, 0.36, 0.0]),
        .init(name: "Gate", type: 6, defaults: [0.8, 0.5952, 0.2, 0.2]),
        .init(name: "Glide", type: 7, defaults: [0.8, 0.3997, 0.3878, 1.0]),
        .init(name: "Metallize", type: 8, defaults: [0.5, 1.0, 0.6, 0.95]),
        .init(name: "Shimmer", type: 9, defaults: [0.8, 0.9182, 0.28, 0.0]),
        .init(name: "Shuffle", type: 10, defaults: [0.8, 0.05, 0.1, 0.0]),
        .init(name: "Freq Stretch", type: 11, defaults: [0.8, 0.6, 0.45, 0.0]),
    ]

    // Numeric edits preserve existing knob positions. A menu name applies
    // the native selection defaults, with explicit batch values taking priority.
    func resolvingSpectralEffects(_ changes: [String: Any]) throws -> (values: [String: Any], resets: Set<String>) {
        var resolved = changes
        var resets = Set<String>()
        for (id, value) in changes where id.hasSuffix(".type") && id.contains(".spectral.effect.") {
            guard let name = value as? String else { continue }
            guard fields[id] != nil else { throw Failure.unavailable(id) }
            guard let effect = Self.spectralEffectTypes.first(where: { $0.name == name }) else {
                throw Failure.invalidValue(id)
            }
            let prefix = String(id.dropLast("type".count))
            resolved[id] = effect.type
            let toggle = prefix + "enabled"
            if changes[toggle] == nil { resolved[toggle] = effect.type != 0 }
            for (index, setting) in effect.defaults.enumerated() {
                let key = prefix + "parameter.\(index + 1)"
                if effect.type == 0 {
                    // None clears all knobs as part of disabling the slot.
                    // Never allow a caller to write a disabled knob directly.
                    guard changes[key] == nil else { throw Failure.unavailable(key) }
                    resets.insert(key)
                }
                if changes[key] == nil { resolved[key] = setting }
            }
        }
        guard resolved.count <= 128 else { throw Failure.invalidValue("changes") }
        return (resolved, resets)
    }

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
                case "type": kind = .index(spectralEffectTypes.map(\.type).sorted())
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
