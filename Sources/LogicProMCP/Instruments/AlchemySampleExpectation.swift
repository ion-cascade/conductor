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

    static func withVerifiedInputs<T>(_ inputs: ArraySlice<AlchemyLibrary.Sample>, _ read: () throws -> T) throws -> T {
        guard let first = inputs.first else { return try read() }
        try Task.checkCancellation()
        return try withVerifiedInput(first) { try withVerifiedInputs(inputs.dropFirst(), read) }
    }

    /// Match the bytes selected before UI acquisition and pin that exact
    /// revision across candidate decoding. Reject substitution before Load.
    static func withVerifiedInput<T>(_ input: AlchemyLibrary.Sample, _ read: () throws -> T) throws -> T {
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK
        let fd = open(input.url.path, flags)
        guard fd >= 0 else { throw AlchemySampleReadback.Failure.identity }
        defer { close(fd) }
        var initial = stat()
        guard fstat(fd, &initial) == 0 else { throw AlchemySampleReadback.Failure.identity }
        let revision = AlchemyLibrary.revision(initial)
        guard let bytes = try? AlchemyLibrary.bytes(fd, maximum: AlchemyLibrary.maximumSampleBytes,
                                                    version: revision, failure: .invalidSample),
              bytes == input.data else { throw AlchemySampleReadback.Failure.identity }
        let result = try read()
        let renewed = open(input.url.path, flags)
        guard renewed >= 0 else { throw AlchemySampleReadback.Failure.identity }
        defer { close(renewed) }
        var current = stat()
        guard fstat(renewed, &current) == 0, AlchemyLibrary.revision(current) == revision else {
            throw AlchemySampleReadback.Failure.identity
        }
        return result
    }
}
