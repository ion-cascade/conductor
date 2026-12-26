import CryptoKit
import Darwin
import Foundation

/// A native settings export can replace a source's zone with a new lossless
/// companion. Restore the original path only when the source and the complete
/// decoded zone agree. Keep unknown or unrecoverable maps out of Load.
enum AlchemySampleReadback {
    enum Failure: String, Error {
        case layout = "alchemy_sample_layout"
        case path = "alchemy_sample_path"
        case identity = "alchemy_sample_changed"
        case audio = "alchemy_sample_audio"
        case mismatch = "alchemy_sample_mismatch"
        case reloadMismatch = "analysis_reload_mismatch"
        case limit = "alchemy_sample_limit"
    }

    /// The zone editor walks contiguous zones. Never attribute a later
    /// section to an earlier source, even if every file reference is empty.
    static func validateMap(_ patch: AlchemyPatch, pathCount: Int) throws {
        var remaining = 0
        var nonempty = 0
        for section in patch.sections {
            if section.kind == "zone" {
                guard remaining > 0 else { throw Failure.layout }
                remaining -= 1
            } else {
                guard remaining == 0 else { throw Failure.layout }
            }
            var keys: Set<String> = []
            for index in section.range {
                let row = patch.lines[index]
                guard let equal = row.firstIndex(of: "=") else { continue }
                let key = row[..<equal].trimmingCharacters(in: .whitespaces).lowercased()
                guard key == "sfile" || key == "znfile" || key == "znnum" else { continue }
                guard section.kind == (key == "znfile" ? "zone" : "source"),
                      keys.insert(key).inserted else { throw Failure.layout }
                if key == "znnum" {
                    guard let count = Int(row.dropFirst(8)), (0...256).contains(count),
                          row == "ZnNum = \(count)" else { throw Failure.layout }
                    remaining = count
                } else {
                    guard row.hasPrefix(key == "sfile" ? "SFile = " : "ZnFile = ") else { throw Failure.layout }
                    if row.utf8.count > key.utf8.count + 3 { nonempty += 1 }
                }
            }
            if section.kind == "source", keys != ["sfile", "znnum"] { throw Failure.layout }
            if section.kind == "zone", !keys.contains("znfile") { throw Failure.layout }
        }
        guard remaining == 0, nonempty == pathCount else { throw Failure.layout }
    }

    struct SpectralIdentity: Equatable, Sendable {
        let packaged: String
        let fresh: String
        var report: [String: String] {
            ["packaged_analysis_sha256": packaged, "fresh_analysis_sha256": fresh,
             "prior_analysis_equivalence": "unverified"]
        }
    }

    /// Preserve each observed binding across an instrument read and a write.
    /// Saving the project may add a copy between requests.
    struct Companions: Sendable {
        var named = Set<String>()
        var hashed = Set<String>()

        func retains(_ prior: Self) -> Bool {
            prior.named.isSubset(of: named) && prior.hashed.isSubset(of: hashed)
        }
    }

    /// Retain this identity with the native state receipt. Re-reading just the
    /// canonical paths later could bind the old settings to a replacement file.
    struct Observation: Sendable {
        let patch: AlchemyPatch
        let sampleDigest: String?
        let sourceDigests: [String: String]
        let additiveExports: [String: String]
        let spectralIdentities: [String: SpectralIdentity]
        // Validated original WAV and managed analysis, in source order.
        // Keep these separate from the freshly exported paths.
        let companions: Companions
        let packagedInputs: [String: [String]]
        let spectralPayloads: [String: String]

        // A spectral export can be requantized by Logic. Keep its *new*
        // identity distinct. No read may install a file, or claim that a
        // requantized analysis still has its pre-reopen digest.
        fileprivate let deferred: [AlchemyAnalysis]
        var needsRetention: Bool { !deferred.isEmpty }

        func retainForWrite(candidate: AlchemyPatch, project: URL?,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
            guard spectralIdentities.count <= 1, deferred.count <= 1 else { throw Failure.layout }
            guard let deferred = deferred.first else { return }
            let decoder = Decoder()
            try AnalysisReload(home: home).validateRetention(candidate, project: project, observed: self,
                                                             pending: deferred, decoder: decoder)
            try AlchemyAnalysis.publish([deferred], using: decoder)
        }

        fileprivate init(patch: AlchemyPatch, records: [String: Data], deferred: [AlchemyAnalysis] = [],
                         spectralIdentities: [String: SpectralIdentity] = [:], additiveExports: [String: String] = [:],
                         companions: Companions = .init(),
                         packagedInputs: [String: [String]] = [:], spectralPayloads: [String: String] = [:]) {
            self.spectralPayloads = spectralPayloads
            self.companions = companions
            self.packagedInputs = packagedInputs
            self.spectralIdentities = spectralIdentities
            self.additiveExports = additiveExports
            self.deferred = deferred
            func digest(_ bytes: Data) -> String {
                SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            }
            self.patch = patch
            let sources = records.mapValues(digest)
            sourceDigests = sources
            let ordered = sources.keys.sorted().compactMap { key in sources[key].map { key + "=" + $0 } }
            sampleDigest = ordered.isEmpty ? nil : digest(Data(ordered.joined(separator: "\n").utf8))
        }
    }

    /// The drag accepts only a selected WAV that can also pass native
    /// readback. Bind the project and decoder checks to the selected bytes.
    struct AdditiveInput {
        let sample: AlchemyLibrary.Sample

        init(_ sample: AlchemyLibrary.Sample, project: URL?, library: AlchemyLibrary) throws {
            guard sample.url.pathExtension.lowercased() == "wav" else { throw Failure.audio }
            try AlchemySampleExpectation.withVerifiedInput(sample) {
                let reader = Reader(home: library.home, project: project)
                let pcm = try reader.validateOriginal(sample.url, outside: nil)
                guard pcm.channels == sample.channels, pcm.frames == sample.frames,
                      pcm.sampleRate == sample.sampleRate else { throw Failure.identity }
                try reader.decoder.renew()
            }
            self.sample = sample
        }
    }

    static func observe(_ patch: AlchemyPatch, exportedAt: URL?, project: URL? = nil,
                        publishingAnalysisFor: Set<String> = [], reloading: AlchemyPatch? = nil) throws -> Observation {
        try Reader(home: FileManager.default.homeDirectoryForCurrentUser, project: project)
            .read(patch, exportedAt: exportedAt, publishingAnalysisFor: publishingAnalysisFor, reloading: reloading)
    }

    static func canonical(_ patch: AlchemyPatch, exportedAt: URL?, project: URL? = nil) throws -> AlchemyPatch {
        try observe(patch, exportedAt: exportedAt, project: project).patch
    }

    static func sampleDigest(_ patch: AlchemyPatch, project: URL? = nil) throws -> String? {
        try observe(patch, exportedAt: nil, project: project).sampleDigest
    }

    #if DEBUG
    static func observe(_ patch: AlchemyPatch, exportedAt: URL?, home: URL, project: URL? = nil,
                        publishingAnalysisFor: Set<String> = [], reloading: AlchemyPatch? = nil) throws -> Observation {
        try Reader(home: home, project: project)
            .read(patch, exportedAt: exportedAt, publishingAnalysisFor: publishingAnalysisFor, reloading: reloading)
    }

    static func canonical(_ patch: AlchemyPatch, exportedAt: URL?, home: URL, project: URL? = nil) throws -> AlchemyPatch {
        try observe(patch, exportedAt: exportedAt, home: home, project: project).patch
    }
    #endif

    private static func isProjectSample(_ url: URL, project: URL?) -> Bool {
        guard let project, project.isFileURL, project.host?.isEmpty != false,
              project.pathExtension.lowercased() == "logicx" else { return false }
        let folder = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
        return url.deletingLastPathComponent().path.utf8.elementsEqual(folder.path.utf8)
    }

    /// Logic may consolidate a WAV into the project's own media folder on
    /// import. Compare all other settings, and require the complete pre-load
    /// PCM digest (including source, zone and channel order) in either case.
    static func matches(_ observed: Observation, expected: AlchemyPatch, digest: String?, project: URL?) -> Bool {
        guard observed.sampleDigest == digest else { return false }
        if observed.patch.soundFingerprint == expected.soundFingerprint { return true }
        let paths = observed.patch.samplePaths
        guard digest != nil, paths.count == expected.samplePaths.count else { return false }
        var candidate = expected
        var index = 0
        do {
            try candidate.remapSamples { original in
                defer { index += 1 }
                let actual = paths[index]
                if actual.utf8.elementsEqual(original.utf8) { return actual }
                let copy = URL(fileURLWithPath: actual)
                guard isProjectSample(copy, project: project),
                      copy.lastPathComponent.utf8.elementsEqual((original as NSString).lastPathComponent.utf8)
                else { throw Failure.mismatch }
                return actual
            }
        } catch { return false }
        return candidate.soundFingerprint == observed.patch.soundFingerprint
    }

    /// Keep the immediate comparison after the temporary export is retired.
    /// No file paths, control values or reusable instrument reference leave this failure.
    struct SettingMismatch: Error {
        let prior: String
        let predicted: String
        let observed: String
        let samplesMatch: Bool
        let fieldsMatch: Bool

        init(before: AlchemyPatch, expected: AlchemyPatch, actual: AlchemyPatch,
             expectedDigest: String?, observedDigest: String?) {
            prior = before.soundFingerprint
            predicted = expected.soundFingerprint
            observed = actual.soundFingerprint
            samplesMatch = expectedDigest == observedDigest
            fieldsMatch = expected.fields.count == actual.fields.count && expected.fields.allSatisfy { id, field in
                guard let other = actual.fields[id] else { return false }
                return expected.lines[field.range].elementsEqual(actual.lines[other.range]) {
                    $0.utf8.elementsEqual($1.utf8)
                }
            }
        }

        var report: [String: Any] {
            ["prior_sound_fingerprint": prior, "expected_sound_fingerprint": predicted,
             "observed_sound_fingerprint": observed, "sample_digest_matches": samplesMatch,
             "bound_rows_match": fieldsMatch]
        }
    }

    static func pcmRecord(_ pcm: PCM, key: String, role: Int) -> Data {
        var record = Data("pcm1|\(key)|\(role)|\(pcm.sampleRate.bitPattern)|\(pcm.channels)|\(pcm.frames)|".utf8)
        record.append(contentsOf: pcm.digest)
        return record
    }

    static func analysisRecord(_ digest: String, key: String) -> Data {
        Data("aaz1|\(key)|1|\(digest)".utf8)
    }

    private final class Reader {
        let home: URL
        let decoder = Decoder()

        let project: URL?

        init(home: URL, project: URL?) {
            self.project = project
            self.home = home
        }

        private var records: [String: Data] = [:]

        /// Role zero denotes SFile. One-based zone indices preserve gaps
        /// and ordering when the same audio occurs more than once.
        private func record(_ url: URL, source: Int, role: Int) throws {
            guard AlchemyPatch.sourceIDs.indices.contains(source - 1) else { throw Failure.layout }
            let key = AlchemyPatch.sourceIDs[source - 1]
            let pcm = try decoder.audio(url)
            records[key, default: Data()].append(AlchemySampleReadback.pcmRecord(pcm, key: key, role: role))
        }

        func read(_ patch: AlchemyPatch, exportedAt: URL?, publishingAnalysisFor targets: Set<String>,
                  reloading: AlchemyPatch? = nil) throws -> Observation {
            if let reloading {
                guard !targets.isEmpty, targets == reloading.managedAnalysisSources else { throw Failure.layout }
            }
            if !targets.isEmpty {
                guard exportedAt != nil, targets.isSubset(of: Set(AlchemyPatch.sourceIDs)), !patch.samplePaths.isEmpty,
                      targets.count == 1 || (targets == patch.managedAnalysisSources && patch.samplePaths.count == targets.count * 2)
                else { throw Failure.layout }
            }
            var pending = [String: AlchemyAnalysis]()
            var additiveExports = [String: String]()
            var spectralIdentities = [String: SpectralIdentity]()
            var deferred = [AlchemyAnalysis]()
            var companions = Companions()
            var inputs = [String: [String]]()
            var payloads = [String: String]()
            let paths = patch.samplePaths
            try AlchemySampleReadback.validateMap(patch, pathCount: paths.count)
            guard !paths.isEmpty else { return Observation(patch: patch, records: [:]) }
            guard paths.count <= 256 else { throw Failure.limit }
            let folder = try exportedAt.map { try exportDirectory($0, data: patch.data) }
            var resolved: [String] = []
            var source: URL?
            var ordinal = 0
            var zones = 0
            var remaining = 0
            var analysis = false
            var spectral = false
            var combined = false
            var formant = true
            var zoneStems = Set<String>()
            var factory = false
            let media = AlchemyFactoryMedia(home: home, decoder: decoder)
            for (position, section) in patch.sections.enumerated() {
                func value(_ key: String) throws -> String {
                    guard let indices = section.fields[key], indices.count == 1,
                          let index = indices.first else { throw Failure.layout }
                    return String(patch.lines[index].dropFirst(key.count + 3))
                }
                switch section.kind {
                case "source":
                    guard remaining == 0, let count = Int(try value("ZnNum")),
                          (0...256).contains(count) else { throw Failure.layout }
                    ordinal = section.ordinal
                    zoneStems.removeAll()
                    zones = count
                    remaining = count
                    let name = try value("SFile")
                    source = nil
                    let mapped = patch.sections.dropFirst(position + 1).prefix { $0.kind == "zone" }
                    guard mapped.count == count else { throw Failure.layout }
                    let names = try mapped.map { zone -> String in
                        guard let rows = zone.fields["ZnFile"], rows.count == 1, let row = rows.first
                        else { throw Failure.layout }
                        return String(patch.lines[row].dropFirst("ZnFile = ".count))
                    }
                    if let identity = try media.identity(source: name, zones: names) {
                        factory = true
                        if !name.isEmpty { resolved.append(name) }
                        records[AlchemyPatch.sourceIDs[ordinal - 1]] = identity
                        continue
                    }
                    factory = false
                    spectral = try section.fields["SSpOn"] != nil && value("SSpOn") == "1"
                    let additive = try value("SAdMode") == "1" && value("SAdOn") == "1"
                    combined = spectral && additive
                    if combined {
                        guard try value("SSpMode") == "1", section.fields["SFmtAOn"] != nil else { throw Failure.layout }
                    }
                    analysis = spectral || additive
                    formant = true
                    if analysis, section.fields["SFmtAOn"] != nil {
                        let state = try value("SFmtAOn")
                        guard state == "0" || state == "1" else { throw Failure.layout }
                        formant = state == "1"
                    }
                    if analysis {
                        guard zones == 1, !name.isEmpty else { throw Failure.layout }
                    }
                    if !name.isEmpty {
                        guard zones > 0 else { throw Failure.layout }
                        let original = try expand(name)
                        try validateOriginal(original, outside: folder)
                        try record(original, source: ordinal, role: 0)
                        source = original
                        resolved.append(original.path)
                    }
                case "zone":
                    guard remaining > 0 else { throw Failure.layout }
                    remaining -= 1
                    let name = try value("ZnFile")
                    if factory { resolved.append(name); continue }
                    if name.isEmpty {
                        guard source == nil else { throw Failure.layout }
                        continue
                    }
                    let zone = try expand(name)
                    if analysis {
                        guard let source, zone.pathExtension == "aaz" else { throw Failure.layout }
                        var nativeFolder: URL?
                        if let folder, try sameDirectory(zone.deletingLastPathComponent(), folder) {
                            nativeFolder = folder
                        }
                        let key = AlchemyPatch.sourceIDs[ordinal - 1]
                        var verified = try AlchemyAnalysis(home: home, source: source, key: key, zone: zone,
                                                          folder: nativeFolder, spectral: spectral, combined: combined,
                                                          formant: formant, decoder: decoder)
                        if targets.contains(key) {
                            guard pending[key] == nil, nativeFolder != nil, targets.count == 1 || !spectral
                            else { throw Failure.layout }
                            pending[key] = verified
                        } else if nativeFolder != nil {
                            // A retained export proves the fresh bytes only. On
                            // subsequent reads, still check the project companion,
                            // its managed original and both decoded WAVs.
                            // Logic can retain both external WAVs in a mixed
                            // Add+Spec pair. Match each named analysis using
                            // that source’s own formant setting.
                            let external = spectral && (combined || !formant) && verified.predecessor == nil
                            let linked = try external && hasSpectralCompanion(source, key: key, combined: combined,
                                                                              formant: formant)
                            if spectral && (linked || AlchemySampleReadback.isProjectSample(source, project: project)) {
                                guard spectralIdentities[key] == nil else { throw Failure.layout }
                                let recovered = try consolidated(source, key: key, spectral: true,
                                                                 combined: combined, formant: formant, observed: verified)
                                // The project may already contain the exact managed
                                // analysis before the first close. A matching external
                                // source and all three byte copies prove identity here.
                                if linked, recovered.analysis.digest == verified.digest,
                                   recovered.original.path.utf8.elementsEqual(source.path.utf8) {
                                    try verified.verify(using: decoder)
                                } else {
                                    // A second import may coexist only with a
                                    // fully verified, byte-identical first analysis.
                                    guard targets.isEmpty else { throw Failure.layout }
                                    companions.named.insert(key)
                                    payloads[key] = AlchemyLibrary.digest(verified.payload)
                                    inputs[key] = [recovered.original.path, recovered.analysis.url.path]
                                    spectralIdentities[key] = .init(packaged: recovered.analysis.digest, fresh: verified.digest)
                                    do { try verified.verify(using: decoder) }
                                    catch Failure.path { deferred.append(verified) }
                                }
                            } else if spectral, patch.analysisPairSources.count == 2,
                                      let hash = verified.predecessor, let project {
                                // Loading a saved ACP into a blank project keeps the
                                // external WAV. Logic names the exported zone after
                                // the managed original, whose bytes must still exist.
                                guard targets.isEmpty, spectralIdentities[key] == nil else { throw Failure.layout }
                                let stored = verified.url.deletingLastPathComponent().appendingPathComponent(hash + ".aaz")
                                let prior = try AlchemyAnalysis(home: home, source: source, key: key, zone: stored,
                                                                folder: nil, decoder: decoder)
                                guard prior.payload.count == verified.payload.count else { throw Failure.mismatch }
                                if try AlchemySampleReadback.checkPackageCopy(project, hash: hash, reader: decoder) {
                                    companions.hashed.insert(key)
                                }
                                inputs[key] = [source.path, stored.path]
                                payloads[key] = AlchemyLibrary.digest(verified.payload)
                                spectralIdentities[key] = .init(packaged: prior.digest, fresh: verified.digest)
                                deferred.append(verified)
                            } else if !spectral, verified.predecessor == nil,
                                      let packaged = try namedAdditive(source, key: key, formant: formant) {
                                // Logic re-encodes a named import on reopen. An unrelated
                                // publication of the new bytes cannot replace this project's
                                // original or bypass its PCM and coefficient checks.
                                let recovered = try consolidated(source, key: key, spectral: false,
                                                                 combined: false, formant: formant, observed: verified,
                                                                 additiveBytes: packaged)
                                if verified.digest != recovered.analysis.digest {
                                    additiveExports[key] = verified.digest
                                }
                                verified = recovered.analysis
                                resolved[resolved.count - 1] = recovered.original.path
                            } else {
                                guard spectral || !AlchemySampleReadback.isProjectSample(source, project: project)
                                else { throw Failure.path }
                                try verified.verify(using: decoder)
                            }
                        }
                        resolved.append(verified.url.path)
                        records[key, default: Data()].append(AlchemySampleReadback.analysisRecord(verified.digest, key: key))
                        continue
                    }
                    if let folder, try sameDirectory(zone.deletingLastPathComponent(), folder) {
                        guard let source, zone.pathExtension.lowercased() == "caf" else { throw Failure.layout }
                        let input: URL
                        if zones == 1 {
                            input = source
                        } else {
                            // Every companion must independently match a WAV.
                            // The first one also identifies the map's root.
                            let stem = zone.deletingPathExtension().lastPathComponent
                            guard AlchemyPatch.ZoneInput.countRange.contains(zones),
                                  !stem.isEmpty, !stem.hasPrefix("."),
                                  !stem.contains(":"), !stem.contains("\\"),
                                  zoneStems.insert(stem.lowercased()).inserted,
                                  source.pathExtension == "wav" else { throw Failure.layout }
                            let file = stem + ".wav"
                            if zones - remaining == 1 {
                                guard file.utf8.elementsEqual(source.lastPathComponent.utf8) else { throw Failure.mismatch }
                                input = source
                            } else if AlchemySampleReadback.isProjectSample(source, project: project) {
                                // Logic consolidates the map alongside SFile. Never substitute
                                // a same-named Music file for a missing or changed package member.
                                input = source.deletingLastPathComponent().appendingPathComponent(file, isDirectory: false)
                            } else {
                                input = home.appendingPathComponent("Music", isDirectory: true)
                                    .appendingPathComponent(file, isDirectory: false)
                            }
                        }
                        let original = try validateOriginal(input, outside: folder)
                        let copied = try decoder.audio(zone)
                        guard original == copied else { throw Failure.mismatch }
                        resolved.append(input.path)
                    } else {
                        try validateOriginal(zone, outside: folder)
                        if let source, zones == 1, zone.path != source.path { throw Failure.mismatch }
                        resolved.append(zone.path)
                    }
                    try record(zone, source: ordinal, role: zones - remaining)
                default:
                    continue
                }
            }
            guard remaining == 0, resolved.count == paths.count else { throw Failure.layout }

            // The same spelling may represent different records in different
            // sources. Replace by position and keep every unrecognized field.
            var index = 0
            var copy = patch
            try copy.remapSamples { raw in
                guard index < resolved.count, raw == paths[index] else { throw Failure.layout }
                defer { index += 1 }
                return resolved[index]
            }
            guard index == paths.count else { throw Failure.layout }
            try decoder.renew()
            if !targets.isEmpty {
                guard Set(pending.keys) == targets else { throw Failure.layout }
                let entries = try targets.sorted().map { key -> AlchemyAnalysis in
                    guard let entry = pending[key] else { throw Failure.layout }
                    return entry
                }
                if let reloading {
                    let matches = AnalysisReload(home: home).matches(
                        expected: reloading, observed: copy, project: project, pending: pending, decoder: decoder)
                    try Task.checkCancellation()
                    guard matches else { throw Failure.reloadMismatch }
                }
                try AlchemyAnalysis.publish(entries, using: decoder)
            }
            return Observation(patch: copy, records: records, deferred: deferred,
                               spectralIdentities: spectralIdentities, additiveExports: additiveExports,
                               companions: companions,
                               packagedInputs: inputs, spectralPayloads: payloads)
        }

        private func hasSpectralCompanion(_ source: URL, key: String, combined: Bool, formant: Bool) throws -> Bool {
            guard let project, project.isFileURL, project.host?.isEmpty != false,
                  project.pathExtension.lowercased() == "logicx" else { return false }
            let name = "#init" + key.uppercased() + "0000-" + source.deletingPathExtension().lastPathComponent
                + AlchemyAnalysis.suffix(spectral: true, combined: combined, formant: formant)
            let url = project.appendingPathComponent("Media/Alchemy Samples").appendingPathComponent(name)
            var info = stat()
            if lstat(url.path, &info) == 0 { return true }
            // Before the first project save, only the managed import exists.
            // It still has to match the complete observed analysis bytes.
            guard errno == ENOENT else { throw Failure.path }
            return false
        }

        // On reopen Logic rewrites the embedded WAV path and re-encodes
        // the analysis. Bind the package to an already published original.
        // A read never creates, replaces or repairs a managed asset.
        private func consolidated(_ copy: URL, key: String, spectral: Bool, combined: Bool, formant: Bool, observed: AlchemyAnalysis,
                                  additiveBytes: Data? = nil)
            throws -> (original: URL, analysis: AlchemyAnalysis) {
            let packagedWAV = AlchemySampleReadback.isProjectSample(copy, project: project)
            guard let project, project.isFileURL, project.host?.isEmpty != false,
                  project.pathExtension.lowercased() == "logicx",
                  packagedWAV || !spectral || ((combined || !formant) && observed.predecessor == nil)
            else { throw Failure.path }
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            let suffix = key.uppercased() + "0000-" + copy.deletingPathExtension().lastPathComponent
                + AlchemyAnalysis.suffix(spectral: spectral, combined: combined, formant: formant)
            let bytes: Data
            if spectral {
                bytes = try decoder.analysisBytes(media.appendingPathComponent("#init" + suffix))
            } else {
                guard let additiveBytes else { throw Failure.path }
                bytes = additiveBytes
            }
            guard bytes.starts(with: [65, 65, 90, 20]),
                  let path = String(bytes: bytes.dropFirst(4).prefix(Int(PATH_MAX)).prefix(while: { $0 != 0 }),
                                    encoding: .utf8) else { throw Failure.layout }
            let original = try expand(path)
            guard packagedWAV || original.path.utf8.elementsEqual(copy.path.utf8),
                  original.lastPathComponent.utf8.elementsEqual(copy.lastPathComponent.utf8),
                  !AlchemySampleReadback.isProjectSample(original, project: project) else { throw Failure.path }
            let pcm = try validateOriginal(original, outside: nil)
            guard try decoder.audio(copy) == pcm else { throw Failure.mismatch }
            let managed = observed.url.deletingLastPathComponent()
                .appendingPathComponent(AlchemyLibrary.digest(bytes) + ".aaz", isDirectory: false)
            let prior = try AlchemyAnalysis(home: home, source: original, key: key, zone: managed,
                                            folder: nil, decoder: decoder)
            if spectral {
                // The caller exposes an independent observation only. This
                // path can never satisfy a post-write equivalence check.
                guard prior.payload.count == observed.payload.count else { throw Failure.mismatch }
                return (original, prior)
            }
            guard AnalysisReload.projectPayload(prior.payload, observed.payload,
                                                duration: Double(pcm.frames) / pcm.sampleRate, formant: formant)
            else { throw Failure.mismatch }
            return (original, prior)
        }

        // Logic can keep an external WAV while packaging the analysis
        // under the last preset name. Never infer the preset prefix or
        // choose between competing source/filename matches.
        private func namedAdditive(_ source: URL, key: String, formant: Bool) throws -> Data? {
            guard let project, project.isFileURL, project.host?.isEmpty != false,
                  project.pathExtension.lowercased() == "logicx" else { return nil }
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            let suffix = key.uppercased() + "0000-" + source.deletingPathExtension().lastPathComponent
                + AlchemyAnalysis.suffix(spectral: false, combined: false, formant: formant)
            let path = AlchemySampleReadback.physicalPath(media)
            let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
            let fd = open(path, flags)
            if fd < 0 && errno == ENOENT { return nil }
            guard fd >= 0 else { throw Failure.path }
            guard let directory = fdopendir(fd) else { close(fd); throw Failure.path }
            defer { closedir(directory) }
            var initial = stat()
            guard fstat(fd, &initial) == 0 else { throw Failure.identity }
            var candidate: String?
            var budget = 4096
            while true {
                try Task.checkCancellation()
                errno = 0
                guard let entry = readdir(directory) else {
                    guard errno == 0 else { throw Failure.path }
                    break
                }
                guard budget > 0 else { throw Failure.limit }
                budget -= 1
                let name = withUnsafePointer(to: entry.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(validatingCString: $0) }
                }
                guard let name else { throw Failure.path }
                guard name.utf8.count > suffix.utf8.count,
                      name.utf8.suffix(suffix.utf8.count).elementsEqual(suffix.utf8) else { continue }
                guard candidate == nil, !name.hasPrefix("."), name.rangeOfCharacter(from: .controlCharacters) == nil
                else { throw Failure.layout }
                candidate = name
            }
            let bytes = try candidate.map { try decoder.analysisBytes(media.appendingPathComponent($0, isDirectory: false)) }
            let renewed = open(path, flags)
            guard renewed >= 0 else { throw Failure.identity }
            defer { close(renewed) }
            var current = stat()
            guard fstat(renewed, &current) == 0, AlchemyLibrary.revision(initial) == AlchemyLibrary.revision(current)
            else { throw Failure.identity }
            return bytes
        }

        private func expand(_ raw: String) throws -> URL {
            let path = raw.hasPrefix("~/") ? home.path + String(raw.dropFirst()) : raw
            guard path.hasPrefix("/"), !path.contains("//"), !path.hasSuffix("/"),
                  path.utf8.count < Int(PATH_MAX), path.rangeOfCharacter(from: .controlCharacters) == nil,
                  path.rangeOfCharacter(from: .newlines) == nil,
                  !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) else {
                throw Failure.path
            }
            return URL(fileURLWithPath: path, isDirectory: false)
        }

        @discardableResult
        func validateOriginal(_ url: URL, outside folder: URL?) throws -> PCM {
            let path = url.path
            let music = home.appendingPathComponent("Music", isDirectory: true).path + "/"
            let roots = [
                music + "Logic Pro Library.bundle/Samples/Alchemy Samples/",
                "/Library/Application Support/com.apple.musicapps.content/Samples/Alchemy Samples/",
                "/Library/Application Support/Logic/Alchemy Samples/"
            ]
            let factory = roots.contains { path.hasPrefix($0) }
            let kind = url.pathExtension.lowercased()
            let projectCopy = AlchemySampleReadback.isProjectSample(url, project: project)
            let inPackage = url.pathComponents.contains { $0.lowercased().hasSuffix(".logicx") }
            guard (projectCopy || (!inPackage && (path.hasPrefix(music) || factory))),
                  !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }),
                  ["wav", "wave", "aif", "aiff"].contains(kind) || (factory && kind == "caf")
            else { throw Failure.path }
            if let folder {
                // Exports are private and ephemeral. A zone can never be used
                // to legitimize its own source through a different spelling.
                guard try !sameDirectory(url.deletingLastPathComponent(), folder) else { throw Failure.path }
            }
            return try decoder.audio(url)
        }

        private func exportDirectory(_ url: URL, data: Data) throws -> URL {
            guard url.isFileURL, url.host == nil || url.host == "",
                  url.pathExtension.lowercased() == "acp", url.query == nil, url.fragment == nil,
                  !url.deletingPathExtension().lastPathComponent.isEmpty else { throw Failure.path }
            let export = try expand(url.path)
            try decoder.requireExport(export, data: data)
            return export.deletingPathExtension()
        }

        /// Directory identity also covers native case normalization on APFS.
        private func sameDirectory(_ actual: URL, _ expected: URL) throws -> Bool {
            let left = AlchemySampleReadback.physicalPath(actual)
            let right = AlchemySampleReadback.physicalPath(expected)
            guard left.caseInsensitiveCompare(right) == .orderedSame else { return false }
            let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_DIRECTORY
            let folder = open(right, flags)
            if folder < 0, errno == ENOENT { return false }
            guard folder >= 0 else { throw Failure.path }
            defer { close(folder) }
            let other = open(left, flags)
            guard other >= 0 else { throw Failure.path }
            defer { close(other) }
            var a = stat(), b = stat()
            guard fstat(folder, &a) == 0, fstat(other, &b) == 0 else { throw Failure.path }
            return a.st_dev == b.st_dev && a.st_ino == b.st_ino
        }
    }

    // O_NOFOLLOW_ANY requires the physical spelling of the OS temp directory.
    static func physicalPath(_ url: URL) -> String {
        let path = url.path
        return path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
    }
}
