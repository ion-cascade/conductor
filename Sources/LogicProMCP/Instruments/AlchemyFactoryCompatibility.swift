// Compare the playback flags in their owning sections, including each
// individual LFO. A missing row must not shift the next instance into its
// place. These are raw saved values, not a list of editable parameters.
struct AlchemyFactoryCompatibility: Equatable {
    static let layouts = [
        "<alchemypreset>": ["LegSpGai", "LegBtRed", "LegPorta", "LegClip", "LegSpVol",
                            "LegArpSu", "LegAdGai", "LegGrFB", "LegEfAmp"],
        "<arp>": ["LegArpKl", "LegV1Arp"],
        "<morph>": ["LegLogN", "LegXfad", "LegMorph", "LegPchMr"],
        "<source>": ["SMorph", "SIntKSw", "SPCorMd"],
        "<lfo>": ["LegLfoRG", "LegLfRGS"]
    ]
    private static let keys = Set(layouts.values.joined())
    private let rows: [String]

    /// Keep the native text, including decimal precision. Source arrays run
    /// from A to D and LFO arrays follow the order of the saved sections.
    var report: [String: [String]] {
        var result = [String: [String]]()
        for row in rows where row.first != "<" {
            let key = String(row.prefix { $0 != " " })
            result[key, default: []].append(String(row.dropFirst(key.count + 3)))
        }
        return result
    }

    init?(_ lines: [String], installed: Bool = false) {
        var positions = [String: Int]()
        var remaining = ArraySlice<String>()
        var collected = [String]()
        for line in lines {
            if line.first == "<" {
                guard remaining.isEmpty else { return nil }
                if let layout = Self.layouts[line] {
                    positions[line, default: 0] += 1
                    remaining = layout[...]
                    collected.append(line)
                }
                continue
            }
            guard line.first == "L" || line.first == "S",
                  let end = line.firstIndex(of: " ") else { continue }
            let key = String(line[..<end])
            guard Self.keys.contains(key) else { continue }
            // Logic emits both decimal rows when loading an older preset.
            // Only an authenticated input may omit the complete pair.
            if installed, key == "LegMorph", remaining.first == "LegLogN" {
                collected += ["LegLogN = 0.000", "LegXfad = 0.000"]
                remaining = remaining.dropFirst(2)
            }
            guard remaining.popFirst() == key else { return nil }
            if key == "SIntKSw" {
                guard line == "SIntKSw = 0.0000" else { return nil }
            } else if key == "LegLogN" || key == "LegXfad" {
                guard line == key + " = 0.000" else { return nil }
            } else {
                guard line == key + " = 0" || line == key + " = 1" else { return nil }
            }
            collected.append(line)
        }
        guard remaining.isEmpty, positions["<alchemypreset>"] == 1, positions["<arp>"] == 1,
              positions["<morph>"] == 1, positions["<source>"] == 4 else { return nil }
        rows = collected
    }
}

/// Preserve the saved flags. Spectral mode and source enablement alone
/// cannot predict them. Some authenticated library files predate all four.
struct AlchemySpectralGain: Equatable {
    let values: [String: String]

    init?(_ lines: [String], installed: Bool = false) {
        let sources = ["a", "b", "c", "d"]
        var found = false
        var inside = false
        var flags = [String: String]()
        for line in lines {
            if line.first == "<" {
                inside = line == "<extensions>"
                if inside {
                    guard !found else { return nil }
                    found = true
                }
                continue
            }
            guard line.first == "S", line.prefix(while: { $0 != " " }).hasSuffix("LegacySpectralNoiseGain") else { continue }
            let index = flags.count
            guard inside, index < sources.count, let bit = line.last, bit == "0" || bit == "1",
                  line == "S\(index + 1)LegacySpectralNoiseGain = \(bit)" else { return nil }
            flags[sources[index]] = String(bit)
        }
        guard flags.count == sources.count || (installed && flags.isEmpty) else { return nil }
        values = flags
    }

    func matchesNative(_ lines: [String]) -> Bool {
        guard let native = Self(lines) else { return false }
        return values.isEmpty || values == native.values
    }
}
