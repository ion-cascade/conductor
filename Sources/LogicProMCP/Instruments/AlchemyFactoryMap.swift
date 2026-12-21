import Foundation

/// Bind playback settings to their actual source, group and zone. A flat list
/// of nonempty sample paths alone loses empty slots and source boundaries.
struct AlchemyFactoryMap: Equatable {
    static let group = ["GpName", "GpTrig", "GpFadTim", "GpPoly"]
    static let zone = [
        "ZnFile", "ZnKey", "ZnLoKey", "ZnHiKey", "ZnLoVel", "ZnHiVel",
        "ZnFadeL", "ZnFadeR", "ZnFadeT", "ZnFadeB", "ZnFadMod", "ZnLoopE",
        "ZnLoopS", "ZnLoopXE", "ZnLoopXF", "ZnVolume", "ZnTunFin", "ZnTunCrs",
        "ZnPan", "ZnLoopMd", "ZnGroup", "ZnSmpOff", "ZnSmpEnd",
    ]
    private static let keys = Set(["SFile", "ZnNum", "GpNum"] + group + zone)
    private let values: [String]

    init?(_ lines: [String], installed: Bool) {
        var rows = [(String, String)]()
        for line in lines {
            guard let split = line.range(of: " = ") else { continue }
            let key = String(line[..<split.lowerBound])
            guard Self.keys.contains(key) else { continue }
            var value = String(line[split.upperBound...])
            if installed && (key == "SFile" || key == "ZnFile") {
                value = AlchemyFactoryMedia.migrated(value)
            }
            rows.append((key, value))
        }
        // Legacy installed settings omit both sample boundaries. Logic writes
        // explicit zeroes on conversion. Never infer missing native readback.
        let legacy = installed && !rows.contains { $0.0 == "ZnSmpOff" || $0.0 == "ZnSmpEnd" }
        var index = 0
        var result = [String]()
        func take(_ key: String) -> Bool {
            if legacy && (key == "ZnSmpOff" || key == "ZnSmpEnd") {
                result.append("0")
                return true
            }
            guard index < rows.count, rows[index].0 == key else { return false }
            result.append(rows[index].1)
            index += 1
            return true
        }
        for _ in AlchemyPatch.sourceIDs {
            guard take("SFile"), take("ZnNum"), let zones = Int(result.last ?? ""),
                  take("GpNum"), let groups = Int(result.last ?? ""),
                  (0...256).contains(zones), (0...256).contains(groups) else { return nil }
            for _ in 0..<groups {
                guard Self.group.allSatisfy(take) else { return nil }
            }
            for _ in 0..<zones {
                guard Self.zone.allSatisfy(take) else { return nil }
            }
        }
        guard index == rows.count else { return nil }
        values = result
    }
}
