import Foundation

extension AlchemyPatch {
    /// Direct ACP loads re-quantize analyses. Reverse each native import
    /// independently until the entire predecessor matches Initialize Setting.
    /// Existing edits, other zones and unrecognized fields are never discarded.
    struct FirstImport {
        let source: String
        let sample: AlchemyLibrary.Sample
        let patch: AlchemyPatch
    }

    struct CombinedRecipe {
        let first: FirstImport?
        let source: String
        let sample: AlchemyLibrary.Sample
        let formant: Bool
        let importedSnapshot: String
        let steps: [LayerStep]
    }

    struct LayerStep {
        enum Action: Equatable { case phase(Int), disable(String), synthesis(String), sliders([AnalysisSlider]) }
        let action: Action
        let snapshot: String
    }

    /// Reverse only the edits that can be replayed natively. The
    /// unedited import must still pass the full initialize/analysis checks.
    func combinedLayers(source: String) throws -> (imported: Self, steps: [LayerStep]) {
        guard combinedSource == source else { throw Failure.unsupportedLayout("combined_source") }
        return try replayLayers(owners: [source], oscillator: source)
    }

    var analysisPairSources: Set<String> {
        let combined = layeredCombinedSources
        if combined.count == 2 { return combined }
        let spectral = spectralOnlySources
        return spectral.count == 2 ? spectral : []
    }

    /// Reconstruct both import snapshots with the engines active. Restore
    /// sliders before any mute, since Logic hides controls on inactive sources.
    func pairedLayers() throws -> (imported: Self, steps: [LayerStep]) {
        let owners = analysisPairSources.sorted()
        guard owners.count == 2, owners.contains(where: { fields["source.\($0).enabled"]?.text == "1" }) else {
            throw Failure.unsupportedLayout("combined_pair")
        }
        return try replayLayers(owners: owners, oscillator: nil)
    }

    private func replayLayers(owners: [String], oscillator: String?) throws -> (imported: Self, steps: [LayerStep]) {
        var active = self
        let muted = owners.filter { fields["source.\($0).enabled"]?.text == "0" }
        for id in muted { try active.apply(changes: ["source.\(id).enabled": true]) }
        var imported = active
        var resets = [String: Any]()
        var edits = [String: Any]()
        for (id, control) in active.analysisControls {
            let initial = Double(control.initial) / 10000
            guard let value = active.fields[id]?.decoded as? Double else { throw Failure.unavailable(id) }
            if value != initial {
                resets[id] = initial
                edits[id] = value
            }
        }
        if !resets.isEmpty { try imported.apply(changes: resets) }
        let sliders = try imported.analysisSliders(to: active, keys: Set(edits.keys))
        let enabled = owners.filter { imported.fields["source.\($0).formant.synthesis.enabled"]?.text == "1" }
        for id in enabled { try imported.apply(changes: ["source.\(id).formant.synthesis.enabled": false]) }
        var replay = imported
        var steps = [LayerStep]()
        if let oscillator {
            let layers = try imported.oscillatorLayers(source: oscillator)
            imported = layers.imported
            steps = layers.steps
        }
        for id in enabled {
            try replay.apply(changes: ["source.\(id).formant.synthesis.enabled": true])
            steps.append(.init(action: .synthesis(id), snapshot: replay.snapshot))
        }
        if !sliders.isEmpty {
            try replay.apply(changes: edits)
            steps.append(.init(action: .sliders(sliders), snapshot: replay.snapshot))
        }
        for id in muted {
            try replay.apply(changes: ["source.\(id).enabled": false])
            steps.append(.init(action: .disable(id), snapshot: replay.snapshot))
        }
        guard replay.snapshot == snapshot else { throw Failure.unsupportedLayout("combined_sliders") }
        return (imported, steps)
    }

    private func oscillatorLayers(source: String) throws -> (imported: Self, steps: [LayerStep]) {
        if source == "a" { return (self, []) }
        var imported = self
        let phaseID = "source.a.oscillator.phase"
        let enabledID = "source.a.enabled"
        guard let phase = fields[phaseID]?.decoded as? Double, (0...1).contains(phase),
              let enabled = fields[enabledID]?.decoded as? Bool,
              fields["source.a.oscillator.enabled"]?.text == "1" else {
            throw Failure.unsupportedLayout("combined_layer")
        }
        if !enabled { try imported.apply(changes: [enabledID: true]) }
        if phase != 1 { try imported.apply(changes: [phaseID: 1.0]) }
        var replay = imported
        var layerSteps = [LayerStep]()
        if phase != 1 {
            try replay.apply(changes: [phaseID: phase])
            layerSteps.append(.init(action: .phase(Int((phase * 10000).rounded())), snapshot: replay.snapshot))
        }
        if !enabled {
            try replay.apply(changes: [enabledID: false])
            layerSteps.append(.init(action: .disable("a"), snapshot: replay.snapshot))
        }
        guard replay.snapshot == snapshot else { throw Failure.unsupportedLayout("combined_replay") }
        return (imported, layerSteps)
    }

    var combinedSource: String? {
        guard let source = analysisSource, let ordinal = Self.sourceIDs.firstIndex(of: source),
              let synth = sections.first(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              synth.fields["SAdOn"]?.contains(where: { lines[$0] == "SAdOn = 1" }) == true,
              synth.fields["SSpOn"]?.contains(where: { lines[$0] == "SSpOn = 1" }) == true else { return nil }
        return source
    }

    func synthesisSwitch(_ changes: [String: Any]) -> String? {
        guard changes.count == 1 else { return nil }
        return combinedControlSources.first { changes["source.\($0).formant.synthesis.enabled"] != nil }
    }

    func canEditLayerA(_ changes: [String: Any]) -> Bool {
        // Isolate a B–D import without reloading and rounding its analysis.
        if let owner = singleActiveAdditiveSource, owner != "a" {
            return changes.count == 1 && changes["source.a.enabled"] != nil &&
                fields["source.a.oscillator.enabled"]?.text == "1"
        }
        guard let source = combinedSource, source != "a", samplePaths.count == 2,
              fields["source.\(source).enabled"]?.text == "1" else { return false }
        guard changes.count == 1 else { return false }
        if changes["source.a.enabled"] != nil { return true }
        return changes["source.a.oscillator.phase"] != nil &&
            fields["source.a.enabled"]?.text == "1" &&
            fields["source.a.oscillator.enabled"]?.text == "1"
    }

    var singleSpectralSource: String? {
        guard let source = analysisSource, spectralOnlySources == [source],
              fields["source.\(source).enabled"]?.text == "1" else { return nil }
        return source
    }

    /// A single spectral analysis can only be rebuilt from its original
    /// import. Refuse opaque edits that the native replay cannot reproduce.
    func spectralRecipe(library: AlchemyLibrary, project: URL?) throws -> CombinedRecipe {
        guard let source = singleSpectralSource, let path = originalSamplePath(for: source)
        else { throw Failure.unsupportedLayout("spectral_source") }
        let sample = try library.sample(path: path)
        let (imported, steps) = try replayLayers(owners: [source], oscillator: source)
        let baseline = try imported.combinedPredecessor(source: source)
        guard baseline.isInitialized,
              let formant = imported.fields["source.\(source).formant.analysis.enabled"]?.decoded as? Bool,
              imported.verifiesAdditiveImport(from: baseline, source: source, sample: sample,
                                              project: project, spectral: true, formant: formant)
        else { throw Failure.unsupportedLayout("spectral_recipe") }
        return CombinedRecipe(first: nil, source: source, sample: sample, formant: formant,
                              importedSnapshot: imported.snapshot, steps: steps)
    }

    func combinedRecipe(library: AlchemyLibrary, project: URL?) throws -> CombinedRecipe? {
        if hasLayeredSpectralAnalysis {
            let owners = analysisPairSources.sorted()
            let (imported, steps) = try pairedLayers()
            guard owners.count == 2,
                  let path = originalSamplePath(for: owners[1])
            else { throw Failure.unsupportedLayout("combined_pair") }
            let second = try library.sample(path: path)
            let previous = try imported.analysisPredecessor(source: owners[1])
            let combined = layeredCombinedSources.count == 2
            guard let formant = imported.fields["source.\(owners[1]).formant.analysis.enabled"]?.decoded as? Bool,
                  imported.verifiesAdditiveImport(from: previous, source: owners[1], sample: second,
                                                  project: project, spectral: !combined, combined: combined, formant: formant),
                  previous.analysisSource == owners[0], let firstPath = previous.originalSamplePath(for: owners[0]),
                  let firstFormant = previous.fields["source.\(owners[0]).formant.analysis.enabled"]?.decoded as? Bool
            else { throw Failure.unsupportedLayout("combined_pair_predecessor") }
            let first = try library.sample(path: firstPath)
            let baseline = try previous.analysisPredecessor(source: owners[0])
            guard baseline.isInitialized,
                  previous.verifiesAdditiveImport(from: baseline, source: owners[0], sample: first,
                                                  project: project, spectral: !combined, combined: combined, formant: firstFormant),
                  first.data.count <= AlchemyLibrary.maximumSampleBytes - second.data.count
            else { throw Failure.unsupportedLayout("combined_pair_predecessor") }
            return CombinedRecipe(first: .init(source: owners[0], sample: first, patch: previous),
                                  source: owners[1], sample: second, formant: formant, importedSnapshot: imported.snapshot, steps: steps)
        }
        guard let source = combinedSource, let path = samplePaths.first, !path.isEmpty else { return nil }
        let sample = try library.sample(path: path)
        let (imported, steps) = try combinedLayers(source: source)
        let baseline = try imported.combinedPredecessor(source: source)
        guard baseline.isInitialized,
              let formant = imported.fields["source.\(source).formant.analysis.enabled"]?.decoded as? Bool,
              imported.verifiesAdditiveImport(from: baseline, source: source, sample: sample, project: project, combined: true, formant: formant)
        else { throw Failure.unsupportedLayout("combined_recipe") }
        return CombinedRecipe(first: nil, source: source, sample: sample, formant: formant, importedSnapshot: imported.snapshot, steps: steps)
    }

    func combinedPredecessor(source: String) throws -> Self {
        guard analysisSource == source, samplePaths.count == 2 else { throw Failure.unsupportedLayout("combined_zone") }
        return try analysisPredecessor(source: source)
    }

    // Reverse exactly one native import, preserving every other source.
    func analysisPredecessor(source: String) throws -> Self {
        guard managedAnalysisSources.contains(source), let ordinal = Self.sourceIDs.firstIndex(of: source),
              let i = sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              sections.indices.contains(i + 1), sections[i + 1].kind == "zone",
              samples[source]?.count == 2 else { throw Failure.unsupportedLayout("combined_zone") }
        var rows = lines
        func position(_ section: Section, _ key: String) throws -> Int {
            guard let positions = section.fields[key], positions.count == 1, let index = positions.first
            else { throw Failure.unsupportedLayout(key) }
            return index
        }
        let defaults = [
            "SOn": source == "a" ? "1" : "0", "SStereo": "1", "SFile": "", "SAdOn": "0", "SAdMode": "0", "SAdEfT1": "2",
            "SVAOn": "1", "SSpOn": "0", "SSpMode": "0", "SAdPVar": "0.0000",
            "SAdEP1": "1.0000", "SAdEP2": "0.0000", "SFmtAOn": "0", "GpName": "Group"
        ]
        for (key, value) in defaults {
            rows[try position(sections[i], key)] = key + " = " + value
        }
        let zone = sections[i + 1]
        for (key, value) in ["ZnFile": "", "ZnKey": "60", "ZnTunFin": "0.500", "ZnLoopMd": "1"] {
            rows[try position(zone, key)] = key + " = " + value
        }
        for key in ["ZnWarpMk", "ZnSlceMk"] {
            let index = try position(zone, key) + 1
            guard zone.range.contains(index) else { throw Failure.unsupportedLayout(key) }
            rows[index] = "0.0000000000000000\t1.0000000000000000\t1.4923076629638672\t1.5000000000000000\t"
        }
        return try Self(data: Data(rows.joined(separator: newline).utf8))
    }
}
