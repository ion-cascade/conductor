import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyMorphSliceTests {
    private func le(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }

    private func wave(_ payload: Data) -> Data {
        Data("RIFF".utf8) + le(UInt32(payload.count + 4)) + Data("WAVE".utf8) + payload
    }

    private func chunk(_ key: String, _ data: Data) -> Data {
        Data(key.utf8) + le(UInt32(data.count)) + data
    }

    private func parse(_ bytes: Data) throws -> AlchemyMorphSlices? {
        try AlchemyMorphSlices.read(size: bytes.count, frames: 100, rate: 100) { offset, count in
            try #require(offset >= 0 && offset + count <= bytes.count)
            return bytes.subdata(in: offset..<(offset + count))
        }
    }

    @Test func keepsSubframeAnalysisLoops() throws {
        let rows = ["ZnFile = sample.aaz", "ZnLoopS = 2", "ZnLoopE = 3", "ZnWarpMk = 5 1",
                    "0 0.01 0.87800795 0.87800795 3.07521534", "0 0 0 0 0", "ZnSlceMk = 0 1", "", ""]
        let zone = try #require(AlchemyFactoryMarkers(rows)?.zones.first)
        let slices = try #require(AlchemyMorphSlices.analysis(zone))
        #expect(slices.times == [0, 0.87800795, 0.87800795, 3.07521534])
        var changed = rows
        changed[5] = "0 0 0 0.1 0"
        let shifted = try #require(AlchemyFactoryMarkers(changed)?.zones.first)
        #expect(AlchemyMorphSlices.analysis(shifted) == nil)
    }

    @Test func preservesNativeSamplePrecision() throws {
        let bytes = wave(chunk("data", Data()))
        let table = try #require(try AlchemyMorphSlices.read(size: bytes.count, frames: 184480, rate: 44100) {
            bytes.subdata(in: $0..<($0 + $1))
        })
        #expect(table.times == [0, 0, 4.1832426303854877, 4.1832426303854877])
    }

    @Test func readsForwardLoopAndSkipsPaddedChunks() throws {
        let prefix = chunk("JUNK", Data([7])) + Data([0])
        var sampler = Data(repeating: 0, count: 60)
        sampler[28] = 1
        sampler[44] = 15
        sampler[48] = 75
        let body = chunk("smpl", sampler)
        let loop = try #require(try parse(wave(prefix + body)))
        #expect(loop.times == [0, 0.15, 0.76, 1.01])
        sampler[28] = 0
        let plain = try #require(try parse(wave(chunk("smpl", sampler))))
        #expect(plain.times == [0, 0, 1.01, 1.01])
        #expect(try parse(wave(body + body)) == nil)
        #expect(try parse(wave(body.dropLast())) == nil)
        sampler[28] = 1
        for (index, value) in [(28, 2), (32, 1), (40, 1), (44, 76), (48, 101), (52, 1), (56, 1)] {
            var bad = sampler
            bad[index] = UInt8(value)
            #expect(try parse(wave(chunk("smpl", bad))) == nil)
        }
    }

    @Test func waveLoopEndStopsAtDecodedLength() throws {
        var sampler = Data(repeating: 0, count: 60)
        sampler[28] = 1
        sampler[44] = 15
        for end: UInt8 in [99, 100] {
            sampler[48] = end
            let loop = try #require(try parse(wave(chunk("smpl", sampler))))
            #expect(loop.times == [0, 0.15, 1, 1.01])
        }
        sampler[44] = 100
        #expect(try parse(wave(chunk("smpl", sampler))) == nil)
        sampler[44] = 15
        sampler[48] = 101
        #expect(try parse(wave(chunk("smpl", sampler))) == nil)
    }

    @Test func usesExclusiveCAFRegionEnd() throws {
        func big<T: FixedWidthInteger>(_ value: T) -> Data {
            withUnsafeBytes(of: value.bigEndian) { Data($0) }
        }
        func cafChunk(_ name: String, _ body: Data) -> Data {
            Data(name.utf8) + big(UInt64(body.count)) + body
        }
        var region = Data(repeating: 0, count: 76)
        region[7] = 1
        region[11] = 1
        region[15] = 3
        region[19] = 2
        region[20..<24] = Data("slbg".utf8)
        region[24..<32] = big(15.0.bitPattern)
        region[35] = 1
        region[48..<52] = Data("slen".utf8)
        region[52..<60] = big(75.0.bitPattern)
        region[63] = 2
        var instrument = Data(repeating: 0, count: 28)
        instrument[19] = 1
        let header = Data("caff".utf8) + Data([0, 1, 0, 0])
        let prefix = header + cafChunk("inst", instrument)
        let table = try #require(try parse(prefix + cafChunk("regn", region)))
        #expect(table.times == [0, 0.15, 0.75, 1.01])
        #expect(try parse(prefix) == nil)
        #expect(try parse(header + cafChunk("regn", region)) == nil)
        for end in [Double.nan, 14.0, 15.0, 99.5, 101.0] {
            region[52..<60] = big(end.bitPattern)
            #expect(try parse(prefix + cafChunk("regn", region)) == nil)
        }
    }

    @Test func rejectsUnsupportedRegionsAndTruncatedChunks() throws {
        let header = Data("caff".utf8) + Data([0, 1, 0, 0])
        let length = Data(repeating: 0, count: 8)
        let plain = try #require(try parse(header + Data("data".utf8) + length))
        #expect(plain.times == [0, 0, 1.01, 1.01])
        for key in ["inst", "mark", "regn"] {
            #expect(try parse(header + Data(key.utf8) + length) == nil)
        }
        #expect(try parse(header + Data("data".utf8) + Data(repeating: 255, count: 8)) == nil)
        #expect(try parse(wave(Data("smpl".utf8))) == nil)
        #expect(try parse(wave(chunk("smpl", Data(repeating: 0, count: 20)))) == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_MORPH_MARKERS"] != nil))
    func checksEveryInstalledMorphRevision() throws {
        let library = AlchemyLibrary()
        var missing = Set<String>()
        var total = 0
        for entry in try library.catalog() where entry.origin == "factory" {
            let file = try library.read(entry)
            guard String(decoding: file.data, as: UTF8.self).split(whereSeparator: { $0.isNewline })
                .contains("MorAll = 3") else { continue }
            total += 1
            let candidate = try AlchemyInstalledPreset(file, home: library.home)
            if !candidate.hasSliceEvidence { missing.insert(entry.name) }
        }
        #expect(total == 23)
        #expect(missing.isEmpty)
    }
}
