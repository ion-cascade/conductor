import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyProjectAnalysisTests {
    typealias Reload = AlchemySampleReadback.AnalysisReload

    private func sample(_ level: Float, records: Int = 5, count: UInt32 = 4, tick: Float = 1,
                        final: Float = 259, prior: Float = 0.00002) -> Data {
        var bytes = Data([1])
        func append(_ bits: UInt32) {
            var le = bits.littleEndian
            withUnsafeBytes(of: &le) { bytes.append(contentsOf: $0) }
        }
        for value: Float in [1, 0, 0, 0, 1.5] { append(value.bitPattern) }
        let last = final * 256 / 44100
        for _ in 0..<records {
            append(count)
            for v: Float in [0, tick * 256 / 44100, last, last + 0.00001, prior, level] { append(v.bitPattern) }
            bytes.append(0)
        }
        return bytes
    }

    @Test func projectReencodingRequiresMatchingTerminalRuns() {
        let level: Float = 0.23357391357421875
        let down = level.nextDown
        let before = sample(level), after = sample(down)
        func accepts(_ a: Data, _ b: Data) -> Bool {
            Reload.projectPayload(a, b, duration: 1.5, formant: false)
        }
        #expect(accepts(before, after))
        #expect(!Reload.samePayload(before, after, duration: 1.5))
        #expect(!Reload.projectPayload(before, after, duration: 1.5, formant: true))
        #expect(!Reload.projectPayload(before, after, duration: 1.49, formant: false))
        #expect(!accepts(after, before))
        #expect(!accepts(before, sample(down.nextDown)))
        #expect(!accepts(sample(level, records: 6), sample(down, records: 6)))
        #expect(!accepts(sample(level, count: 5), sample(down, count: 5)))
        #expect(!accepts(sample(level, prior: 1), sample(down, prior: 1)))
        for tick: Float in [0, 1.5, .nan, .infinity, 259] {
            #expect(!accepts(sample(level, tick: tick), sample(down, tick: tick)))
        }
        let extra = sample(level, records: 1, final: 258).dropFirst(21)
        let changed = sample(down, records: 1, final: 258).dropFirst(21)
        #expect(!accepts(sample(level, records: 1) + extra, sample(down, records: 1) + changed))
        for i in [0, 17, 21, 29, after.count - 1] {
            var altered = after
            altered[i] ^= 1
            #expect(!accepts(before, altered))
        }
        #expect(!accepts(before, after.dropLast()))
        #expect(!accepts(Data(), Data()))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VISIBLE"] != nil))
    func reopenedAdditiveProject() throws {
        let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_VISIBLE"])
        let project = URL(fileURLWithPath: path, isDirectory: true)
        func read(_ name: String) throws -> AlchemySampleReadback.Observation {
            let file = project.deletingLastPathComponent().appendingPathComponent(name + "118.acp")
            let patch = try AlchemyPatch(data: Data(contentsOf: file))
            return try AlchemySampleReadback.observe(patch, exportedAt: file, project: project)
        }
        let before = try read("visibleedit")
        try #require(before.sampleDigest != nil && before.additiveExports.isEmpty)
        let after = try read("visibleback")
        let repeatRead = try read("visibleagain")
        #expect(after.additiveExports.count == 1)
        #expect(after.additiveExports["a"] != nil)
        #expect(after.additiveExports == repeatRead.additiveExports)
        for observation in [after, repeatRead] {
            #expect(observation.patch.soundFingerprint == before.patch.soundFingerprint)
            #expect(observation.sampleDigest == before.sampleDigest)
            #expect(observation.sourceDigests == before.sourceDigests)
        }
    }
}
