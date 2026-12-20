import Foundation

/// The legacy file and native export use different layouts. Compare stable
/// controls with all repetitions and source ordinals intact. On the installed
/// library these controls distinguish every factory preset, independently
/// of its name, file, tags, search index and sample paths.
struct AlchemyInstalledPreset {
    private typealias Failure = AlchemyLibrary.Failure
    private let controls: [String: [String]]
    private let paths: [String]
    private let media: [String: Data]
    let preset: AlchemyLibrary.Preset

    private static let keys = Set("""
    SOn SVAOn SNsOn SAdOn SSpOn SGrOn SKeyTrk SStereo SAmp SPan STunCrs STunFin SPos SStrtch SFilMix
    SAdVol SAdSym SAdPVar SAdNOsc SAdPtch SAdAmp SAdPan SVAVol SVASym SVAPhas SVAUnis SVANOsc SVASync
    SNsVol SNsHp SNsLp SSpVol SGrVol SGrSize SGrDens F1Type F2Type F1Res F2Res F1Drive F2Drive FSerMix
    MorAll MorLinMd MorAllX MorAllY AhdAttck AhdHold AhdDecay AhdSustn AhdRelse LfoRate LfoPhase
    ArpRate ArpMode Amp Volume
    """.split(whereSeparator: { $0.isWhitespace }).map(String.init))

    private static func collect(_ lines: [String]) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for row in lines {
            guard let split = row.range(of: " = ") else { continue }
            let key = String(row[..<split.lowerBound])
            if keys.contains(key) { result[key, default: []].append(String(row[split.upperBound...])) }
        }
        return result
    }

    init(_ preset: AlchemyLibrary.Preset, home: URL) throws {
        guard let hash = AlchemyInstalledRevisions.digest(origin: preset.origin, category: preset.category,
                                                         name: preset.name),
              AlchemyLibrary.digest(preset.data) == hash,
              let text = String(data: preset.data, encoding: .utf8) else { throw Failure.invalidPreset }
        self.preset = preset
        let lines = text.split(whereSeparator: { $0.isNewline }).map(String.init)
        controls = Self.collect(lines)
        guard controls["SOn"]?.count == 4, controls.count >= 50 else { throw Failure.invalidPreset }
        let decoder = AlchemySampleReadback.Decoder()
        let reader = AlchemyFactoryMedia(home: home, decoder: decoder)
        var sources = [String]()
        var zones = [[String]]()
        var paths = [String]()
        for row in lines {
            if row.hasPrefix("SFile = ") {
                let name = AlchemyFactoryMedia.migrated(String(row.dropFirst("SFile = ".count)))
                sources.append(name)
                zones.append([])
                if !name.isEmpty { paths.append(name) }
            } else if row.hasPrefix("ZnFile = ") {
                guard !zones.isEmpty else { throw Failure.invalidPreset }
                let name = AlchemyFactoryMedia.migrated(String(row.dropFirst("ZnFile = ".count)))
                zones[zones.count - 1].append(name)
                if !name.isEmpty { paths.append(name) }
            }
        }
        guard sources.count == 4, paths.count <= 256 else { throw Failure.invalidPreset }
        var records = [String: Data]()
        for (i, key) in AlchemyPatch.sourceIDs.enumerated() {
            if let record = try reader.identity(source: sources[i], zones: zones[i]) {
                records[key] = record
            } else if !sources[i].isEmpty || zones[i].contains(where: { !$0.isEmpty }) {
                throw Failure.invalidPreset
            }
        }
        try decoder.renew()
        self.paths = paths
        media = records
    }

    func matches(_ observation: AlchemySampleReadback.Observation) -> Bool {
        let patch = observation.patch
        return Self.collect(patch.lines) == controls && patch.samplePaths == paths &&
            observation.sourceDigests == media.mapValues(AlchemyLibrary.digest)
    }

    #if DEBUG
    var identity: [String: [String]] { controls }
    #endif
}
