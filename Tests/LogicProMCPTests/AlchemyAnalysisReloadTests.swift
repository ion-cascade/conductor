#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyAnalysisReloadTests {
    private typealias Reload = AlchemySampleReadback.AnalysisReload

    /// Deliberately unaligned. A one-step change can carry through several
    /// bytes, so compare whole little-endian Float32 words rather than bytes.
    private func record(_ level: Float, start: Float = 2.014331, spacing: Float = 0.000010,
                        prior: Float = 0.0000617, end: UInt8 = 0) -> Data {
        var bytes = Data([3, 1, 4])
        for value in [start, start + spacing, prior, level] {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { bytes.append(contentsOf: $0) }
        }
        bytes.append(end)
        return bytes
    }

    @Test func explicitReloadAllowsOneStepOnSparseTerminalCoefficients() {
        let a: Float = 0.7166033, b: Float = 0.6206322
        let original = record(a) + record(b)
        let loaded = record(a.nextDown) + record(b.nextDown)
        let reloaded = record(a.nextDown.nextDown) + record(b.nextDown.nextDown)
        #expect(Reload.samePayload(original, original, duration: 2))
        #expect(Reload.samePayload(original, loaded, duration: 2))
        #expect(Reload.samePayload(loaded, reloaded, duration: 2))
        #expect(!Reload.samePayload(original, reloaded, duration: 2))
        #expect(!Reload.samePayload(loaded, original, duration: 2))
        #expect(!Reload.samePayload(original, loaded, duration: 1.2))
        #expect(!Reload.samePayload(original, loaded + Data([0]), duration: 2))
        #expect(!Reload.samePayload(Data(), Data(), duration: 2))
        var changed = loaded
        changed[1] ^= 1
        #expect(!Reload.samePayload(original, changed, duration: 2))
    }

    @Test func shapeAndSparsityChecksRejectOtherRounding() {
        let base: Float = 0.75
        let down = base.nextDown
        for (left, right) in [
            (record(0.5), record(Float(0.5).nextDown)),
            (record(1.2), record(Float(1.2).nextDown)),
            (record(base), record(base.nextUp)),
            (record(base), record(down.nextDown)),
            (record(base, start: .nan), record(down, start: .nan)),
            (record(base, spacing: 0.0001), record(down, spacing: 0.0001)),
            (record(base, spacing: -0.00001), record(down, spacing: -0.00001)),
            (record(base, prior: 0), record(down, prior: 0)),
            (record(base, prior: 0.1), record(down, prior: 0.1)),
            (record(base, prior: .infinity), record(down, prior: .infinity)),
            (record(base, end: 2), record(down, end: 2)),
        ] {
            #expect(!Reload.samePayload(left, right, duration: 2))
        }
        var left = Data(), right = Data()
        for _ in 0..<2 {
            left += record(base)
            right += record(down)
        }
        #expect(Reload.samePayload(left, right, duration: 2))
        #expect(!Reload.samePayload(left + record(base), right + record(down), duration: 2))
    }

    private func syntheticPatch(_ source: URL, _ zone: URL, second: String = "") throws -> AlchemyPatch {
        let base = try AlchemySampleReadbackTests().patch(source: source.path, zone: zone.path, second: second)
        var lines = base.lines
        let index = try #require(base.sections.first(where: { $0.kind == "source" }))
        for key in ["SOn", "SAdOn", "SAdMode"] {
            let i = try #require(index.fields[key]?.first)
            lines[i] = "\(key) = 1"
        }
        if index.fields["SSpOn"] == nil { lines.insert("SSpOn = 0", at: index.range.lowerBound) }
        return try AlchemyPatch(data: Data(lines.joined(separator: base.newline).utf8))
    }

    private func store(_ payload: Data, source: URL, home: URL, version: UInt8 = 0x14) throws -> URL {
        let folder = home.appendingPathComponent("Music/Audio Music Apps/Plug-In Settings/Alchemy/Conductor/Analysis")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var bytes = Data([0x41, 0x41, 0x5a, version])
        bytes.append(contentsOf: source.path.utf8)
        bytes.append(0)
        bytes.append(payload)
        let zone = folder.appendingPathComponent(AlchemyLibrary.digest(bytes) + ".aaz")
        try bytes.write(to: zone)
        return zone
    }

    @Test func cancelledPublicationLeavesTheAnalysisDirectoryEmpty() async throws {
        // Cancel only the child task so other tests keep running normally.
        let child = Task {
            try AlchemySampleReadbackTests().fixture { home, file, _, companion in
                let folder = companion.deletingLastPathComponent()
                let manager = FileManager.default
                let decoder = AlchemySampleReadback.Decoder()
                let stored = try store(record(0.71), source: file, home: home)
                let fresh = folder.appendingPathComponent("CopyA0000-Tone-AF.aaz")
                try manager.moveItem(at: stored, to: fresh)
                let entry = try AlchemyAnalysis(home: home, source: file, key: "a", zone: fresh,
                                                folder: folder, decoder: decoder)
                withUnsafeCurrentTask { $0?.cancel() }
                #expect(throws: CancellationError.self) {
                    try AlchemyAnalysis.publish([entry], using: decoder)
                }
                let remaining = try manager.contentsOfDirectory(atPath: stored.deletingLastPathComponent().path)
                #expect(remaining.isEmpty)
                #expect(manager.fileExists(atPath: fresh.path))
            }
        }
        try await child.value
    }

    @Test(arguments: [false, true])
    func losingDeadlineDuringPublicationStopsAtLastCommittedAnalysis(allowFirst: Bool) throws {
        try AlchemySampleReadbackTests().fixture { home, file, _, companion in
            let folder = companion.deletingLastPathComponent()
            let manager = FileManager.default
            let decoder = AlchemySampleReadback.Decoder()
            let entries = try ["a", "b"].enumerated().map { index, key in
                let stored = try store(record(index == 0 ? 0.71 : 0.74), source: file, home: home)
                let fresh = folder.appendingPathComponent("Copy" + key.uppercased() + "0000-Tone-AF.aaz")
                try manager.moveItem(at: stored, to: fresh)
                return try AlchemyAnalysis(home: home, source: file, key: key, zone: fresh,
                                           folder: folder, decoder: decoder)
            }
            let first = entries[0].url
            let context = OperationTraceContext(claimDeadlineEffect: { stage in
                stage == "alchemy_commit_analysis" && allowFirst && !FileManager.default.fileExists(atPath: first.path)
            })
            OperationTraceContext.$current.withValue(context) {
                #expect(throws: CancellationError.self) {
                    try AlchemyAnalysis.publish(entries, using: decoder)
                }
            }
            let remaining = try manager.contentsOfDirectory(atPath: first.deletingLastPathComponent().path)
            #expect(remaining == (allowFirst ? [first.lastPathComponent] : []))
            if allowFirst { try entries[0].verify(using: AlchemySampleReadback.Decoder()) }
        }
    }

    @Test func changedExportRetiresBothStagedFilesBeforePublication() throws {
        try AlchemySampleReadbackTests().fixture { home, file, _, companion in
            let folder = companion.deletingLastPathComponent()
            let manager = FileManager.default
            let decoder = AlchemySampleReadback.Decoder()
            let a = try store(record(0.71), source: file, home: home)
            let b = try store(record(0.74), source: file, home: home)
            let first = folder.appendingPathComponent("CopyA0000-Tone-AF.aaz")
            let second = folder.appendingPathComponent("CopyB0000-Tone-AF.aaz")
            try manager.moveItem(at: a, to: first)
            try manager.moveItem(at: b, to: second)
            let entries = try [
                AlchemyAnalysis(home: home, source: file, key: "a", zone: first, folder: folder, decoder: decoder),
                AlchemyAnalysis(home: home, source: file, key: "b", zone: second, folder: folder, decoder: decoder)
            ]
            let secondBytes = try Data(contentsOf: second)
            try secondBytes.write(to: second, options: .atomic)
            #expect(throws: AlchemySampleReadback.Failure.identity) {
                try AlchemyAnalysis.publish(entries, using: decoder)
            }
            let remaining = try manager.contentsOfDirectory(atPath: a.deletingLastPathComponent().path)
            #expect(remaining.isEmpty)
            let current = try Data(contentsOf: second)
            #expect(current == secondBytes)
            #expect(manager.fileExists(atPath: first.path))
        }
    }

    @Test func twoAnalysesRequireBothAssetsInSourceOrder() throws {
        try AlchemySampleReadbackTests().fixture { home, file, exported, _ in
            let checker = Reload(home: home)
            let a = try store(record(0.71), source: file, home: home)
            let b = try store(record(0.74), source: file, home: home)
            func pair(_ first: URL, _ second: URL) throws -> AlchemyPatch {
                let base = try syntheticPatch(file, first, second: file.path)
                var rows = base.lines
                let section = try #require(base.sections.first { $0.kind == "source" && $0.ordinal == 2 })
                let zone = try #require(base.sections.first { $0.kind == "zone" && $0.ordinal == 2 })
                for key in ["SOn", "SAdOn", "SAdMode"] {
                    let i = try #require(section.fields[key]?.first)
                    rows[i] = key + " = 1"
                }
                let j = try #require(zone.fields["ZnFile"]?.first)
                rows[j] = "ZnFile = " + second.path
                return try AlchemyPatch(data: Data(rows.joined(separator: base.newline).utf8))
            }
            let expected = try pair(a, b)
            try checker.validateCandidate(expected, project: nil)
            #expect(checker.matches(expected: expected, observed: expected, project: nil))
            #expect(expected.analysisLayerSwitch(["source.b.enabled": false]) == "b")
            #expect(expected.analysisLayerSwitch(["source.c.enabled": false]) == nil)
            #expect(expected.analysisLayerSwitch(["source.a.enabled": false, "source.b.enabled": false]) == nil)
            #expect(expected.additiveControlSources == ["a", "b"])
            let level = "source.a.additive.level"
            let partials = "source.b.additive.partials"
            let variation = "source.b.additive.pitch_variation"
            #expect(expected.singleActiveAdditiveSource == nil)
            #expect(!expected.canEditLayerA(["source.a.enabled": false, partials: 0.45]))
            var edited = expected
            try edited.apply(changes: [level: 0.5143, partials: 0.576, variation: 0.1469])
            let moves = try expected.analysisSliders(to: edited, keys: [level, partials, variation])
            #expect(moves.map(\.label) == ["Additive Volume A:", "Additive Num Partials B:", "Additive Pitch Var B:"])
            #expect(moves.map(\.target) == [5143, 5760, 1469])
            var solo = expected
            try solo.apply(changes: ["source.b.enabled": false])
            #expect(solo.requestsAdditiveSliders([level, partials]))
            #expect(!solo.requestsAdditiveSliders([]))
            #expect(!solo.requestsAdditiveSliders([level, "master.pan"]))
            #expect(!solo.requestsAdditiveSliders(["source.c.additive.level"]))
            #expect(solo.analysisControls[level] != nil)
            #expect(solo.analysisControls[partials] == nil)
            #expect(throws: AlchemyPatch.Failure.self) {
                try solo.analysisSliders(to: edited, keys: [level, partials])
            }
            #expect(solo.analysisLayerSwitch(["source.a.enabled": false]) == nil)
            #expect(solo.analysisLayerSwitch(["source.b.enabled": true]) == "b")
            try checkCombinedLayerControls(expected, file: file, home: home)
            let swapped = try pair(b, a)
            #expect(!checker.matches(expected: expected, observed: swapped, project: nil))
            let duplicate = try pair(a, a)
            #expect(!checker.matches(expected: expected, observed: duplicate, project: nil))

            let first = home.appendingPathComponent("Fresh/Copy/CopyA0000-Tone-AF.aaz")
            let second = home.appendingPathComponent("Fresh/Copy/CopyB0000-Tone-AF.aaz")
            // Logic can embed the relative path on export. This changes
            // both file digests while keeping the original payloads intact.
            func companion(_ url: URL, _ payload: Data) throws -> URL {
                var bytes = Data([0x41, 0x41, 0x5a, 0x14])
                bytes.append(contentsOf: "~/Music/Tone.wav".utf8)
                bytes.append(0)
                bytes.append(payload)
                try bytes.write(to: url)
                return a.deletingLastPathComponent().appendingPathComponent(AlchemyLibrary.digest(bytes) + ".aaz")
            }
            let freshA = try companion(first, record(0.71))
            let wrongB = try companion(second, record(0.83))
            let candidate = try pair(first, second)
            try candidate.data.write(to: exported)
            func reload(_ patch: AlchemyPatch) throws -> AlchemySampleReadback.Observation {
                try AlchemySampleReadback.observe(candidate, exportedAt: exported, home: home,
                                                   publishingAnalysisFor: ["a", "b"], reloading: patch)
            }
            #expect(throws: AlchemySampleReadback.Failure.reloadMismatch) { try reload(expected) }
            #expect(!FileManager.default.fileExists(atPath: freshA.path))
            #expect(!FileManager.default.fileExists(atPath: wrongB.path))
            let freshB = try companion(second, record(0.74))
            for invalid in [swapped, duplicate, edited] {
                #expect(throws: AlchemySampleReadback.Failure.reloadMismatch) { try reload(invalid) }
                #expect(!FileManager.default.fileExists(atPath: freshA.path))
                #expect(!FileManager.default.fileExists(atPath: freshB.path))
            }
            let accepted = try reload(expected)
            #expect(checker.matches(expected: expected, observed: accepted.patch, project: nil))
            for url in [freshA, freshB, first, second] { try FileManager.default.removeItem(at: url) }
            try FileManager.default.moveItem(at: a, to: first)
            try FileManager.default.moveItem(at: b, to: second)
            let native = try pair(first, second)
            try native.data.write(to: exported)
            for invalid: Set<String> in [["a"], ["b"], ["a", "c"]] {
                #expect(throws: AlchemySampleReadback.Failure.self) {
                    try AlchemySampleReadback.observe(native, exportedAt: exported, home: home, publishingAnalysisFor: invalid)
                }
                #expect(!FileManager.default.fileExists(atPath: a.path))
                #expect(!FileManager.default.fileExists(atPath: b.path))
            }
            // A conflicting destination on the second source must be
            // detected before publishing the first, regardless of sort order.
            let conflict = Data("unrelated".utf8)
            try conflict.write(to: b, options: .withoutOverwriting)
            #expect(throws: AlchemySampleReadback.Failure.identity) {
                try AlchemySampleReadback.observe(native, exportedAt: exported, home: home,
                                                  publishingAnalysisFor: ["a", "b"])
            }
            #expect(!FileManager.default.fileExists(atPath: a.path))
            let retained = try Data(contentsOf: b)
            #expect(retained == conflict)
            try FileManager.default.removeItem(at: b)
            let result = try AlchemySampleReadback.observe(native, exportedAt: exported, home: home,
                                                            publishingAnalysisFor: ["a", "b"])
            #expect(result.patch.snapshot == expected.snapshot)
            #expect(result.sourceDigests.keys.sorted() == ["a", "b"])
            try FileManager.default.removeItem(at: b)
            #expect(throws: AlchemySampleReadback.Failure.self) { try checker.validateCandidate(expected, project: nil) }
            #expect(!checker.matches(expected: expected, observed: expected, project: nil))
        }
    }

    private func checkCombinedLayerControls(_ expected: AlchemyPatch, file: URL, home: URL) throws {
        var combined = try AlchemyPatch(data: Data(expected.lines.map { row in
            row == "SSpOn = 0" ? "SSpOn = 1" + expected.newline + "SSpMode = 1" + expected.newline +
                "SSpVol = 0.7943" + expected.newline + "SFmtSOn = 0" : row
        }.joined(separator: expected.newline).utf8))
        #expect(expected.layeredRenderEvidence(afterEnabling: "a").isEmpty)
        let evidence = combined.layeredRenderEvidence(afterEnabling: "a")
        #expect(evidence["verification_scope"] as? String == "native_patch_and_media")
        #expect(evidence["audio_verified"] as? Bool == false)
        #expect(evidence["render_check"] as? String == "reopen_after_layer_enable")
        #expect(combined.layeredRenderEvidence(afterEnabling: nil)["render_check"] == nil)
        #expect(combined.originalSamplePath(for: "b") == file.path)
        #expect(combined.originalSamplePath(for: "c") == nil)
        #expect(combined.layeredCombinedSources == ["a", "b"])
        #expect(combined.additiveControlSources.isEmpty)
        #expect(combined.analysisLayerSwitch(["source.b.enabled": false]) == "b")
        #expect(combined.analysisControls["source.a.spectral.level"]?.label == "Spectral Volume A:")
        #expect(combined.analysisControls["source.b.spectral.level"]?.label == "Spectral Volume B:")
        #expect(combined.synthesisSwitch(["source.b.formant.synthesis.enabled": true]) == "b")
        let baseline = combined.snapshot
        #expect(try combined.pairedLayers().steps.isEmpty)
        try combined.apply(changes: ["source.a.spectral.level": 0.6211, "source.b.spectral.level": 0.7202])
        let edited = combined.snapshot
        try combined.apply(changes: ["source.b.enabled": false])
        #expect(combined.layeredRenderEvidence(afterEnabling: "b")["render_check"] == nil)
        #expect(combined.analysisControls["source.b.spectral.level"] == nil)
        #expect(combined.synthesisSwitch(["source.b.formant.synthesis.enabled": true]) == nil)
        #expect(combined.analysisLayerSwitch(["source.a.enabled": false]) == nil)
        #expect(combined.analysisLayerSwitch(["source.b.enabled": true]) == "b")
        let library = AlchemyLibrary(home: home, resources: home)
        let plan = try combined.pairedLayers()
        #expect(plan.imported.snapshot == baseline)
        #expect(plan.steps.map(\.snapshot) == [edited, combined.snapshot])
        #expect(plan.steps.map(\.action) == [
            .sliders([.init(label: "Spectral Volume A:", prior: 7943, target: 6211),
                      .init(label: "Spectral Volume B:", prior: 7943, target: 7202)]),
            .disable("b")
        ])
        var synthesis = plan.imported
        try synthesis.apply(changes: ["source.a.formant.synthesis.enabled": true,
                                      "source.b.formant.synthesis.enabled": true])
        let synthesisPlan = try synthesis.pairedLayers()
        #expect(synthesisPlan.imported.snapshot == baseline)
        #expect(synthesisPlan.steps.map(\.action) == [.synthesis("a"), .synthesis("b")])
        #expect(synthesisPlan.steps.last?.snapshot == synthesis.snapshot)
        var silent = combined
        try silent.apply(changes: ["source.a.enabled": false])
        #expect(throws: AlchemyPatch.Failure.unsupportedLayout("combined_pair")) {
            try silent.pairedLayers()
        }
        let second = try #require(combined.sections.first { $0.kind == "source" && $0.ordinal == 2 })
        let spectral = try #require(second.fields["SSpOn"]?.first)
        var rows = combined.lines
        rows[spectral] = "SSpOn = 0"
        let mixed = try AlchemyPatch(data: Data(rows.joined(separator: combined.newline).utf8))
        #expect(mixed.hasLayeredSpectralAnalysis)
        #expect(mixed.layeredCombinedSources.isEmpty)
        #expect(mixed.analysisLayerSwitch(["source.b.enabled": true]) == nil)
        #expect(mixed.analysisControls.isEmpty)
        #expect(throws: AlchemyPatch.Failure.unsupportedLayout("combined_pair")) {
            try mixed.combinedRecipe(library: library, project: nil)
        }
    }

    @Test func preflightRejectsDisabledOrMixedAnalysisBeforeMutation() throws {
        let fixtures = AlchemySampleReadbackTests()
        // fixture() uses realpath before creating files for O_NOFOLLOW_ANY.
        try fixtures.fixture { home, file, _, _ in
            let checker = Reload(home: home)
            let zone = try store(record(0.75), source: file, home: home)
            let active = try syntheticPatch(file, zone)
            try checker.validateCandidate(active, project: nil)
            let source = try #require(active.sections.first(where: { $0.kind == "source" }))
            for key in ["SOn", "SAdOn", "SAdMode", "SVAOn", "SNsOn", "SSpOn", "SGrOn"] {
                var rows = active.lines
                let row = try #require(source.fields[key]?.first)
                rows[row] = key + " = " + (rows[row].hasSuffix("1") ? "0" : "1")
                let invalid = try AlchemyPatch(data: Data(rows.joined(separator: active.newline).utf8))
                #expect(throws: AlchemySampleReadback.Failure.layout) {
                    try checker.validateCandidate(invalid, project: nil)
                }
            }
            let mixed = try syntheticPatch(file, zone, second: file.path)
            #expect(throws: AlchemySampleReadback.Failure.layout) {
                try checker.validateCandidate(mixed, project: nil)
            }
            try FileManager.default.removeItem(at: zone)
            #expect(throws: AlchemySampleReadback.Failure.self) {
                try checker.validateCandidate(active, project: nil)
            }
        }
    }

    @Test func preflightLeavesNonAnalysisPatchesToTheirOwnReaders() throws {
        let fixtures = AlchemySampleReadbackTests()
        let dry = try fixtures.patch(source: "", zone: "")
        let sample = try fixtures.patch(source: "/no/fixture.wav", zone: "/no/fixture.wav")
        try AlchemySampleReadback.validateAnalysisCandidate(dry, project: nil)
        try AlchemySampleReadback.validateAnalysisCandidate(sample, project: nil)
    }

    @Test func reloadRequiresFullSourceIdentityAndEveryUnrelatedSetting() throws {
        let fixtures = AlchemySampleReadbackTests()
        try fixtures.fixture { home, file, _, _ in
            let checker = Reload(home: home)
            let project = home.appendingPathComponent("Workspace/Controlled.logicx")
            let media = project.appendingPathComponent("Media/Alchemy Samples/Tone.wav")
            try FileManager.default.createDirectory(at: media.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: media)
            let start = Float(35_000.0 / 48_000 + 0.014)
            let a = try store(record(0.7, start: start), source: file, home: home)
            let b = try store(record(Float(0.7).nextDown, start: start), source: media, home: home)
            let before = try syntheticPatch(file, a)
            let after = try syntheticPatch(media, b)
            #expect(checker.matches(expected: before, observed: before, project: nil))
            #expect(checker.matches(expected: before, observed: after, project: project))
            #expect(!checker.matches(expected: before, observed: after, project: nil))
            let other = home.appendingPathComponent("Workspace/Sibling.logicx")
            #expect(!checker.matches(expected: before, observed: after, project: other))
            var changed = after
            try changed.apply(changes: ["master.volume": 0.2])
            #expect(!checker.matches(expected: before, observed: changed, project: project))
            let mixed = try syntheticPatch(file, a, second: file.path)
            #expect(!checker.matches(expected: mixed, observed: mixed, project: nil))
            try FileManager.default.removeItem(at: media)
            try fixtures.audio(media, changed: true)
            #expect(!checker.matches(expected: before, observed: after, project: project))
        }
    }

    @Test func invalidHeadersForgedNamesAndLinksRefuseEvenWhenBothSidesMatch() throws {
        try AlchemySampleReadbackTests().fixture { home, file, _, _ in
            let checker = Reload(home: home)
            let wrong = try store(record(0.75), source: file, home: home, version: 0x13)
            let other = try store(record(0.75), source: home.appendingPathComponent("Music/Other.wav"), home: home)
            for url in [wrong, other] {
                let patch = try syntheticPatch(file, url)
                #expect(!checker.matches(expected: patch, observed: patch, project: nil))
            }
            let valid = try store(record(0.75), source: file, home: home)
            let patch = try syntheticPatch(file, valid)
            #expect(checker.matches(expected: patch, observed: patch, project: nil))
            let moved = home.appendingPathComponent("moved.aaz")
            let manager = FileManager.default
            try manager.moveItem(at: valid, to: moved)
            try manager.createSymbolicLink(at: valid, withDestinationURL: moved)
            #expect(!checker.matches(expected: patch, observed: patch, project: nil))
            try manager.removeItem(at: valid)
            try manager.linkItem(at: moved, to: valid)
            #expect(!checker.matches(expected: patch, observed: patch, project: nil))
            try manager.removeItem(at: valid)
            var forged = try Data(contentsOf: moved)
            forged.append(0)
            try forged.write(to: valid)
            #expect(!checker.matches(expected: patch, observed: patch, project: nil))
        }
    }
}
#endif
