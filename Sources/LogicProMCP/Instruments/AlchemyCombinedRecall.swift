import Foundation

extension AlchemyPatch {
    /// Loading an ACP directly re-quantizes both analyses. Reconstruct only a
    /// single-source import whose *entire* predecessor matches Initialize Setting.
    /// Existing edits, other zones and unrecognized fields are never discarded.
    struct CombinedRecipe {
        let source: String
        let sample: AlchemyLibrary.Sample
        let importedSnapshot: String
        let steps: [LayerStep]
    }

    struct LayerStep {
        enum Action: Equatable { case phase(Int), disable, synthesis(String), sliders([AnalysisSlider]) }
        let action: Action
        let snapshot: String
    }

    /// Reverse only the edits that can be replayed natively. The
    /// unedited import must still pass the full initialize/analysis checks.
    func combinedLayers(source: String) throws -> (imported: Self, steps: [LayerStep]) {
        guard combinedSource == source else { throw Failure.unsupportedLayout("combined_source") }
        var imported = self
        var resets = [String: Any]()
        var edits = [String: Any]()
        for (id, control) in analysisControls {
            let initial = Double(control.initial) / 10000
            guard let value = fields[id]?.decoded as? Double else { throw Failure.unavailable(id) }
            if value != initial {
                resets[id] = initial
                edits[id] = value
            }
        }
        if !resets.isEmpty { try imported.apply(changes: resets) }
        let sliders = try imported.analysisSliders(to: self, keys: Set(edits.keys))
        let synthesis = "source.\(source).formant.synthesis.enabled"
        let synthOn = imported.fields[synthesis]?.text == "1"
        if synthOn { try imported.apply(changes: [synthesis: false]) }
        let layers = try imported.oscillatorLayers(source: source)
        var replay = imported
        var steps = layers.steps
        if synthOn {
            try replay.apply(changes: [synthesis: true])
            steps.append(.init(action: .synthesis(source), snapshot: replay.snapshot))
        }
        if !sliders.isEmpty {
            try replay.apply(changes: edits)
            steps.append(.init(action: .sliders(sliders), snapshot: replay.snapshot))
        }
        guard replay.snapshot == snapshot else { throw Failure.unsupportedLayout("combined_sliders") }
        return (layers.imported, steps)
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
            layerSteps.append(.init(action: .disable, snapshot: replay.snapshot))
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
        guard let source = combinedSource, samplePaths.count == 2,
              fields["source.\(source).enabled"]?.text == "1", changes.count == 1,
              changes["source.\(source).formant.synthesis.enabled"] != nil else { return nil }
        return source
    }

    func canEditLayerA(_ changes: [String: Any]) -> Bool {
        guard let source = combinedSource, source != "a", samplePaths.count == 2,
              fields["source.\(source).enabled"]?.text == "1" else { return false }
        guard changes.count == 1 else { return false }
        if changes["source.a.enabled"] != nil { return true }
        return changes["source.a.oscillator.phase"] != nil &&
            fields["source.a.enabled"]?.text == "1" &&
            fields["source.a.oscillator.enabled"]?.text == "1"
    }

    func combinedRecipe(library: AlchemyLibrary, project: URL?) throws -> CombinedRecipe? {
        guard let source = combinedSource, let path = samplePaths.first, !path.isEmpty else { return nil }
        let sample = try library.sample(path: path)
        let (imported, steps) = try combinedLayers(source: source)
        let baseline = try imported.combinedPredecessor(source: source)
        guard baseline.isInitialized,
              imported.verifiesAdditiveImport(from: baseline, source: source, sample: sample, project: project, combined: true)
        else { throw Failure.unsupportedLayout("combined_recipe") }
        return CombinedRecipe(source: source, sample: sample, importedSnapshot: imported.snapshot, steps: steps)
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
