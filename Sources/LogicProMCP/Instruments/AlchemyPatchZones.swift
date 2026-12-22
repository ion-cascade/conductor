import Foundation

extension AlchemyPatch {
    /// Some installed maps carry native bounds outside the MIDI range.
    /// Keep these rows in the fingerprint, never in the editable MIDI fields.
    static func preservedZoneValue(_ lines: [String], _ zone: Section, key: String) -> Int? {
        func matches(_ name: String, _ value: String) -> Bool {
            guard let rows = zone.fields[name], rows.count == 1, let index = rows.first,
                  lines[index] == name + " = " + value else { return false }
            return !lines.indices.contains(index + 1) || !lines[index + 1].hasPrefix("  ")
        }
        if key == "ZnHiKey", matches(key, "139"),
           matches("ZnFile", AlchemyFactoryMedia.token + "Bass/Analog Bass/Analog Wow Bass/Analog Wow Bass C4.wav") {
            return 139
        }
        if key == "ZnKey", matches(key, "-1"),
           matches("ZnFile", AlchemyFactoryMedia.token + "Drums/Unusual Drums/Dark Strike/Dark Strike Crash 1.caf") {
            return -1
        }
        return nil
    }

    /// Only expose the two interior points when both native tables describe
    /// the same simple, unwarped loop. Sliced maps have separate topology.
    static func loopPoints(_ lines: [String], zone: Section) throws -> Field? {
        func row(_ name: String) -> Int? {
            guard let indices = zone.fields[name], indices.count == 1 else { return nil }
            return indices.first
        }
        guard let warp = row("ZnWarpMk"), let slices = row("ZnSlceMk"),
              slices == warp + 3, zone.range.contains(slices + 2),
              let start = row("ZnLoopS"), lines[start] == "ZnLoopS = 1",
              let end = row("ZnLoopE"), lines[end] == "ZnLoopE = 2",
              let offset = row("ZnSmpOff"), lines[offset] == "ZnSmpOff = 0",
              let stop = row("ZnSmpEnd"), lines[stop] == "ZnSmpEnd = 0",
              let table = AlchemyFactoryMarkers.Table(lines, at: warp, key: "ZnWarpMk"),
              let linked = AlchemyFactoryMarkers.Table(lines, at: slices, key: "ZnSlceMk"),
              table == linked, table.times.count == 4, table.times[0] == 0,
              zip(table.times, table.times.dropFirst()).allSatisfy({ $0 < $1 }),
              table.offsets.allSatisfy({ $0 == 0 }),
              lines[warp + 1] == lines[slices + 1], lines[warp + 1].hasSuffix("\t"),
              lines[warp + 1].split(separator: "\t", omittingEmptySubsequences: false).count == 5
        else { return nil }
        return try Field(lines, index: warp + 1, key: "ZnWarpMk",
                         kind: .loopPoints(limit: table.times[3]), modulatable: false)
    }

    func checkLoopFade(id: String, source: String, zone: String) throws {
        guard fields[source + "granular.enabled"]?.text == "1",
              fields[source + "granular.mode"]?.text == "1",
              let flag = fields[zone + "loop_crossfade"] else { throw Failure.unavailable(id) }
        if flag.text == "0" && id == zone + "loop_crossfade" { return }
        guard flag.text == "1", let mode = fields[zone + "loop_mode"]?.text, ["1", "2"].contains(mode)
        else { throw Failure.unavailable(id) }
        // The four warp points delimit the sample and its loop. The fade
        // consumes both the lead-in and the final portion of the loop.
        guard let section = sections.first(where: { $0.kind == "zone" && $0.range.contains(flag.range.lowerBound) }),
              let rows = section.fields["ZnWarpMk"], rows.count == 1, let row = rows.first,
              section.range.contains(row + 2),
              let table = AlchemyFactoryMarkers.Table(lines, at: row, key: "ZnWarpMk"),
              table.times.count == 4, table.offsets.allSatisfy({ $0 == 0 }),
              let seconds = Double(fields[zone + "loop_crossfade_seconds"]?.text ?? ""),
              seconds > 0, seconds <= table.times[1] - table.times[0],
              seconds <= table.times[2] - table.times[1] else { throw Failure.invalidValue(id) }
    }

    struct ZoneInput: Decodable, Sendable {
        // Allow one sample per MIDI key while keeping the existing total
        // input byte limit and decoded audio budget independent of map size.
        static let countRange = 2...128

        let path: String
        let key: Int
        let lowKey: Int
        let highKey: Int
        let lowVelocity: Int
        let highVelocity: Int

        enum CodingKeys: String, CodingKey, CaseIterable {
            case path, key
            case lowKey = "low_key", highKey = "high_key"
            case lowVelocity = "low_velocity", highVelocity = "high_velocity"
        }

        var valid: Bool {
            !path.isEmpty && (0...127).contains(key)
                && lowKey >= 0 && lowKey <= highKey && highKey <= 127
                && lowVelocity >= 0 && lowVelocity <= highVelocity && highVelocity <= 127
        }

        func overlaps(_ other: ZoneInput) -> Bool {
            lowKey <= other.highKey && other.lowKey <= highKey
                && lowVelocity <= other.highVelocity && other.lowVelocity <= highVelocity
        }

        static func validated(_ entries: [ZoneInput]) -> Bool {
            guard countRange.contains(entries.count), entries.allSatisfy(\.valid) else { return false }
            return entries.indices.allSatisfy { i in
                !entries.prefix(i).contains(where: entries[i].overlaps)
            }
        }
    }

    /// Start with the instrument's own empty zone, retaining all unedited
    /// fields and original group settings. Replace only this source's zone.
    mutating func importZones(_ entries: [ZoneInput], samples: [AlchemyLibrary.Sample],
                              source: String, mode: String) throws {
        guard ZoneInput.validated(entries), entries.count == samples.count,
              let first = samples.first, samples.allSatisfy({ $0.frames > 2 }),
              zip(entries, samples).allSatisfy({ $0.path.utf8.elementsEqual($1.url.path.utf8) }),
              let ordinal = Self.sourceIDs.firstIndex(of: source) else { throw Failure.invalidValue("zones") }
        let music = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music", isDirectory: true)
        guard Set(samples.map { $0.url.lastPathComponent.lowercased() }).count == samples.count,
              samples.allSatisfy({ $0.url.pathExtension == "wav"
                  && $0.url.deletingLastPathComponent().path.utf8.elementsEqual(music.path.utf8)
                  && !$0.url.lastPathComponent.contains(":") && !$0.url.lastPathComponent.contains("\\")
              }) else { throw Failure.invalidValue("zone_path") }
        var prepared = self
        try prepared.importSample(url: first.url, frames: first.frames, source: source, mode: mode)
        guard let pos = prepared.sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              prepared.sections.indices.contains(pos + 1),
              let count = prepared.sections[pos].fields["ZnNum"]?.first else { throw Failure.unavailable(source) }
        let zone = prepared.sections[pos + 1]
        guard zone.kind == "zone" else { throw Failure.unsupportedLayout("zone") }
        let range = (zone.range.lowerBound - 1)..<zone.range.upperBound
        var rows = prepared.lines
        rows[count] = "ZnNum = " + String(entries.count)
        var mapped = [String]()
        for entry in entries {
            var slice = prepared.lines[range]
            for (key, text) in [("ZnFile", entry.path), ("ZnKey", String(entry.key)),
                                ("ZnLoKey", String(entry.lowKey)), ("ZnHiKey", String(entry.highKey)),
                                ("ZnLoVel", String(entry.lowVelocity)), ("ZnHiVel", String(entry.highVelocity))] {
                guard let positions = zone.fields[key], positions.count == 1, let index = positions.first,
                      Self.validPath(text) else { throw Failure.unsupportedLayout(key) }
                slice[index] = key + " = " + text
            }
            mapped.append(contentsOf: slice)
        }
        rows.replaceSubrange(range, with: mapped)
        self = try Self(data: Data(rows.joined(separator: newline).utf8))
    }
}
