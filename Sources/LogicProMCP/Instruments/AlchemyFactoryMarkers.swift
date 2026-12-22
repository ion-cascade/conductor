import Foundation

/// Installed browser files place the complete slice list in ZnWarpMk.
/// Logic writes a separate four-point warp table when migrating a zone.
struct AlchemyFactoryMarkers {
    struct Table: Equatable {
        let times: [Double]
        let offsets: [Double]

        init?(_ lines: [String], at index: Int, key: String) {
            let prefix = key + " = "
            guard lines.indices.contains(index), lines.indices.contains(index + 2),
                  lines[index].hasPrefix(prefix) else { return nil }
            let header = lines[index].dropFirst(prefix.count).split(separator: " ")
            guard header.count == 2, header[1] == "1", let count = Int(header[0]),
                  (0...512).contains(count) else { return nil }
            func vector(_ row: String) -> [Double]? {
                let cells = row.split(whereSeparator: { $0.isWhitespace })
                guard cells.count == count else { return nil }
                let values = cells.compactMap { Double($0) }
                guard values.count == count, values.allSatisfy(\.isFinite) else { return nil }
                return values
            }
            guard let times = vector(lines[index + 1]), let offsets = vector(lines[index + 2]),
                  times.allSatisfy({ $0 >= 0 }), zip(times, times.dropFirst()).allSatisfy({ $0 <= $1 })
            else { return nil }
            self.times = times
            self.offsets = offsets
        }
    }

    struct Zone {
        let start: Int
        let end: Int
        let warp: Table
        let slices: Table
    }

    let zones: [Zone]

    init?(_ lines: [String]) {
        var zones = [Zone]()
        var start: Int?, end: Int?, warp: Table?
        var active = false
        for (index, line) in lines.enumerated() {
            if line.hasPrefix("ZnFile = ") {
                guard !active else { return nil }
                active = true
            } else if line.hasPrefix("ZnLoopS = ") {
                guard active, start == nil, let value = Int(line.dropFirst(10)) else { return nil }
                start = value
            } else if line.hasPrefix("ZnLoopE = ") {
                guard active, end == nil, let value = Int(line.dropFirst(10)) else { return nil }
                end = value
            } else if line.hasPrefix("ZnWarpMk = ") {
                guard active, warp == nil, let value = Table(lines, at: index, key: "ZnWarpMk") else { return nil }
                warp = value
            } else if line.hasPrefix("ZnSlceMk = ") {
                guard active, let first = start, let last = end, let points = warp,
                      let slices = Table(lines, at: index, key: "ZnSlceMk") else { return nil }
                zones.append(Zone(start: first, end: last, warp: points, slices: slices))
                start = nil
                end = nil
                warp = nil
                active = false
            }
        }
        guard !active, !zones.isEmpty else { return nil }
        self.zones = zones
    }

    // Logic 13.0.1 can expand an installed loop while migrating legacy media.
    // Require an actual frame boundary in the corresponding decoded zone.
    private static func snapped(_ observed: Double, from installed: Double,
                                rate: Double?, start: Bool) -> Bool {
        guard let rate, rate.isFinite, rate > 0 else { return false }
        let frame = observed * rate
        guard frame.isFinite, abs(frame - frame.rounded()) <= 1e-7 else { return false }
        let offset = frame.rounded() - installed * rate
        return start ? abs(offset) <= 1 : (0...2).contains(offset)
    }

    func matches(_ native: Self, rates: [Double?]? = nil,
                 exactLoopEnds: [Int: Double] = [:]) -> Bool {
        guard exactLoopEnds.keys.allSatisfy(zones.indices.contains) else { return false }
        guard native.zones.count == zones.count else { return false }
        if let rates, rates.count != zones.count { return false }
        for (index, source) in zones.enumerated() {
            let observed = native.zones[index]
            guard source.start == observed.start, source.end == observed.end else { return false }
            if !source.slices.times.isEmpty {
                // Bundled settings already have both native tables.
                guard exactLoopEnds[index] == nil, source.slices == observed.slices,
                      source.warp == observed.warp else { return false }
                continue
            }
            let list = observed.slices
            let last = list.times.count - 1
            guard source.warp.times.count == list.times.count,
                  source.start > 0, source.start < source.end, source.end < last,
                  source.warp.offsets == list.offsets else { return false }
            let indices = [0, source.start, source.end, last]
            guard indices.map({ list.times[$0] }) == observed.warp.times,
                  indices.map({ list.offsets[$0] }) == observed.warp.offsets else { return false }
            for i in list.times.indices {
                if i == source.end, let exact = exactLoopEnds[index] {
                    // Both native tables must meet the original final marker.
                    // Do not accept the pre-conversion value or nearby frames.
                    guard list.times[i] == exact, source.warp.times[last] == exact else { return false }
                    continue
                }
                let time = source.warp.times[i]
                if time == list.times[i] { continue }
                let rendered = String(format: "%.16f", locale: Locale(identifier: "en_US_POSIX"), time)
                if Double(rendered) == list.times[i] { continue }
                guard i == source.start || i == source.end,
                      Self.snapped(list.times[i], from: time, rate: rates?[index],
                                   start: i == source.start) else { return false }
            }
        }
        return true
    }
}
