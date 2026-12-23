import Foundation

/// Compare all eight snapshots followed by the current performance. Repeated
/// keys also carry XY captions, so retain row order and the original spelling.
struct AlchemyFactoryPerformance: Equatable {
    private let rows: [String]
    let header: [String: String]
    private static let positions = ["PerNum": 0, "PerCur": 1, "PerOctav": 3, "PerModWl": 4, "PerTime": 5]

    init?(_ lines: [String], installed: Bool) {
        guard let start = lines.firstIndex(of: "<perform>"),
              let end = lines[(start + 1)...].firstIndex(where: { $0.hasPrefix("<") }),
              lines[end] == "<filters>", !lines[end...].contains("<perform>") else { return nil }
        var bank = lines[(start + 1)..<end].filter { !$0.isEmpty }
        // Both headers occur with 214 rows. Keep the actual value in
        // the comparison so a change from one to the other still fails.
        guard bank.count == 214, bank[0] == "PerNum = 7" || bank[0] == "PerNum = 8",
              bank[2] == "SnapUpd = 1" || (installed && bank[2] == "SnapUpd = 0"),
              lines[..<start].filter({ $0.hasPrefix("SnapUpd = ") }) == [bank[2]] else { return nil }

        // Preserve the exact saved text. Never infer ranges or the meaning
        // of the wheel index from the installed presets.
        var values = [String: String]()
        for (index, row) in bank.enumerated() {
            let name = String(row.prefix { $0 != " " })
            guard let position = Self.positions[name] else { continue }
            let prefix = name + " = "
            guard position == index, row.hasPrefix(prefix) else { return nil }
            let value = String(row.dropFirst(prefix.count))
            guard Double(value)?.isFinite == true else { return nil }
            values[name] = value
        }
        guard values.count == Self.positions.count else { return nil }
        header = values

        // Both copies are enabled in Logic 13.0.1 exports. Convert only
        // authenticated installed files, never a mismatching native read.
        if installed {
            bank[2] = "SnapUpd = 1"
            for i in bank.indices {
                // Logic strips trailing spaces from performance labels.
                // Leave the separator of an empty caption and all numbers intact.
                let key = bank[i].prefix { $0 != " " }
                guard key.hasSuffix("Lbl") || (16...19).contains(i) && key.hasPrefix("_XyPad") else { continue }
                while bank[i].hasSuffix(" ") && !bank[i].hasSuffix(" = ") { bank[i].removeLast() }
            }
        }
        rows = bank
    }
}

extension AlchemyPatch {
    // Logic reset PerOctav to zero on user-preset load. A mismatch
    // discovered afterwards leaves a different patch in the instrument.
    var hasSupportedPerformanceOctave: Bool {
        let rows = sections.filter { $0.kind == "perform" }.flatMap { $0.fields["PerOctav"] ?? [] }
        return rows.isEmpty || (rows.count == 1 && lines[rows[0]] == "PerOctav = 0")
    }

    /// Logic 13.0.1 updates the selection on this corner move. Predict it
    /// only for readback. Never submit the read-only selector to Logic.
    func expectedTransformSelection(from prior: Self, keys: Set<String>) throws -> Self {
        guard keys == ["performance.x", "performance.y"],
              prior.fields["performance.x"]?.text == "0.000",
              prior.fields["performance.y"]?.text == "1.000",
              fields["performance.x"]?.text == "1.000",
              fields["performance.y"]?.text == "0.000",
              let bank = AlchemyFactoryPerformance(lines, installed: false),
              bank.header["PerNum"] == "7", bank.header["PerCur"] == "0",
              let rows = sections.first(where: { $0.kind == "perform" })?.fields["PerCur"],
              rows.count == 1, let index = rows.first, lines[index] == "PerCur = 0"
        else { return self }
        var predicted = lines
        predicted[index] = "PerCur = 7"
        return try Self(data: Data(predicted.joined(separator: newline).utf8))
    }
}
