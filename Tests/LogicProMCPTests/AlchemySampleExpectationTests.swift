#if DEBUG
import Darwin
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemySampleExpectationTests {
    private typealias Expectation = AlchemySampleExpectation
    private typealias Failure = AlchemySampleReadback.Failure

    @Test func editsAndSavesKeepTheInitialAudioBeforeAndAfterSubmission() throws {
        let initial = Expectation(aggregate: "ab", sources: ["a": "first", "b": "second"])
        let same = Expectation(aggregate: "ab", sources: ["b": "second", "a": "first"])
        try initial.verify(same)
        for replacement in [
            Expectation(aggregate: "changed", sources: ["a": "first", "b": "second"]),
            Expectation(aggregate: "ab", sources: ["a": "first", "b": "replaced"]),
            Expectation(aggregate: nil, sources: [:]),
        ] {
            #expect(throws: Failure.identity) { try initial.verify(replacement) }
        }
        try initial.verify(same)
    }

    @Test func importedAudioMayExtendOnlyTheRequestedEmptySource() throws {
        let initial = Expectation(aggregate: "a", sources: ["a": "kept"])
        let valid = Expectation(aggregate: "ab", sources: ["a": "kept", "b": "new"])
        let pending = try initial.adding("b", observed: valid)
        try pending.verify(valid)
        for changed in [
            Expectation(aggregate: "b", sources: ["b": "new"]),
            Expectation(aggregate: "ab", sources: ["a": "changed", "b": "new"]),
            Expectation(aggregate: "ac", sources: ["a": "kept", "c": "new"]),
            Expectation(aggregate: "abc", sources: ["a": "kept", "b": "new", "c": "extra"]),
            initial,
        ] {
            #expect(throws: Failure.identity) { try initial.adding("b", observed: changed) }
            #expect(throws: Failure.identity) { try pending.verify(changed) }
        }
        #expect(throws: Failure.identity) { try pending.adding("b", observed: valid) }
        let replaced = Expectation(aggregate: "ab", sources: ["a": "kept", "b": "replaced"])
        #expect(throws: Failure.identity) { try pending.verify(replaced) }
    }

    @Test func firstSampleCanBeAddedToADryPatch() throws {
        let initial = Expectation(aggregate: nil, sources: [:])
        let added = Expectation(aggregate: "d", sources: ["d": "tone"])
        try initial.adding("d", observed: added).verify(added)
        #expect(throws: Failure.identity) { try initial.verify(added) }
    }

    private func fixture(_ run: (AlchemyLibrary.Sample) throws -> Void) throws {
        let manager = FileManager.default
        let path = try #require(realpath(manager.temporaryDirectory.path, nil))
        defer { free(path) }
        let home = URL(fileURLWithPath: String(cString: path), isDirectory: true)
            .appendingPathComponent("AlchemyInput-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: home, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: home) }
        let url = try writeToneWav(at: home.appendingPathComponent("Music/Input.wav"))
        let library = AlchemyLibrary(home: home, resources: home.appendingPathComponent("Resources"))
        try run(library.sample(path: url.path))
    }

    @Test func changedInputRefusesBeforeCandidateDecoding() throws {
        try fixture { input in
            #expect(try Expectation.withVerifiedInput(input) { 42 } == 42)
            var changed = input.data
            let index = changed.index(before: changed.endIndex)
            changed[index] ^= 1
            try changed.write(to: input.url, options: .atomic)
            var decoded = false
            #expect(throws: Failure.identity) {
                try Expectation.withVerifiedInput(input) { decoded = true }
            }
            #expect(!decoded)
        }
    }

    @Test func replacementDuringDecodingIsDetectedEvenIfBytesAreRestored() throws {
        try fixture { input in
            #expect(throws: Failure.identity) {
                try Expectation.withVerifiedInput(input) {
                    try input.data.write(to: input.url, options: .atomic)
                }
            }
        }
    }

    @Test func substitutedSymlinkCannotStandInForASelectedInput() throws {
        try fixture { input in
            let fm = FileManager.default
            let other = input.url.deletingLastPathComponent().appendingPathComponent("Other.wav")
            try fm.moveItem(at: input.url, to: other)
            try fm.createSymbolicLink(at: input.url, withDestinationURL: other)
            #expect(throws: Failure.identity) { try Expectation.withVerifiedInput(input) { 42 } }
        }
    }
}
#endif
