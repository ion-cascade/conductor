import Foundation

extension AlchemyPatch {
    /// Vector rows have fixed-width prefixes, including significant spaces.
    /// Bind whole rows to preserve timing, step count and neighbouring banks.
    static func bindSteps(_ lines: [String], _ section: Section, into result: inout [String: Field]) throws {
        let arp = section.kind == "arp"
        let countKey = arp ? "arpNumSteps" : "SeqNStep"
        guard let markers = section.fields[countKey] else { return }
        guard markers.count == (arp ? 80 : 1) else { throw Failure.unsupportedLayout(countKey) }
        for (bank, start) in markers.enumerated() {
            guard let count = Int(lines[start].dropFirst(countKey.count + 3)), (1...128).contains(count)
            else { throw Failure.unsupportedLayout(countKey) }
            let end = bank + 1 < markers.count ? markers[bank + 1] : section.range.upperBound
            var row = start + 1
            let prefix: String
            var columns = [("Tie =   ", "ties"), ("Length =", "lengths"), ("Swing = ", "swing")]
            if arp {
                guard row < end else { throw Failure.unsupportedLayout("ArpDefault") }
                if lines[row] == "ArpDefault = 1" { continue }
                guard lines[row] == "ArpDefault = 0" else { throw Failure.unsupportedLayout("ArpDefault") }
                row += 1
                prefix = "arp.pattern.\(bank + 1)."
                columns += [("Amp =   ", "amplitude"), ("Tune =  ", "tune"), ("Pan =   ", "pan"),
                            ("ArpMod1=", "mod1"), ("ArpMod2=", "mod2"), ("StrmRat=", "strum")]
            } else {
                prefix = "sequencer.\(section.ordinal).steps."
                columns.insert(("Value = ", "values"), at: 0)
            }
            for (key, name) in columns {
                guard row < end, lines[row].hasPrefix(key) else { throw Failure.unsupportedLayout(prefix + name) }
                result[prefix + name] = try Field(lines, index: row, key: key,
                    kind: .steps(count: count, ties: name == "ties"), modulatable: false)
                row += 1
            }
        }
    }
}

extension AlchemyPatch {
    /// MSEG and modulation map points are column-aligned across three
    /// tab-terminated rows. Loop endpoints index this envelope’s own points.
    static func bindCurve(_ lines: [String], _ section: Section, into result: inout [String: Field]) throws {
        let envelope = section.kind == "mseg"
        let key = envelope ? "MsegEnv" : "MmpMap"
        guard let positions = section.fields[key] else { return }
        guard positions.count == 1, let start = positions.first, section.range.contains(start + 3)
        else { throw Failure.unsupportedLayout(key) }
        let header = lines[start].dropFirst(key.count + 3).split(separator: " ")
        guard header.count == 2, header[1] == "2", let count = Int(header[0]), (1...4096).contains(count)
        else { throw Failure.unsupportedLayout(key) }
        let prefix = (envelope ? "mseg" : "modulation_map") + ".\(section.ordinal)."
        if envelope, section.fields["MsgLoopS"] != nil || section.fields["MsgLoopE"] != nil {
            let indices = Array(0..<count)
            var low = 0
            for (key, name) in [("MsgLoopS", "loop_start"), ("MsgLoopE", "loop_end")] {
                guard let rows = section.fields[key], rows.count == 1, let index = rows.first else {
                    throw Failure.unsupportedLayout(key)
                }
                let field = try Field(lines, index: index, key: key, kind: .index(indices), modulatable: false)
                guard let point = Int(field.text), point >= low, point < count else {
                    throw Failure.unsupportedLayout(key)
                }
                low = point
                result[prefix + name] = field
            }
        }
        for (axis, name) in [envelope ? "times" : "positions", "levels", "curves"].enumerated() {
            let kind = Kind.curve(count: count, horizontal: axis == 0, time: envelope && axis == 0)
            result[prefix + name] = try Field(lines, index: start + axis + 1, key: key,
                                               kind: kind, modulatable: false)
        }
    }
}
