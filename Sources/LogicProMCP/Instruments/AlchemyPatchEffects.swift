import Foundation

extension AlchemyPatch {
    struct EffectSetup: Sendable {
        var filters = [String: [String: String]]()
        var readOnly = [String: [String: String]]()
    }

    /// The effect type owns the meaning of the rows that follow. Bind the
    /// declared automation block and recognized type-specific settings.
    /// Preserve all other setup data, nested routing and rack order.
    @discardableResult
    static func bindEffects(_ lines: [String], _ section: Section,
                            into fields: inout [String: Field]) throws -> EffectSetup {
        var setup = EffectSetup()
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
            let id = prefix + "type_\(type)"
            if let saved = try savedEffectSettings(lines, rows: rows[start..<end], type: type) {
                setup.readOnly[id] = saved
            }
            if type == 5 {
                // A larger automation count would otherwise expose FilType, FilVer
                // or FilFat as normalized controls, bypassing the version table.
                guard lines[rows[start + 3]] == "ExtraData = n/a",
                      lines[rows[start + 4]] == "AutomatableParams = 4",
                      lines[rows[start + 5]] == "NonAutomatableParams = 3" else {
                    throw Failure.unsupportedLayout("rack_filter")
                }
                setup.filters[id] = try bindRackFilter(lines, rows: rows[(start + 6)..<end], prefix: id + ".", into: &fields)
            }
            let width = type == 12 && rack == 0 && slot == 0
                ? pairedLowWidth(lines, block: rows[start..<end]) : nil
            for position in (start + 6)..<(start + 6 + controls) {
                let row = rows[position]
                guard let split = lines[row].range(of: " = ") else { throw Failure.unsupportedLayout("effect") }
                let name = String(lines[row][..<split.lowerBound])
                let id = prefix + "type_\(type)." + name
                guard !name.isEmpty, name.utf8.count <= 32, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }),
                      fields[id] == nil else { throw Failure.unsupportedLayout("effect_key") }
                fields[id] = try Field(lines, index: row, key: name, kind: .normalized(4), modulatable: true,
                                       fixedSuffix: name == "Eq3LoBw" ? width : nil)
            }
            if type == 7 || type == 8 {
                let names = type == 7 ? ["ComAmnt", "ComRelse", "ComPhat"] : ["BEnhAmnt", "BEnhTune", "BEnhPhat"]
                let block = rows[(start + 6)..<end]
                guard controls == 2, lines[rows[start + 3]] == "ExtraData = n/a",
                      lines[rows[start + 5]] == "NonAutomatableParams = 1", block.count >= 3,
                      zip(block, names).allSatisfy({ lines[$0].hasPrefix($1 + " = ") }),
                      !block.dropFirst(3).contains(where: { row in
                          names.contains(where: { lines[row].hasPrefix($0 + " = ") })
                      }) else { throw Failure.unsupportedLayout("phat_setup") }
                let row = rows[start + 8]
                guard !lines.indices.contains(row + 1) || !lines[row + 1].hasPrefix(" ") else {
                    throw Failure.unsupportedLayout(names[2])
                }
                fields[prefix + "type_\(type)." + names[2]] = try Field(
                    lines, index: row, key: names[2], kind: .decimalToggle, modulatable: false
                )
            }
            if type == 11, controls == 17, lines[rows[start + 5]] == "NonAutomatableParams = 3" {
                let block = rows[(start + 6)..<end]
                try bindAcousticSetup(lines, rows: block, prefix: prefix + "type_11.", into: &fields)
            }
            if type == 1, controls == 13, lines[rows[start + 5]] == "NonAutomatableParams = 10" {
                let block = rows[(start + 6)..<end]
                try bindDelaySetup(lines, rows: block, prefix: prefix + "type_1.", into: &fields)
            }
        }
        return setup
    }

    private static func bindRackFilter(_ lines: [String], rows: ArraySlice<Int>, prefix: String,
                                       into fields: inout [String: Field]) throws -> [String: String]? {
        let keys = ["FilCut", "FilRes", "FilDrive", "FilMix", "FilType", "FilVer", "FilFat"]
        guard rows.count >= keys.count,
              zip(rows, keys).allSatisfy({ lines[$0].hasPrefix($1 + " = ") }),
              !rows.dropFirst(keys.count).contains(where: { row in
                  keys.contains { lines[row].hasPrefix($0 + " = ") }
              }) else { throw Failure.unsupportedLayout("rack_filter") }
        let setup = Array(rows.dropFirst(4).prefix(3))
        guard setup.allSatisfy({ !lines.indices.contains($0 + 1) || !lines[$0 + 1].hasPrefix(" ") })
        else { throw Failure.unsupportedLayout("rack_filter") }
        // Keep saved precision even for a filter with no editable type.
        let type = String(lines[setup[0]].dropFirst("FilType = ".count))
        let version = String(lines[setup[1]].dropFirst("FilVer = ".count))
        let fat = String(lines[setup[2]].dropFirst("FilFat = ".count))
        guard let number = Int(type), number >= 0, String(number) == type,
              ["0.000", "1.000"].contains(version), ["0.000", "1.000"].contains(fat)
        else { return nil }
        let saved = ["FilType": type, "FilVer": version, "FilFat": fat]
        // Rack filters have their own type table. Preserve other revisions
        // and unqualified types without offering a type change.
        let types = [0, 1, 4, 10, 12, 13, 15, 17, 21, 28, 29, 33, 34, 36]
        // FilFat survived reopening but had no effect on a fixed-phase
        // bounce. Leave it untouched, including when a preset enables it.
        guard version == "0.000", types.contains(number) else { return saved }
        fields[prefix + "FilType"] = try Field(lines, index: setup[0], key: "FilType",
                                               kind: .index(types), modulatable: false)
        return saved
    }

    private static func bindAcousticSetup(_ lines: [String], rows: ArraySlice<Int>, prefix: String,
                                          into fields: inout [String: Field]) throws {
        let controls = ["AcoHold", "AcoPreDe", "AcoWidth", "AcoGtAm", "AcoGtAt", "AcoGtRel", "AcoTime",
                        "AcoDiffu", "AcoEqLoF", "AcoEqLoG", "AcoEqHiF", "AcoEqHiG", "AcoMix",
                        "AcoDmpLF", "AcoDmpLA", "AcoDmpHF", "AcoDmpHA"]
        let setup = ["AcoQual", "AcoVar", "AcoSize"]
        let keys = controls + setup
        guard rows.count >= keys.count,
              zip(rows, keys).allSatisfy({ lines[$0].hasPrefix($1 + " = ") }),
              !rows.dropFirst(keys.count).contains(where: { lines[$0].hasPrefix("Aco") })
        else { throw Failure.unsupportedLayout("acoustic_setup") }
        for (row, key) in zip(rows.dropFirst(controls.count), setup) {
            let raw = String(lines[row].dropFirst(key.count + 3))
            guard raw.range(of: #"^(0\.[0-9]{3}|1\.000)$"#, options: .regularExpression) != nil
            else { throw Failure.unsupportedLayout(key) }
            fields[prefix + key] = try Field(lines, index: row, key: key, kind: .normalized(3), modulatable: false)
        }
    }

    private static func bindDelaySetup(_ lines: [String], rows: ArraySlice<Int>, prefix: String,
                                       into fields: inout [String: Field]) throws {
        let controls = ["DelLRate", "DelRRate", "DelLOff", "DelROff", "DelMix", "DelFback", "DelFbaR",
                        "DelCross", "DelF1Cut", "DelF2Cut", "DelF1Res", "DelF2Res", "DelIPan"]
        let setup = ["DelSync", "DelF1On", "DelF2On", "DelF1Typ", "DelF2Typ", "DelMono",
                     "DelF1Ver", "DelF2Ver", "DelF1Fat", "DelF2Fat"]
        let keys = controls + setup
        // Never interpret extra data or the following slot as delay setup.
        guard rows.count >= keys.count,
              zip(rows, keys).allSatisfy({ lines[$0].hasPrefix($1 + " = ") }),
              !rows.dropFirst(keys.count).contains(where: { row in
                  keys.contains { lines[row].hasPrefix($0 + " = ") }
              }) else { throw Failure.unsupportedLayout("delay_setup") }
        let data = Array(rows.dropFirst(controls.count).prefix(setup.count))
        for (row, key) in zip(data, setup.prefix(6)) {
            let kind: Kind
            switch key {
            case "DelF1Typ", "DelF2Typ":
                // Bundled delay subsettings and older factory patches
                // use different filter tables. Never mix their indices.
                let first = key == "DelF1Typ"
                switch lines[data[first ? 6 : 7]] {
                case "DelF1Ver = 0.000", "DelF2Ver = 0.000":
                    kind = .index(first ? [0, 4, 13, 21, 26, 28, 29, 33, 34, 37] : [4, 21, 26, 34, 36])
                case "DelF1Ver = 1.000", "DelF2Ver = 1.000":
                    kind = .index(first ? [0, 1, 11, 12, 14] : [0, 17])
                default: continue
                }
            default: kind = .decimalToggle
            }
            let field = try Field(lines, index: row, key: key, kind: kind, modulatable: false)
            if case .index(let allowed) = kind {
                guard let value = Int(field.text), allowed.contains(value) else { continue }
            }
            fields[prefix + key] = field
        }
        // The two version rows select type tables and are not switches.
        // Only expose Fat when this filter's version and type both resolved.
        for n in 1...2 where fields[prefix + "DelF\(n)Typ"] != nil {
            let key = "DelF\(n)Fat"
            fields[prefix + key] = try Field(lines, index: data[7 + n], key: key,
                                             kind: .decimalToggle, modulatable: false)
        }
    }

    // Only the first EQ in this source layout has a measured second token.
    // Bind by block position so another EQ in the same rack cannot inherit it.
    private static func pairedLowWidth(_ lines: [String], block: ArraySlice<Int>) -> String? {
        let names = ["Eq3LoGai", "Eq3MiGai", "Eq3HiGai", "Eq3LoFrq", "Eq3MiFrq", "Eq3HiFrq",
                     "Eq3LoBw", "Eq3MiBw", "Eq3HiBw"]
        let rows = block.map { lines[$0] }
        guard rows.count == 15, rows[3] == "ExtraData = n/a", rows[4] == "AutomatableParams = 9",
              rows[5] == "NonAutomatableParams = 0",
              zip(rows.dropFirst(6), names).allSatisfy({ $0.hasPrefix($1 + " = ") }),
              rows[12].hasSuffix(" 0.0033") else { return nil }
        let tokens = rows[12].split(separator: " ")
        guard tokens.count == 4, let value = Double(tokens[2]),
              let text = try? Kind.normalized(4).encode(value, id: "Eq3LoBw"),
              rows[12] == "Eq3LoBw = " + text + " 0.0033" else { return nil }
        let prefix = "SFile = LOGIC_CONTENT/Samples/Alchemy Samples/"
        guard lines.filter({ $0.hasPrefix("SFile = ") }) == [
            prefix + "Sound Effects/Ambience City/Reservoir/Reservoir Balloon FX 16-A-AS01.aaz",
            prefix + "Guitars/Electric Guitars/Guitar Harmonics/Guitar Harmonics A2.wav",
            "SFile = ", "SFile = "
        ] else { return nil }
        return " 0.0033"
    }
}
