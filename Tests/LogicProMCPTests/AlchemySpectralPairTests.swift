import Foundation
import Testing
@testable import LogicProMCP

private func spectralFixture(_ name: String) throws -> AlchemyPatch {
    let folder = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_PAIR"])
    let file = URL(fileURLWithPath: folder).appendingPathComponent(name + ".acp")
    return try AlchemyPatch(data: Data(contentsOf: file))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_PAIR"] != nil))
func spectralPairPreflight() throws {
    let patch = try spectralFixture("SpectralOpen")
    #expect(patch.spectralOnlySources == ["a"])
    for target in ["b", "c", "d"] {
        #expect(patch.acceptsAnalysis(source: target, spectral: true, combined: false))
        #expect(!patch.acceptsAnalysis(source: target, spectral: false, combined: true))
        #expect(!patch.acceptsAnalysis(source: target, spectral: false, combined: false))
    }
    #expect(!patch.acceptsAnalysis(source: "a", spectral: true, combined: false))
    #expect(!patch.acceptsAnalysis(source: "b", spectral: true, combined: true))
    let synth = try #require(patch.sections.first { $0.kind == "source" })
    for (key, value) in ["SOn": "0", "SVAOn": "1", "SAdOn": "1", "SAdMode": "1",
                         "SAdEfT1": "1", "SAdPVar": "0.0200", "SSpMode": "1", "SGrOn": "1",
                         "GpName": "Other", "SAdEP2": "0.1000"] {
        var rows = patch.lines
        let index = try #require(synth.fields[key]?.first)
        rows[index] = key + " = " + value
        let altered = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
        #expect(!altered.acceptsAnalysis(source: "b", spectral: true, combined: false), "Changed \(key)")
    }
    var changed = patch
    try changed.apply(changes: ["master.pan": 0.2])
    #expect(!changed.acceptsAnalysis(source: "b", spectral: true, combined: false))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_EXPORTS"] != nil))
func spectralPairNativeExports() throws {
    let original = try spectralFixture("spairpre118")
    let after = try spectralFixture("spairpost118")
    for patch in [original, after] {
        try #require(patch.spectralOnlySources == ["a", "b"])
        #expect(patch.layeredCombinedSources.isEmpty)
        #expect(patch.additiveControlSources.isEmpty)
        #expect(!patch.acceptsAnalysis(source: "c", spectral: true, combined: false))
        #expect(!patch.acceptsAnalysis(source: "b", spectral: true, combined: false))
        #expect(patch.analysisLayerSwitch(["source.b.enabled": false]) == "b")
        #expect(patch.analysisLayerSwitch(["source.a.enabled": false, "source.b.enabled": false]) == nil)
        let ids = ["a", "b"].flatMap { source in
            ["level", "high_pass", "low_pass"].map { "source.\(source).spectral.\($0)" }
        }
        #expect(Set(patch.analysisControls.keys) == Set(ids))
        var muted = patch
        try muted.apply(changes: ["source.b.enabled": false])
        #expect(muted.analysisLayerSwitch(["source.a.enabled": false]) == nil)
        #expect(muted.analysisLayerSwitch(["source.b.enabled": true]) == "b")
        #expect(muted.analysisControls["source.b.spectral.level"] == nil)
        var quiet = muted
        try quiet.apply(changes: ["source.a.spectral.level": 0.5143])
        let edits = try muted.analysisSliders(to: quiet, keys: ["source.a.spectral.level"])
        #expect(edits == [.init(label: "Spectral Volume A:", prior: 7943, target: 5143)])
        try quiet.apply(changes: ["source.a.spectral.level": 0.7943, "source.b.enabled": true])
        #expect(quiet.data == patch.data)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_BANDS"] != nil))
func spectralPairSliderRecall() throws {
    let baseline = try spectralFixture("spairpost118")
    let edited = try spectralFixture("spairsix118")
    let reopened = try spectralFixture("spairsixback118")
    let changes = [
        "source.a.spectral.level": 0.6113, "source.a.spectral.high_pass": 0.0311, "source.a.spectral.low_pass": 0.9134,
        "source.b.spectral.level": 0.5637, "source.b.spectral.high_pass": 0.0532, "source.b.spectral.low_pass": 0.8561
    ]
    var expected = baseline
    try expected.apply(changes: changes)
    let moves = try baseline.analysisSliders(to: expected, keys: Set(changes.keys))
    #expect(Set(moves.map(\.target)) == [6113, 311, 9134, 5637, 532, 8561])
    #expect(Set(moves.map(\.label)).count == 6)
    for patch in [edited, reopened] {
        // Each independent export has its own folder. Compare the full
        // snapshot after replacing only those source-specific zone paths.
        try #require(patch.spectralOnlySources == ["a", "b"])
        var rows = patch.lines
        for source in ["A", "B"] {
            let name = try #require(baseline.samples[source.lowercased()]?.first)
            let suffix = source + "0000-" + (name as NSString).deletingPathExtension + "-S.aaz"
            let indices = rows.indices.filter { rows[$0].hasPrefix("ZnFile = ") && rows[$0].hasSuffix(suffix) }
            try #require(indices.count == 1)
            let index = indices[0]
            try #require(expected.lines.indices.contains(index) && expected.lines[index].hasSuffix(suffix))
            rows[index] = expected.lines[index]
        }
        let canonical = try AlchemyPatch(data: Data(rows.joined(separator: patch.newline).utf8))
        #expect(canonical.snapshot == expected.snapshot)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_TRANSFER"] != nil))
func spectralPairPortableRecall() throws {
    let folder = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_PAIR"])
    let root = URL(fileURLWithPath: folder)
    let project = root.appendingPathComponent("Conductor Dual Spectral.logicx")
    for name in ["spairpost118", "spairsix118"] {
        let patch = try spectralFixture(name)
        let file = root.appendingPathComponent(name + ".acp")
        let measured = try AlchemySampleReadback.observe(patch, exportedAt: file, project: project)
        let pair = try #require(AlchemySampleReadback.ProjectPair(measured, project: project))
        let original = try pair.originalPatch(for: measured.patch, project: project)
        let inputs = try AlchemySampleReadback.observe(original, exportedAt: nil, project: project)
        let proof = try AlchemyPortablePair(original: inputs, measured: measured, project: project)
        try proof.requireOriginal(inputs)
        try proof.verify(measured, project: project)
        let destination = root.appendingPathComponent("Conductor Spectral Transfer.logicx")
        for export in ["sptransfer118", "sptransferback118"] {
            let copy = try spectralFixture(export)
            let url = root.appendingPathComponent(export + ".acp")
            let loaded = try AlchemySampleReadback.observe(copy, exportedAt: url, project: destination)
            if name == "spairsix118" {
                try proof.verify(loaded, project: destination)
            } else {
                // Same audio and analysis identities, different slider settings.
                #expect(throws: (any Error).self) { try proof.verify(loaded, project: destination) }
            }
        }
        let recipe = try #require(try original.combinedRecipe(library: AlchemyLibrary(), project: project))
        #expect(recipe.first?.source == "a")
        #expect(recipe.source == "b")
        #expect(recipe.steps.count == (name == "spairsix118" ? 1 : 0))
        #expect(throws: (any Error).self) { try pair.originalPatch(for: measured.patch, project: root) }
        var changed = original
        try changed.apply(changes: ["master.pan": 0.2])
        #expect(throws: (any Error).self) { try changed.combinedRecipe(library: AlchemyLibrary(), project: project) }
        let different = try AlchemySampleReadback.observe(changed, exportedAt: nil, project: project)
        #expect(throws: (any Error).self) { try proof.requireOriginal(different) }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_SPECTRAL_PAIR"] != nil))
func analysisPreflightChecksRowsErasedByReconstruction() throws {
    let patch = try spectralFixture("SpectralOpen")
    let synth = try #require(patch.sections.first { $0.kind == "source" })
    let zone = try #require(patch.sections.first { $0.kind == "zone" })
    for (spectral, combined) in [(true, false), (false, true), (false, false)] {
        var rows = patch.lines
        // Derive synthetic engine variants from the same single-zone fixture.
        if !spectral {
            for (key, value) in ["SAdOn": "1", "SAdMode": "1", "SAdEfT1": "1", "SAdPVar": "1.0000",
                                 "SAdEP1": "0.5000", "SAdEP2": "0.5000", "SSpOn": combined ? "1" : "0",
                                 "SSpMode": combined ? "1" : "0"] {
                let index = try #require(synth.fields[key]?.first)
                rows[index] = key + " = " + value
            }
        }
        func accepts(_ lines: [String]) throws -> Bool {
            let candidate = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
            return candidate.acceptsAnalysis(source: "b", spectral: spectral, combined: combined)
        }
        let eligible = try accepts(rows)
        try #require(eligible)
        for (key, value) in ["GpName": "Other", "SAdEP1": "0.4000", "SAdEP2": "0.3000",
                             "SAdPVar": "0.5000", "ZnLoopMd": "1"] {
            var altered = rows
            let index = try #require((synth.fields[key] ?? zone.fields[key])?.first)
            altered[index] = key + " = " + value
            let accepted = try accepts(altered)
            #expect(!accepted, "Changed \(key)")
        }
        for key in ["ZnWarpMk", "ZnSlceMk"] {
            let index = try #require(zone.fields[key]?.first) + 1
            for column in [0, 3] {
                var altered = rows
                var marks = rows[index].components(separatedBy: "\t")
                marks[column] = "0.1250000000000000"
                altered[index] = marks.joined(separator: "\t")
                let accepted = try accepts(altered)
                #expect(!accepted, "Changed \(key) column \(column)")
            }
        }
    }
}
