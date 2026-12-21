import Foundation

extension AlchemyPatch {
    /// Report the active sound-design path separately from the legacy
    /// shape fields. Never infer the playback engine from a file name.
    var additiveEffectSlots: [String: [String: [String: Any]]] {
        let flags = sections.filter { $0.kind == "extensions" }.flatMap { $0.fields["NewAdditiveEffects"] ?? [] }
        guard flags.count == 1, lines[flags[0]] == "NewAdditiveEffects = 1" else { return [:] }
        var result = [String: [String: [String: Any]]]()
        for source in Self.sourceIDs {
            let prefix = "source." + source + "."
            let engine = prefix + "additive."
            guard fields[prefix + "enabled"]?.text == "1",
                  fields[engine + "enabled"]?.text == "1" else { continue }
            for (index, role) in ["amplitude", "pitch", "pan"].enumerated() {
                let slot = engine + "effect.\(index + 1)."
                let parameters = (1...4).map { slot + "parameter.\($0)" }
                guard let type = fields[slot + "type"].flatMap({ Int($0.text) }),
                      let enabled = fields[slot + "enabled"]?.decoded as? Bool,
                      parameters.allSatisfy({ fields[$0] != nil }) else { continue }
                var entry: [String: Any] = [
                    "type": type, "enabled": enabled,
                    "type_id": slot + "type", "enabled_id": slot + "enabled",
                    "parameter_ids": parameters
                ]
                let selector = engine + role + "_shape"
                if fields[selector] != nil { entry["legacy_shape_id"] = selector }
                result[source, default: [:]][role] = entry
            }
        }
        return result
    }
}
