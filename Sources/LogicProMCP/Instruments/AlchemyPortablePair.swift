import Darwin
import Foundation

/// A cross-project reference to an independently measured pair. Keep
/// Logic's ACP bytes unchanged. The file revision (including ctime)
/// already participates in the preset ID. Missing metadata cannot
/// authorize a load without the separate live project reference.
struct AlchemyPortablePair: Codable, Equatable {
    private static let attribute = "com.ioncascade.conductor.alchemy-pair-v1"
    private let snapshot: String
    private let originalDigest: String
    private let payloads: [String: String]

    init(original: AlchemySampleReadback.Observation, measured: AlchemySampleReadback.Observation,
         project: URL?) throws {
        guard let pair = AlchemySampleReadback.ProjectPair(measured, project: project),
              let digest = original.sampleDigest,
              Set(measured.spectralPayloads.keys) == original.patch.analysisPairSources,
              try pair.originalPatch(for: measured.patch, project: project).snapshot == original.patch.snapshot
        else { throw AlchemySampleReadback.Failure.mismatch }
        snapshot = original.patch.snapshot
        originalDigest = digest
        payloads = measured.spectralPayloads
    }

    // A single entry denotes opt-in spectral reanalysis. It cannot authorize
    // the native pair load path, which requires exactly two payloads.
    init(spectral original: AlchemySampleReadback.Observation, measured: AlchemySampleReadback.Observation,
         project: URL?, digest: String) throws {
        let patch = try AlchemySampleReadback.spectralOriginal(measured, project: project, digest: digest)
        guard let key = patch.singleSpectralSource, let sample = original.sampleDigest,
              patch.snapshot == original.patch.snapshot, Set(measured.spectralPayloads.keys) == [key]
        else { throw AlchemySampleReadback.Failure.mismatch }
        snapshot = patch.snapshot
        originalDigest = sample
        payloads = measured.spectralPayloads
    }

    func requireSpectralOriginal(_ original: AlchemySampleReadback.Observation) throws {
        guard let key = original.patch.singleSpectralSource, Set(payloads.keys) == [key],
              original.patch.snapshot == snapshot, original.sampleDigest == originalDigest
        else { throw AlchemySampleReadback.Failure.identity }
    }

    func requireOriginal(_ original: AlchemySampleReadback.Observation) throws {
        guard original.patch.snapshot == snapshot, original.sampleDigest == originalDigest,
              original.patch.analysisPairSources == Set(payloads.keys), payloads.count == 2
        else { throw AlchemySampleReadback.Failure.identity }
    }

    func verify(_ after: AlchemySampleReadback.Observation, project: URL?) throws {
        guard let pair = AlchemySampleReadback.ProjectPair(after, project: project),
              after.spectralPayloads == payloads,
              try pair.originalPatch(for: after.patch, project: project).snapshot == snapshot
        else { throw AlchemySampleReadback.Failure.mismatch }
    }

    // Detect damaged or transplanted metadata before sending anything
    // to Logic. This checksum is an integrity check, not authentication.
    private func encoded(for preset: Data) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let body = try encoder.encode(self)
        return Data(AlchemyLibrary.digest(preset + body).utf8) + body
    }

    func install(on fd: Int32, preset: Data) throws {
        let bytes = try encoded(for: preset)
        guard bytes.count <= 1024, bytes.withUnsafeBytes({
            fsetxattr(fd, Self.attribute, $0.baseAddress, $0.count, 0, XATTR_CREATE)
        }) == 0, try Self.read(fd, preset: preset) == self else { throw AlchemyLibrary.Failure.saveFailed }
    }

    private static func read(_ fd: Int32, preset: Data) throws -> Self? {
        var bytes = Data(count: 1024)
        let count = bytes.withUnsafeMutableBytes { fgetxattr(fd, attribute, $0.baseAddress, $0.count, 0, 0) }
        if count < 0 && (errno == ENOATTR || errno == ENOTSUP) { return nil }
        guard count > 64, count <= bytes.count,
              let proof = try? JSONDecoder().decode(Self.self, from: bytes[64..<count]),
              try proof.encoded(for: preset) == bytes.prefix(count) else {
            throw AlchemyLibrary.Failure.invalidPreset
        }
        return proof
    }

    static func read(_ preset: AlchemyLibrary.Preset) throws -> Self? {
        guard preset.origin == "user", preset.category == "Conductor" else { return nil }
        let fd = open(preset.url.path, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw AlchemyLibrary.Failure.stalePreset }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG,
              AlchemyLibrary.Entry(origin: "user", relative: "Conductor/" + preset.url.lastPathComponent,
                                   url: preset.url, info: info).id == preset.id else { throw AlchemyLibrary.Failure.stalePreset }
        let proof = try read(fd, preset: preset.data)
        var check = stat()
        guard fstat(fd, &check) == 0, AlchemyLibrary.revision(info) == AlchemyLibrary.revision(check)
        else { throw AlchemyLibrary.Failure.stalePreset }
        return proof
    }
}
