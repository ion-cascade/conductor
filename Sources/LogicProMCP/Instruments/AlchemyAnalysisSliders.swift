import ApplicationServices
import Foundation

extension AlchemyPatch {
    struct AnalysisSlider: Equatable, Sendable {
        let label: String
        let prior: Int
        let target: Int
    }

    private static let additiveSliders = [
        ("level", "Volume", 7943), ("partials", "Num Partials", 6815), ("pitch_variation", "Pitch Var", 10000),
    ]

    // An unavailable member of a native slider batch must not silently
    // redirect the entire request through a settings reload.
    func requestsAdditiveSliders(_ keys: Set<String>) -> Bool {
        guard !keys.isEmpty else { return false }
        let owners = additiveControlSources
        return keys.allSatisfy { id in
            owners.contains { source in
                Self.additiveSliders.contains { id == "source.\(source).additive." + $0.0 }
            }
        }
    }

    /// Only the analysis owner's controls may use this path. Names are
    /// selected by the server and never taken from client-supplied UI text.
    var analysisControls: [String: (label: String, initial: Int)] {
        var controls = [String: (label: String, initial: Int)]()
        for source in combinedControlSources {
            controls.merge(analysisControls(for: source)) { existing, _ in existing }
        }
        // Pure spectral layers also need in-place edits. Keep the native
        // formant controls separate from the three spectral sliders.
        if hasLayeredSpectralAnalysis {
            for source in spectralOnlySources where fields["source.\(source).enabled"]?.text == "1" {
                let prefix = "source.\(source).spectral."
                for (id, control) in analysisControls(for: source) where id.hasPrefix(prefix) {
                    controls[id] = control
                }
            }
        }
        // A full settings reload can round the terminal coefficients in
        // an additive analysis. Edit only active imports in place.
        for source in additiveControlSources where fields["source.\(source).enabled"]?.text == "1" {
            for (suffix, name, initial) in Self.additiveSliders {
                let id = "source.\(source).additive." + suffix
                guard fields[id]?.routes.isEmpty == true else { continue }
                controls[id] = ("Additive " + name + " " + source.uppercased() + ":", initial)
            }
        }
        return controls
    }

    // Prove the shape of every owner, including muted peers. A plain
    // sample, a second zone or a combined engine needs its own edit path.
    var additiveControlSources: Set<String> {
        let owners = managedAnalysisSources
        let files = samples
        guard !owners.isEmpty, owners == Set(files.keys), samplePaths.count == 2 * owners.count else { return [] }
        for source in owners {
            let base = "source.\(source)."
            guard files[source]?.count == 2,
                  fields[base + "additive.enabled"]?.text == "1",
                  fields[base + "additive.mode"]?.text == "1",
                  fields[base + "spectral.enabled"]?.text == "0",
                  fields[base + "granular.enabled"]?.text == "0" else { return [] }
        }
        return owners
    }

    var singleActiveAdditiveSource: String? {
        guard let source = analysisSource, additiveControlSources.contains(source),
              fields["source.\(source).enabled"]?.text == "1" else { return nil }
        return source
    }

    var combinedControlSources: Set<String> {
        let sources: Set<String>
        if let source = combinedSource, samplePaths.count == 2 { sources = [source] }
        else { sources = layeredCombinedSources }
        return sources.filter { fields["source.\($0).enabled"]?.text == "1" }
    }

    private func analysisControls(for source: String) -> [String: (label: String, initial: Int)] {
        var descriptors = [
            ("spectral.level", "Spectral Volume", 7943),
            ("spectral.high_pass", "Spectral Low Cut", 0),
            ("spectral.low_pass", "Spectral High Cut", 10000),
            ("formant.analysis.shift", "Formant Ana Shift", 5000),
            ("formant.analysis.key_tracking", "Formant Ana Key Track", 10000),
            ("formant.analysis.size", "Formant Ana Size", 5000),
            ("formant.analysis.centre", "Formant Ana Center", 0),
            ("formant.analysis.smooth", "Formant Ana Smooth", 5000),
        ]
        if fields["source.\(source).formant.synthesis.enabled"]?.text == "1" {
            descriptors += [
                ("formant.synthesis.shift", "Formant Synth Shift", 5000),
                ("formant.synthesis.size", "Formant Synth Size", 5000),
                ("formant.synthesis.centre", "Formant Synth Center", 0),
                ("formant.synthesis.select", "Formant Synth Vowel", 0),
            ]
        }
        var result: [String: (label: String, initial: Int)] = [:]
        for (suffix, name, initial) in descriptors {
            let id = "source.\(source)." + suffix
            guard let field = fields[id], field.routes.isEmpty else { continue }
            result[id] = (name + " " + source.uppercased() + ":", initial)
        }
        return result
    }

    func analysisSliders(to next: Self, keys: Set<String>) throws -> [AnalysisSlider] {
        let controls = analysisControls
        return try keys.sorted().compactMap { id in
            guard let control = controls[id], let prior = fields[id]?.decoded as? Double,
                  let target = next.fields[id]?.decoded as? Double,
                  (0...1).contains(prior), (0...1).contains(target) else {
                throw Failure.unavailable(id)
            }
            guard prior != target else { return nil }
            return AnalysisSlider(label: control.label, prior: Int((prior * 10000).rounded()),
                                  target: Int((target * 10000).rounded()))
        }
    }
}

extension AlchemyNative.CombinedControls {
    /// Resolve all labels and prior values before the first write. Retain row
    /// identities only. SwiftUI recreates slider children as they scroll.
    func applySliders(_ changes: [AlchemyPatch.AnalysisSlider]) async throws {
        let context = try table()
        let retained = context.0
        let labels = Set(changes.map(\.label))
        guard !changes.isEmpty, labels.count == changes.count,
              let rows: [AXUIElement] = AXHelpers.getAttribute(retained, kAXRowsAttribute, runtime: ax),
              (1...2048).contains(rows.count) else { throw AlchemyNative.Failure.unavailable("analysis_rows") }
        var matches = [String: Int]()
        func checked(_ row: AXUIElement, _ change: AlchemyPatch.AnalysisSlider) throws -> AXUIElement {
            guard let slider = try match(row, name: change.label, role: kAXSliderRole),
                  (AXHelpers.getAttribute(slider, kAXEnabledAttribute, runtime: ax) as Bool?) == true,
                  (AXHelpers.getAttribute(slider, kAXMinValueAttribute, runtime: ax) as NSNumber?)?.doubleValue == 0,
                  (AXHelpers.getAttribute(slider, kAXMaxValueAttribute, runtime: ax) as NSNumber?)?.doubleValue == 10000,
                  (AXHelpers.getAttribute(slider, kAXValueAttribute, runtime: ax) as NSNumber?)?.doubleValue == Double(change.prior)
            else { throw AlchemyNative.Failure.unavailable("analysis_slider_changed") }
            return slider
        }
        try await visitVisible(context, rows, AlchemyNative.analysisSourceRows(rows.indices)) { index, row in
            let cells = try native.children(row)
            guard cells.count == 1, let first = try native.children(cells[0]).first else {
                throw AlchemyNative.Failure.unavailable("analysis_cell")
            }
            guard let name: String = AXHelpers.getAttribute(first, kAXValueAttribute, runtime: ax),
                  let change = changes.first(where: { $0.label == name }) else { return }
            guard matches[name] == nil else { throw AlchemyNative.Failure.unavailable("analysis_duplicate") }
            _ = try checked(row, change)
            matches[name] = index
        }
        guard matches.count == changes.count else { throw AlchemyNative.Failure.unavailable("analysis_control_missing") }
        for change in changes {
            try Task.checkCancellation()
            guard let index = matches[change.label],
                  let page: [AXUIElement] = AXHelpers.getAttribute(retained, kAXVisibleRowsAttribute, runtime: ax),
                  !page.isEmpty else { throw AlchemyNative.Failure.unavailable("analysis_viewport") }
            let span = Double(max(1, rows.count - page.count))
            if !page.dropFirst().dropLast().contains(where: { CFEqual($0, rows[index]) }) {
                try await position(min(1, max(0, (Double(index) - Double(page.count - 1) / 2) / span)), revealing: rows[index], using: context)
            }
            guard CFEqual(try table().0, retained),
                  let visible: [AXUIElement] = AXHelpers.getAttribute(retained, kAXVisibleRowsAttribute, runtime: ax),
                  visible.contains(where: { CFEqual($0, rows[index]) }) else {
                throw AlchemyNative.Failure.unavailable("analysis_visibility")
            }
            let slider = try checked(rows[index], change)
            guard native.holdsTarget(), try native.presetName() == "Manual",
                  OperationTraceContext.claimDeadlineEffect("alchemy_analysis_slider", rejectTaskCancellationWithoutContext: true)
            else { throw AlchemyNative.Failure.unavailable("analysis_slider_context") }
            native.submitted = true
            _ = AXHelpers.setAttribute(slider, kAXValueAttribute, NSNumber(value: change.target), runtime: ax)
            try await Task.sleep(for: .milliseconds(300))
            guard native.holdsTarget(), CFEqual(try table().0, retained),
                  CFEqual(try visibleRows(retained, count: rows.count, indices: [index])[index], rows[index]),
                  let live = try match(rows[index], name: change.label, role: kAXSliderRole), CFEqual(live, slider),
                  (AXHelpers.getAttribute(live, kAXValueAttribute, runtime: ax) as NSNumber?)?.doubleValue == Double(change.target)
            else { throw AlchemyNative.Failure.unavailable("analysis_slider_readback") }
        }
    }
}
