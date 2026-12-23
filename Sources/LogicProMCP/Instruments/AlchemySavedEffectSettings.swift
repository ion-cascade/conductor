import Foundation

extension AlchemyPatch {
    // The native setup rows are not part of a slot's automation block.
    // Keep their original precision and never interpret them as slider values.
    private static let compressorControls = ["CoPAttck", "CoPRelse", "CoPThrsh", "CoPRatio", "CoPIGain", "CoPOGain"]
    private static let waveControls = ["WSMix", "WSPrGain", "WSPrFreq", "WSPoGain", "WSPoFreq"]
    private static let compressorSetup = ["CoPBasMd"]
    private static let waveSetup = ["WSPrRoll", "WSPoRoll", "WsBipolr"]
    private static let savedKeys = Set(compressorSetup + waveSetup)

    static func savedEffectSettings(_ lines: [String], rows: ArraySlice<Int>,
                                    type: Int) throws -> [String: String]? {
        let payload = rows.dropFirst(6)
        let names = payload.map { String(lines[$0].prefix { $0 != " " }) }
        let controls = type == 22 ? compressorControls : waveControls
        let setup = type == 22 ? compressorSetup : waveSetup
        let known = type == 22 || type == 23
        // Preserve unrelated formats, including shorter automation-only effects.
        // A bad count must never make a setup key writable.
        let header = Array(rows.prefix(6))
        guard header.count == 6 else { throw Failure.unsupportedLayout("effect") }
        guard names.contains(where: savedKeys.contains) ||
                (known && lines[header[5]] == "NonAutomatableParams = \(setup.count)") else { return nil }
        guard known, lines[header[3]] == "ExtraData = n/a",
              lines[header[4]] == "AutomatableParams = \(controls.count)",
              lines[header[5]] == "NonAutomatableParams = \(setup.count)",
              names.starts(with: controls + setup),
              !names.dropFirst(controls.count + setup.count).contains(where: {
                  savedKeys.contains($0) || controls.contains($0)
              }) else { throw Failure.unsupportedLayout("effect_setup") }
        var result = [String: String]()
        for (row, key) in zip(payload.dropFirst(controls.count), setup) {
            let value = String(lines[row].dropFirst(key.count + 3))
            guard lines[row] == key + " = " + value,
                  value.range(of: #"^(0\.[0-9]{3}|1\.000)$"#, options: .regularExpression) != nil,
                  !lines.indices.contains(row + 1) || !lines[row + 1].hasPrefix(" ") else {
                throw Failure.unsupportedLayout(key)
            }
            result[key] = value
        }
        return result
    }
}
