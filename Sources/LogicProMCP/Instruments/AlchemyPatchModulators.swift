import CoreFoundation
import Foundation

extension AlchemyPatch {
    /// Logic writes an extra seven-step record after the active sequencers.
    /// Preserve it as opaque data, even when all sixteen slots are occupied.
    static func activeSequencers(_ lines: [String], _ sections: [Section]) -> Int {
        let banks = sections.filter { $0.kind == "modulators" }
        let items = sections.filter { $0.kind == "seq" }
        let size = items.count - 1
        guard (1...16).contains(size), banks.count == 1,
              let counts = banks[0].fields["SeqNum"], counts.count == 1,
              lines[counts[0]] == "SeqNum = \(size)", counts[0] < items[0].range.lowerBound,
              zip(items, items.dropFirst()).allSatisfy({ $0.range.upperBound == $1.range.lowerBound - 1 }),
              let steps = items[size].fields["SeqNStep"], steps.count == 1,
              lines[steps[0]] == "SeqNStep = 7" else { return 0 }
        return size
    }

    /// Append native defaults without copying routes or renumbering existing
    /// modulators. Values are requested totals, never counts to append again.
    func growingModulators(_ input: Any) throws -> Self {
        guard let requested = input as? [String: Any], !requested.isEmpty,
              Set(requested.keys).isSubset(of: ["lfo", "envelope", "sequencer"]) else {
            throw Failure.invalidValue("insert_modulators")
        }
        var patch = self
        for key in requested.keys.sorted() {
            guard let number = requested[key] as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let total = Int(exactly: number.doubleValue), (2...16).contains(total) else {
                throw Failure.invalidValue(key)
            }
            patch = try patch.growingBank(key, to: total)
        }
        return patch
    }

    private func growingBank(_ key: String, to total: Int) throws -> Self {
        let kind: String, count: String, type: Int, block: [String]
        switch key {
        case "lfo":
            (kind, count, type) = ("lfo", "LfoNum", 1)
            block = ["<lfo>", "LfoTrig = 0", "LfoBiPol = 1",
                     "LfoShape = Alchemy/Libraries/WaveLfo/Basic/Sine.raw", "LfoSync = 1",
                     "LfoRate = 0.5000", "LfoDelay = 0.0000", "LfoAttck = 0.0000",
                     "LfoPhase = 0.0000", "LegLfoRG = 0", "LegLfRGS = 0", ""]
        case "envelope":
            (kind, count, type) = ("ahdsr", "AhdNum", 2)
            block = ["<ahdsr>", "AhdTrig = 0", "AhdSync = 0", "AhdAttck = 0.0080",
                     "AhdHold = 0.0000", "AhdDecay = 0.5000", "AhdSustn = 1.0000",
                     "AhdRelse = 0.5000", "AhdAttcS = 1", "AhdDecaS = 3", "AhdRelsS = 3", ""]
        case "sequencer":
            (kind, count, type) = ("seq", "SeqNum", 4)
            let ones = String(repeating: "1.000 ", count: 16)
            block = ["<seq>", "SeqTrig = 0", "SeqQuant = 0", "SeqDur = 21", "SeqShuff = 0.0000",
                     "SeqAttck = 0.0000", "SeqSustn = 0.5000", "SeqRelse = 0.0000", "SeqNStep = 16",
                     "Value = " + ones, "Tie =   " + String(repeating: "0     ", count: 16),
                     "Length =" + ones, "Swing = " + String(repeating: "0.500 ", count: 16), ""]
        default: throw Failure.invalidValue(key)
        }
        let items = sections.filter { $0.kind == kind }
        let size = kind == "seq" ? Self.activeSequencers(lines, sections) : items.count
        guard size > 0, size < total, let bank = sections.first(where: { $0.kind == "modulators" }),
              let indices = bank.fields[count], indices.count == 1, let index = indices.first,
              lines[index] == "\(count) = \(size)", index < items[0].range.lowerBound,
              zip(items, items.dropFirst()).allSatisfy({ $0.range.upperBound == $1.range.lowerBound - 1 })
        else { throw Failure.unsupportedLayout(key) }

        // An orphaned route must never become connected by adding a module.
        for i in lines.indices where lines[i].drop(while: { $0 == " " }) == "Type = \(type)" {
            let indent = lines[i].prefix(while: { $0 == " " })
            guard lines.indices.contains(i + 1),
                  (0..<size).contains(where: { lines[i + 1] == "\(indent)Id = \($0)" }) else {
                throw Failure.unsupportedLayout("modulator_route")
            }
        }
        var rows = lines
        rows[index] = "\(count) = \(total)"
        rows.insert(contentsOf: Array(repeating: block, count: total - size).joined(),
                    at: items[size - 1].range.upperBound)
        return try Self(data: Data(rows.joined(separator: newline).utf8))
    }
}
