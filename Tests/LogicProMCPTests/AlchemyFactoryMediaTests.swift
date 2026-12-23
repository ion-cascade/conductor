#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyFactoryMediaTests {
    @Test func legacyMapsBindOrderedZonesAndRejectMissingMedia() throws {
        let fixture = AlchemySampleReadbackTests()
        try fixture.fixture { home, _, _, _ in
            let root = home.appendingPathComponent("Music/Logic Pro Library.bundle/Samples/Alchemy Samples")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try fixture.audio(root.appendingPathComponent("First.wav"))
            try fixture.audio(root.appendingPathComponent("Next.wav"), changed: true)
            let first = AlchemyFactoryMedia.token + "First.wav"
            let next = AlchemyFactoryMedia.token + "Next.wav"
            let instrument = AlchemyFactoryMedia.instrument + "Map.exs"
            let media = AlchemyFactoryMedia(home: home, decoder: AlchemySampleReadback.Decoder())
            let reference = try #require(try media.identity(source: instrument, zones: [first, next]))
            let reordered = try #require(try media.identity(source: instrument, zones: [next, first]))
            #expect(reference != reordered)
            for other in ["", first + "/..", AlchemyFactoryMedia.token + "../First.wav",
                          AlchemyFactoryMedia.token + "Missing.wav", "/tmp/Next.wav"] {
                #expect(throws: AlchemySampleReadback.Failure.self) {
                    try media.identity(source: instrument, zones: [first, other])
                }
            }
            try media.decoder.renew()
        }
    }

    @Test func factoryAnalysisRequiresBoundPathAndBytes() throws {
        let fixture = AlchemySampleReadbackTests()
        try fixture.fixture { home, _, _, _ in
            let root = home.appendingPathComponent("Music/Logic Pro Library.bundle/Samples/Alchemy Samples")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let url = root.appendingPathComponent("Tone.aaz")
            let path = AlchemyFactoryMedia.token + "Tone.aaz"
            var bytes = Data([65, 65, 90, 8, 65, 0, 1, 2, 3])
            try bytes.write(to: url)
            let patch = try fixture.patch(source: path, zone: path)
            let a = try AlchemySampleReadback.observe(patch, exportedAt: nil, home: home)
            #expect(a.patch.samplePaths == [path, path])
            #expect(a.patch.analysisSource == nil)
            bytes[8] = 4
            try bytes.write(to: url)
            let b = try AlchemySampleReadback.observe(patch, exportedAt: nil, home: home)
            #expect(a.sampleDigest != b.sampleDigest)
            bytes[0] = 0
            try bytes.write(to: url)
            #expect(throws: AlchemySampleReadback.Failure.layout) {
                try AlchemySampleReadback.observe(patch, exportedAt: nil, home: home)
            }
        }
    }
}
#endif
