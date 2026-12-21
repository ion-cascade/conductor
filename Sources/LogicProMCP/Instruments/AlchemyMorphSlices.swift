import Foundation

/// Mode 3 keeps the installed warp points. The four slice times come
/// from the zone's own sample, even when zones share a file but have
/// different warp points. Only use with revision-verified factory media.
struct AlchemyMorphSlices: Equatable {
    let times: [Double]

    static let emptyZone = Self(times: [0, 1, 1.49230766, 1.5])

    // The verified analysis files keep their original time base, including
    // repeated loop points. Never snap those positions to PCM frames.
    static func analysis(_ zone: AlchemyFactoryMarkers.Zone) -> Self? {
        let times = zone.warp.times
        guard times.count == 5, zone.start == 2, zone.end == 3,
              zone.warp.offsets.allSatisfy({ $0 == 0 }) else { return nil }
        return Self(times: [times[0], times[zone.start], times[zone.end], times[4]])
    }

    // File end is one frame beyond the decoded length. WAV sampler loops
    // include their final frame. CAF sustain regions already exclude it.
    // Round only to the precision of the native ACP serialization.
    private static func projection(frames: Int64, rate: Double, loop: Range<Int64>?) -> Self? {
        guard frames > 0, frames < Int64.max, rate > 0, rate.isFinite else { return nil }
        let last = frames + 1
        let first = loop?.lowerBound ?? 0
        let end = loop?.upperBound ?? last
        guard first >= 0, end <= last else { return nil }
        // Foundation's locale-aware formatter truncates significant
        // digits. Logic uses the C formatter even for fractional frames.
        let times = [0, first, end, last].map { frame in
            Double(String(format: "%.16f", Double(frame) / rate))
        }.compactMap { $0 }
        guard times.count == 4, times.allSatisfy(\.isFinite) else { return nil }
        return Self(times: times)
    }

    /// Skip the audio payload. Reject ambiguous or unsupported loop
    /// metadata instead of treating it as an unlooped recording.
    static func read(size: Int, frames: Int64, rate: Double,
                     bytes: (Int, Int) throws -> Data) throws -> Self? {
        guard size >= 12 else { return nil }
        let header = try bytes(0, 12)
        let caf = header.starts(with: "caff".utf8)
        guard caf || (header.starts(with: "RIFF".utf8) && header.suffix(4).elementsEqual("WAVE".utf8))
        else { return nil }
        var offset = caf ? 8 : 12
        var seen = false
        var instrument = false
        var loop: Range<Int64>?
        let width = caf ? 12 : 8
        for _ in 0..<256 {
            if offset == size {
                guard !caf || instrument == (loop != nil) else { return nil }
                return projection(frames: frames, rate: rate, loop: loop)
            }
            guard size - offset >= width else { return nil }
            let chunk = try bytes(offset, width)
            guard chunk.count == width else { return nil }
            let length = chunk.withUnsafeBytes { raw in
                caf ? Int64(bigEndian: raw.loadUnaligned(fromByteOffset: 4, as: Int64.self)) :
                    Int64(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self)))
            }
            offset += width
            guard length >= 0, length <= size - offset else { return nil }
            if caf {
                if chunk.starts(with: "regn".utf8) {
                    guard loop == nil, length == 76,
                          let region = sustainRegion(try bytes(offset, 76), frames: frames) else { return nil }
                    loop = region
                } else if chunk.starts(with: "inst".utf8) {
                    guard !instrument, length == 28 else { return nil }
                    let data = try bytes(offset, 28)
                    // Only the measured sustain region (ID 1), no release region.
                    guard data.count == 28, data.suffix(16).elementsEqual(
                        [0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0]) else { return nil }
                    instrument = true
                } else if chunk.starts(with: "mark".utf8) { return nil }
            } else if chunk.starts(with: "smpl".utf8) {
                guard !seen, length == 36 || length == 60 else { return nil }
                seen = true
                let data = try bytes(offset, Int(length))
                guard data.count == length else { return nil }
                func word(_ position: Int) -> Int64 {
                    data.withUnsafeBytes {
                        Int64(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: position, as: UInt32.self)))
                    }
                }
                guard word(32) == 0 else { return nil }
                switch word(28) {
                case 0: break
                case 1:
                    guard length == 60, word(40) == 0, word(44) <= word(48),
                          word(52) == 0, word(56) == 0 else { return nil }
                    // Logic caps a WAV sustain loop at the decoded length.
                    // Only the separate final slice can extend one frame past it.
                    let start = word(44), end = word(48)
                    guard start < frames, end <= frames else { return nil }
                    loop = start..<(end == frames ? frames : end + 1)
                default: return nil
                }
            }
            offset += Int(length)
            if !caf && offset < size && length % 2 == 1 { offset += 1 }
        }
        return nil
    }

    private static func sustainRegion(_ data: Data, frames: Int64) -> Range<Int64>? {
        // One forward loop with two markers, in frame units.
        guard data.count == 76 else { return nil }
        func word(_ offset: Int) -> UInt32 {
            data.withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
        }
        func frame(_ offset: Int) -> Int64? {
            let bits = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) }
            return Int64(exactly: Double(bitPattern: UInt64(bigEndian: bits)))
        }
        guard word(0) == 0, word(4) == 1, word(8) == 1, word(12) == 3, word(16) == 2,
              data[20..<24].elementsEqual("slbg".utf8), data[48..<52].elementsEqual("slen".utf8),
              word(32) == 1, word(60) == 2, let start = frame(24), let end = frame(52),
              start >= 0, start < end, end <= frames else { return nil }
        return start..<end
    }

    func matches(_ table: AlchemyFactoryMarkers.Table) -> Bool {
        table.times == times && table.offsets == [0, 0, 0, 0]
    }
}
