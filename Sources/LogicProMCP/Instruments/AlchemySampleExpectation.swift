import Darwin
import Foundation

/// A synth edit cannot authorize a new identity for any existing sample.
struct AlchemySampleExpectation: Equatable, Sendable {
    let aggregate: String?
    private let sources: [String: String]

    init(_ initial: AlchemySampleReadback.Observation) {
        aggregate = initial.sampleDigest
        sources = initial.sourceDigests
    }

    #if DEBUG
    init(aggregate: String?, sources: [String: String]) {
        self.aggregate = aggregate
        self.sources = sources
    }
    #endif

    /// Used both before an action and when verifying the resulting audio.
    func verify(_ current: Self) throws {
        guard current == self else { throw AlchemySampleReadback.Failure.identity }
    }

    func verifyOriginals(_ patch: AlchemyPatch, project: URL?) throws {
        let current = try AlchemySampleReadback.observe(patch, exportedAt: nil, project: project)
        try verify(Self(current))
    }

    /// Reopen every dependency after panel navigation. The original selection
    /// may have changed while Logic was waiting for the user interface.
    func permitsLoad(inputs: [AlchemyLibrary.Sample], read: () throws -> AlchemySampleReadback.Observation) -> Bool {
        do {
            try Task.checkCancellation()
            try Self.withVerifiedInputs(inputs[...]) { try verify(Self(read())) }
            try Task.checkCancellation()
            return true
        } catch { return false }
    }

    /// The selected empty source is the only permitted addition. Retain all
    /// earlier bindings, including sources that were silent in the preview.
    func adding(_ source: String, observed: Self) throws -> Self {
        guard AlchemyPatch.sourceIDs.contains(source), sources[source] == nil, observed.aggregate != nil,
              let added = observed.sources[source] else { throw AlchemySampleReadback.Failure.identity }
        var required = sources
        required[source] = added
        guard observed.sources == required else { throw AlchemySampleReadback.Failure.identity }
        return observed
    }

    /// Pin every selected revision across candidate decoding. Avoid one
    /// nested call per key and release every descriptor on partial failure.
    static func withVerifiedInputs<T>(_ inputs: ArraySlice<AlchemyLibrary.Sample>, _ read: () throws -> T) throws -> T {
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK
        var pinned = [(fd: Int32, path: String, revision: String)]()
        defer { for file in pinned { close(file.fd) } }
        for input in inputs {
            try Task.checkCancellation()
            let fd = open(input.url.path, flags)
            guard fd >= 0 else { throw AlchemySampleReadback.Failure.identity }
            var initial = stat()
            guard fstat(fd, &initial) == 0 else {
                close(fd)
                throw AlchemySampleReadback.Failure.identity
            }
            let revision = AlchemyLibrary.revision(initial)
            pinned.append((fd, input.url.path, revision))
            guard revision == input.revision,
                  let bytes = try? AlchemyLibrary.bytes(fd, maximum: AlchemyLibrary.maximumSampleBytes,
                                                        version: revision, failure: .invalidSample),
                  bytes == input.data else { throw AlchemySampleReadback.Failure.identity }
        }
        let result = try read()
        for file in pinned.reversed() {
            try Task.checkCancellation()
            let renewed = open(file.path, flags)
            guard renewed >= 0 else { throw AlchemySampleReadback.Failure.identity }
            defer { close(renewed) }
            var current = stat()
            guard fstat(renewed, &current) == 0, AlchemyLibrary.revision(current) == file.revision else {
                throw AlchemySampleReadback.Failure.identity
            }
        }
        return result
    }

    static func withVerifiedInput<T>(_ input: AlchemyLibrary.Sample, _ read: () throws -> T) throws -> T {
        try withVerifiedInputs([input], read)
    }
}
