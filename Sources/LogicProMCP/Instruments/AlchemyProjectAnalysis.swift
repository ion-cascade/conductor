import Foundation

extension AlchemySampleReadback.AnalysisReload {
    /// For a named project companion only. A reopened non-formant additive
    /// analysis can round more terminal levels than an explicit preset load.
    /// Verify complete timestamp runs around every affected word. The caller
    /// separately checks the original WAV, packaged and managed identities.
    static func projectPayload(_ expected: Data, _ observed: Data, duration: Double, formant: Bool) -> Bool {
        if samePayload(expected, observed, duration: duration) { return true }
        guard !formant, duration.isFinite, duration > 0, expected.count == observed.count,
              expected.count > 24, expected.first == 1, !Task.isCancelled else { return false }
        return expected.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
            observed.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                func word(_ bytes: UnsafeRawBufferPointer, _ i: Int) -> UInt32 {
                    UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: i, as: UInt32.self))
                }
                func value(_ i: Int) -> Float { Float(bitPattern: word(a, i)) }
                guard value(17) == Float(duration) else { return false }
                var i = 0, boundary = 21, differences = 0
                var terminal: (Float, Float)?
                while i < a.count {
                    if i.isMultiple(of: 65536), Task.isCancelled { return false }
                    if a[i] == b[i] { i += 1; continue }
                    guard i >= boundary + 20, i + 4 < a.count, differences < 5,
                          a[i + 4] == 0, b[i + 4] == 0 else { return false }
                    let level = value(i), prior = value(i - 4)
                    let start = value(i - 12), end = value(i - 8)
                    guard level.isNormal, level > 0, level <= 1, level.nextDown.isNormal,
                          word(b, i) == level.nextDown.bitPattern,
                          prior.isNormal, prior > 0, prior < 0.001,
                          (0.000009...0.000011).contains(end - start),
                          abs(Double(start) - duration) <= 0.016,
                          abs(Double(end) - duration) <= 0.016 else { return false }
                    if let terminal, terminal != (start, end) { return false }
                    terminal = (start, end)

                    // The final pair follows a counted sequence of increasing
                    // timestamps on Logic's 256 / 44100 second analysis grid.
                    var cursor = i - 12
                    var previous = Double.infinity
                    while true {
                        guard cursor >= boundary + 4, i - cursor <= 4096 * 4 else { return false }
                        let time = Double(value(cursor))
                        let tick = time * 44100 / 256
                        guard time.isFinite, time >= 0, tick.rounded() < previous,
                              abs(tick - tick.rounded()) <= 0.0001 else { return false }
                        if time == 0 { break }
                        previous = tick.rounded()
                        cursor -= 4
                    }
                    let count = (i - 4 - cursor) / 4
                    guard count >= 4, word(a, cursor - 4) == UInt32(count) else { return false }
                    differences += 1
                    boundary = i + 5
                    i = boundary
                }
                return differences > 0
            }
        }
    }
}
