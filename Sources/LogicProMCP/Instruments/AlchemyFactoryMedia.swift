import Foundation

/// Logic migrates paths when loading legacy library settings. Preserve the
/// native LOGIC_CONTENT token on disk while binding each zone to installed
/// bytes. An old EXS label identifies the map, not an audio file.
struct AlchemyFactoryMedia {
    private typealias Failure = AlchemySampleReadback.Failure
    static let token = "LOGIC_CONTENT/Samples/Alchemy Samples/"
    static let legacy = "/Library/Application Support/com.apple.musicapps.content/Samples/Alchemy Samples/"
    static let instrument = "/Library/Application Support/Logic/Alchemy Samples/"
    let home: URL
    let decoder: AlchemySampleReadback.Decoder

    static func valid(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count < 4096,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              name.rangeOfCharacter(from: .newlines) == nil else { return false }
        return name.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains(":") && !$0.contains("\\")
        }
    }

    static func migrated(_ name: String) -> String {
        name.hasPrefix(legacy) ? token + name.dropFirst(legacy.count) : name
    }

    private func file(_ path: String) throws -> URL {
        guard path.hasPrefix(Self.token) else { throw Failure.path }
        let name = String(path.dropFirst(Self.token.count))
        guard Self.valid(name) else { throw Failure.path }
        return home.appendingPathComponent("Music/Logic Pro Library.bundle/Samples/Alchemy Samples")
            .appendingPathComponent(name, isDirectory: false)
    }

    // Reuse the PCM identity already decoded for the factory comparison.
    func zoneRate(_ path: String) throws -> Double? {
        guard !path.isEmpty else { return nil }
        let url = try file(path)
        guard url.pathExtension.lowercased() != "aaz" else { return nil }
        return try decoder.audio(url, factoryWave: true).sampleRate
    }

    func morphSlices(_ path: String, zone: AlchemyFactoryMarkers.Zone) throws -> AlchemyMorphSlices? {
        guard !path.isEmpty else { return .emptyZone }
        let url = try file(path)
        if url.pathExtension.lowercased() == "aaz" { return .analysis(zone) }
        guard ["wav", "caf"].contains(url.pathExtension.lowercased()) else { return nil }
        return try decoder.factorySlices(url)
    }

    func verify(paths: [String], revision: String) throws {
        let urls = try paths.filter { !$0.hasPrefix(Self.instrument) }.map(file)
        guard let expected = AlchemyInstalledMedia.byRevision[revision],
              try decoder.factoryDigest(urls) == expected else { throw Failure.mismatch }
    }

    /// Return nil only for non-library sources. Never mix a factory
    /// descriptor with privately supplied zones or skip an empty zone.
    func identity(source: String, zones: [String]) throws -> Data? {
        let descriptor = source.hasPrefix(Self.instrument)
        guard descriptor || source.hasPrefix(Self.token) || zones.contains(where: { $0.hasPrefix(Self.token) })
        else { return nil }
        guard !zones.isEmpty, zones.count <= 256 else { throw Failure.layout }
        var records = Data()
        if descriptor {
            let label = String(source.dropFirst(Self.instrument.count))
            guard Self.valid(label), label.hasSuffix(".exs") else { throw Failure.path }
            records.append(contentsOf: "map|\(label.utf8.count)|\(label)\n".utf8)
        } else if !source.isEmpty {
            guard source.hasPrefix(Self.token), zones.count != 1 || zones[0] == source else { throw Failure.mismatch }
        }
        var files = zones
        if !descriptor && !source.isEmpty { files.insert(source, at: 0) }
        for (position, path) in files.enumerated() {
            let url = try file(path)
            let name = String(path.dropFirst(Self.token.count))
            let role = descriptor || source.isEmpty ? position + 1 : position
            let digest: String
            switch url.pathExtension.lowercased() {
            case "wav", "caf", "aif", "aiff":
                let pcm = try decoder.audio(url, factoryWave: true)
                digest = "\(pcm.frames)|\(pcm.channels)|\(pcm.sampleRate.bitPattern)|" +
                    pcm.digest.map { String(format: "%02x", $0) }.joined()
            case "aaz":
                let data = try decoder.analysisBytes(url)
                guard data.count > 8, data.starts(with: [0x41, 0x41, 0x5a]), [8, 17].contains(data[3])
                else { throw Failure.layout }
                digest = AlchemyLibrary.digest(data)
            default: throw Failure.path
            }
            records.append(contentsOf: "\(role)|\(name.utf8.count)|\(name)|\(digest)\n".utf8)
        }
        return records
    }
}
