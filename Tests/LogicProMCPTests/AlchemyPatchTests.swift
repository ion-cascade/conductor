import Foundation
import Testing
@testable import LogicProMCP

/// A synthetic, deliberately sparse document. Repeated unknown keys, labels
/// before the nine XY banks, and nested routes make accidental flattening visible.
struct AlchemyPatchTests {
    @Test func editorTabsRequireKnownNativeModeAndGraphicalView() throws {
        for zoom in AlchemyNative.editorZoomTitles + ["Controls"] {
            let layout = try #require(AlchemyNative.EditorLayout(
                title: zoom, origin: .zero, size: CGSize(width: 1154, height: 884)))
            for (code, tab) in [("0", "browse"), ("1", "simple"), ("2", "advanced")] {
                let actual = layout.report(guiMode: code)["tab"] as? String
                #expect(actual == (zoom == "Controls" ? nil : tab))
            }
            for code: String? in [nil, "", "02", "2.0", "-1", "3", "advanced"] {
                #expect(layout.report(guiMode: code)["tab"] == nil)
            }
        }
    }

    @Test func wrapperLayoutRequiresMeasuredGeometryAndNativeZoom() throws {
        let origin = CGPoint(x: -1400, y: 35)
        let size = CGSize(width: 866, height: 688)
        for title in AlchemyNative.editorZoomTitles {
            let layout = try #require(AlchemyNative.EditorLayout(title: title, origin: origin, size: size))
            #expect(layout.report["zoom_percent"] as? Int == Int(title.dropLast()))
            #expect(layout.report["x"] as? Double == -1400)
            #expect(layout != AlchemyNative.EditorLayout(title: title, origin: .zero, size: size))
        }
        let controls = try #require(AlchemyNative.EditorLayout(title: "Controls", origin: origin, size: size))
        #expect(controls.report["zoom_percent"] == nil)
        #expect(controls.report["view"] as? String == "controls")
        #expect(AlchemyNative.EditorLayout(title: "Advanced", origin: origin, size: size) == nil)
        #expect(AlchemyNative.EditorLayout(title: "100%", origin: origin, size: .zero) == nil)
        #expect(AlchemyNative.EditorLayout(title: "100%", origin: CGPoint(x: CGFloat.nan, y: 0), size: size) == nil)
    }

    @Test func controlsViewportMustBeBoundedAndContiguous() throws {
        let rows = Array(0..<1114)
        func range(_ page: [Int]) throws -> Range<Int> {
            try AlchemyNative.viewportRange(rows, page, equal: ==)
        }
        #expect(try range([80, 81, 82]) == 80..<83)
        #expect(try range([1113]) == 1113..<1114)
        for page in [[], [1, 3], [2, 2], [1113, 1114], [-1], Array(0..<65)] {
            #expect(throws: Error.self) { try range(page) }
        }
    }

    private typealias Patch = AlchemyPatch

    @Test func globalBendsRequireUnambiguousSignedRanges() throws {
        let rows = ["PerSrcVc = 0", "PbDownLk = 0", "PbUp = 2", "PbDown = -2"]
        func patch(_ values: [String]) throws -> Patch {
            let text = example().replacingOccurrences(of: "<master>", with: (["<master>"] + values).joined(separator: "\r\n"))
            return try Patch(data: Data(text.utf8))
        }
        let up = "master.pitch_bend_up", down = "master.pitch_bend_down"
        var edited = try patch(rows)
        for n in [24, 12, 6, 5, 3, 1, 2] {
            try edited.apply(changes: [up: n, down: -n])
            let parsed = try Patch(data: edited.data)
            #expect(parsed.fields[up]?.decoded as? Int == n)
            #expect(parsed.fields[down]?.decoded as? Int == -n)
        }
        let original = edited.data
        for bad in [0, 2.5, 4, 25, -5] {
            #expect(throws: Patch.Failure.self) { try edited.apply(changes: [up: bad]) }
            #expect(throws: Patch.Failure.self) { try edited.apply(changes: [down: -bad]) }
            #expect(edited.data == original)
        }
        for i in rows.indices {
            var changed = rows
            changed[i] = ["PerSrcVc = 1", "PbDownLk = 2", "PbUp = 25", "PbDown = -25"][i]
            for values in [changed, rows + [rows[i]], rows.filter { $0 != rows[i] }] {
                let unavailable = try patch(values)
                #expect(unavailable.fields[up] == nil)
                #expect(unavailable.fields[down] == nil)
            }
        }
    }

    @Test func voiceBanksUseFinalModeAndKeepDormantRanges() throws {
        var rows = ["<master>", "PerSrcVc = 0", "PbDownLk = 0", "PbUp = 2", "PbDown = -2"]
        for n in 1...4 {
            rows += ["S\(n)PbDLk = 0", "S\(n)PbUp = 2", "S\(n)PbDown = -2"]
        }
        let mode = "master.per_source_voices"
        let global = "master.pitch_bend_up"
        let a = "source.a.pitch_bend_up", b = "source.b.pitch_bend_down"
        func parseBank(_ values: [String]) throws -> Patch {
            try parse(example().replacingOccurrences(of: "<master>", with: values.joined(separator: "\r\n")))
        }
        var patch = try parseBank(rows)
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: [a: 5]) }
        try patch.apply(changes: [mode: true, a: 5])
        let before = patch.data
        for edit: [String: Any] in [[global: 5], [b: -5], [mode: false, a: 12],
                                    ["source.a.pitch_bend_linked": true], [mode: 0]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: edit) }
            #expect(patch.data == before)
        }
        try patch.apply(changes: ["source.b.enabled": true, b: -12, "source.a.pitch_bend_linked": true,
                                  "source.a.pitch_bend_down": -5])
        #expect(patch.lines.contains("S1PbDLk = 1"))
        #expect(patch.lines.contains("S2PbDown = -12"))
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: [a: 12]) }
        try patch.apply(changes: [mode: false, global: 12])
        #expect(patch.fields[a]?.decoded as? Int == 5)
        #expect(patch.fields[b]?.decoded as? Int == -12)
        let linked = "master.pitch_bend_linked"
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: [linked: true]) }
        try patch.apply(changes: [linked: true, "master.pitch_bend_down": -12])
        #expect(patch.lines.contains("PbDownLk = 1"))
        var edits: [String: Any] = [mode: true]
        let ranges = [(1, -3), (6, -24), (24, -6), (3, -1)]
        for (i, name) in ["a", "b", "c", "d"].enumerated() {
            let prefix = "source.\(name)."
            edits[prefix + "enabled"] = true
            edits[prefix + "pitch_bend_linked"] = false
            edits[prefix + "pitch_bend_up"] = ranges[i].0
            edits[prefix + "pitch_bend_down"] = ranges[i].1
        }
        try patch.apply(changes: edits)
        let reopened = try Patch(data: patch.data)
        for (i, pair) in ranges.enumerated() {
            #expect(reopened.lines.contains("S\(i + 1)PbUp = \(pair.0)"))
            #expect(reopened.lines.contains("S\(i + 1)PbDown = \(pair.1)"))
            #expect(reopened.lines.contains("S\(i + 1)PbDLk = 0"))
        }
        #expect(reopened.fields[linked]?.decoded as? Bool == true)
        var incomplete = Array(rows.dropLast())
        incomplete[1] = "PerSrcVc = 1"
        incomplete.append("NmVoices = 8")
        var dormant = try parseBank(incomplete)
        #expect(throws: Patch.Failure.self) { try dormant.apply(changes: ["master.voices": 4]) }
        for sparse in [Array(rows.dropLast()), rows + ["S3PbUp = 2"]] {
            let partial = try parseBank(sparse)
            #expect(partial.fields[mode] == nil)
            #expect(partial.fields[a] == nil)
            #expect(partial.fields[global] != nil)
        }
    }

    @Test func globalPolyphonyPreservesLowerCountsAndRejectsAmbiguousRows() throws {
        let rows = ["NmViPho3 = 2", "NmViPho4 = 3", "NmViPad1 = 3", "NmViPad2 = 8"]
        func fixture(_ values: [String]) throws -> Patch {
            let text = (["<master>", "NmVoices = 8"] + values).joined(separator: "\r\n")
            return try parse(example().replacingOccurrences(of: "<master>", with: text))
        }
        var patch = try fixture(rows)
        try patch.apply(changes: ["master.voices": 3])
        #expect(patch.lines.filter { $0.hasPrefix("NmVi") } == Array(rows.prefix(3)) + ["NmViPad2 = 3"])
        try patch.apply(changes: ["master.voices": 1])
        let lowered = patch.lines.filter { $0.hasPrefix("NmVi") }
        #expect(lowered == ["NmViPho3 = 1", "NmViPho4 = 1", "NmViPad1 = 1", "NmViPad2 = 1"])
        try patch.apply(changes: ["master.voices": 32])
        #expect(patch.lines.filter { $0.hasPrefix("NmVi") } == lowered)
        for malformed in [rows + [rows[0]], Array(rows.dropLast()), Array(rows.dropLast()) + ["NmViPad2 = x"]] {
            var bad = try fixture(malformed)
            let before = bad.data
            #expect(throws: Patch.Failure.self) { try bad.apply(changes: ["master.voices": 2]) }
            #expect(bad.data == before)
        }
    }

    @Test func voiceSettingsFollowModeWithoutChangingUnisonOrOtherSources() throws {
        var rows = ["<master>", "PerSrcVc = 0", "PbDownLk = 0", "PbUp = 2", "PbDown = -2",
                    "Priority = 0", "NmVoices = 8", "PortMode = 0", "PlayMode = 0", "Porto = 0.0000"]
        for i in 1...4 {
            let k = "S\(i)"
            rows += [k + "PbDLk = 0", k + "PbUp = 2", k + "PbDown = -2", k + "Priori = 0",
                     k + "NmVoc = 8", k + "PortMd = 0", k + "PlayMd = 0", k + "Porta = 0.0000"]
        }
        var patch = try parse(example().replacingOccurrences(of: "<master>", with: rows.joined(separator: "\r\n")))
        let mode = "master.per_source_voices"
        let controls: [String: Any] = ["voices": 1, "priority": 1, "play_mode": 2,
                                       "portamento_mode": 1, "portamento": 0.3225]
        for (name, value) in controls {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["source.a." + name: value]) }
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: [mode: true, "master." + name: value]) }
        }
        var edit: [String: Any] = [mode: true, "source.d.enabled": true]
        for (name, value) in controls { edit["source.d." + name] = value }
        try patch.apply(changes: ["source.a.oscillator.voices": 0.25])
        let original = patch.data
        edit["source.d.voices"] = 33
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: edit) }
        #expect(patch.data == original)
        edit["source.d.voices"] = 1
        try patch.apply(changes: edit)
        let read = try Patch(data: patch.data)
        for row in ["S4NmVoc = 1", "S4Priori = 1", "S4PlayMd = 2", "S4PortMd = 1", "S4Porta = 0.3225",
                    "S3NmVoc = 8", "NmVoices = 8", "Priority = 0"] {
            #expect(read.lines.contains(row))
        }
        #expect(read.fields["source.a.oscillator.voices"]?.decoded as? Double == 0.25)
        try patch.apply(changes: ["source.a.oscillator.voices": 0.75])
        #expect(patch.fields["source.d.voices"]?.decoded as? Int == 1)
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["source.b.voices": 2]) }
        try patch.apply(changes: [mode: false, "master.priority": 3, "master.voices": 32])
        #expect(patch.fields["master.voices"]?.decoded as? Int == 32)
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["master.priority": 4]) }
        #expect(patch.fields["source.d.priority"]?.decoded as? Int == 1)
    }

    @Test func combinedPredecessorKeepsPeersAndRejectsAmbiguousFields() throws {
        var rows = example().components(separatedBy: "\r\n")
        let file = try #require(rows.firstIndex(of: "SFile = "))
        let zone = try #require(rows.firstIndex(of: "ZnFile = "))
        rows[zone] = "ZnFile = /tmp/sound.aaz"
        rows.insert(contentsOf: ["ZnKey = 60", "ZnTunFin = 0.502", "ZnLoopMd = 0",
                                 "ZnWarpMk = 4 1", "warp", "ZnSlceMk = 4 1", "slice"], at: zone + 1)
        rows[file] = "SFile = /tmp/test.wav"
        rows.insert(contentsOf: ["SAdEfT1 = 1", "SSpMode = 1", "SAdEP1 = 0.5000",
                                 "SAdEP2 = 0.5000", "SFmtAOn = 1", "GpName = Group 1"], at: file)
        let original = try parse(rows.joined(separator: "\r\n"))
        let prior = try original.combinedPredecessor(source: "a")
        #expect(prior.samplePaths.isEmpty)
        for source in ["b", "c", "d", "e"] {
            #expect(throws: Patch.Failure.self) { _ = try original.combinedPredecessor(source: source) }
        }
        #expect(!prior.isInitialized)
        #expect(prior.lines.contains("Unknown = right"))
        #expect(prior.lines.contains("SAmp = 0.4100"))
        #expect(prior.lines.contains("ZnTunFin = 0.500"))
        rows.insert("GpName = Group 2", at: file)
        #expect(throws: Patch.Failure.self) {
            _ = try parse(rows.joined(separator: "\r\n")).combinedPredecessor(source: "a")
        }
    }

    @MainActor @Test func controlsRevealUsesCurrentScreenCoordinates() {
        let area = CGRect(x: 944, y: 436, width: 466, height: 752)
        let table = CGRect(x: 943, y: -2455, width: 500, height: 23919)
        func strip(_ value: Double) -> CGRect? {
            AlchemyNative.CombinedControls.revealStrip(view: area, table: table, fraction: value)
        }
        #expect(strip(0) == CGRect(x: 1177, y: -2455, width: 1, height: 752))
        #expect(strip(1)?.maxY == table.maxY)
        #expect(strip(0.5)?.midY == table.midY)
        for invalid in [-1.0, 1.1, .nan, .infinity] { #expect(strip(invalid) == nil) }
        #expect(AlchemyNative.CombinedControls.revealStrip(view: area, table: area, fraction: 0) == nil)
        #expect(AlchemyNative.CombinedControls.revealStrip(view: area, table: table.offsetBy(dx: 600, dy: 0), fraction: 0) == nil)
        #expect(AlchemyNative.analysisSourceRows(0..<1114) == 0..<320)
        #expect(AlchemyNative.analysisSourceRows(0..<110) == 0..<110)
    }

    @MainActor @Test func unacknowledgedScrollRequiresIndependentPositionAndValue() {
        let area = CGRect(x: 100, y: 200, width: 420, height: 720)
        let table = CGRect(x: 99, y: 199, width: 450, height: 20720)
        let reached = table.offsetBy(dx: 0, dy: -10000)
        func matches(_ frame: CGRect, _ value: Double) -> Bool {
            AlchemyNative.CombinedControls.observedReveal(view: area, original: table, current: frame,
                                                         requested: 0.5, observed: value)
        }
        #expect(matches(reached, 0.5))
        #expect(!matches(table, 0.5))
        #expect(!matches(reached, 0.51))
        #expect(!matches(reached, .nan))
        #expect(!matches(reached.offsetBy(dx: 1, dy: 0), 0.5))
        #expect(!matches(reached.offsetBy(dx: 0, dy: 5), 0.5))
        #expect(!matches(reached.insetBy(dx: 0, dy: 1), 0.5))
    }

    @MainActor @Test func controlsScrollPagesIncludeTheNextUnreadRow() {
        for total in [1, 42, 320, 846, 1055, 2048] {
            for page in [1, 4, 18, 42] where page <= total {
                for next in 0..<total {
                    let position = AlchemyNative.CombinedControls.scrollPosition(next: next, count: page, total: total)
                    let first = Int((position * Double(total - page)).rounded())
                    #expect((first..<(first + page)).contains(next))
                }
            }
        }
    }

    @MainActor @Test func importModeAndFormantRequireSeparateUniqueRows() throws {
        typealias Controls = AlchemyNative.CombinedControls
        let observed = try Controls.importRows(mode: [301], formant: [302])
        #expect(observed.mode == 301 && observed.formant == 302)
        for (mode, formant) in [([1], [1]), ([], [2]), ([1], []), ([1, 2], [3]), ([1], [2, 3])] {
            #expect(throws: AlchemyNative.Failure.self) {
                try Controls.importRows(mode: mode, formant: formant)
            }
        }
    }

    @MainActor @Test func importModeConfirmsDelayedUpdatesWithoutRepeatingTheSelection() async throws {
        typealias Controls = AlchemyNative.CombinedControls
        for values: [String?] in [["Additive"], ["Spectral", "Additive"], [nil, "Spectral", "Additive"]] {
            var pending = values
            try await Controls.confirmMode(from: "Spectral", to: "Additive", pause: { _ in }) {
                try #require(!pending.isEmpty)
                return pending.removeFirst()
            }
            #expect(pending.isEmpty)
        }
    }

    @MainActor @Test func importModeRejectsStallsUnexpectedChoicesAndLostTargets() async {
        typealias Controls = AlchemyNative.CombinedControls
        for scenario in ["stall", "other", "lost"] {
            var reads = 0
            do {
                try await Controls.confirmMode(from: "Additive", to: "Spectral", pause: { _ in }) {
                    reads += 1
                    if scenario == "lost" { throw AlchemyNative.Failure.unavailable("combined_view") }
                    return scenario == "other" ? "Sampler" : "Additive"
                }
                Issue.record("Unverified import mode accepted")
            } catch AlchemyNative.Failure.unavailable(let reason) {
                #expect(reason == (scenario == "lost" ? "combined_view" : "combined_mode_unverified"))
            } catch { Issue.record(error) }
            #expect(reads == (scenario == "stall" ? 3 : 1))
        }
    }

    @MainActor @Test func analysisControlsUseTheirNativeTableSections() {
        let rows = 0..<735
        #expect(AlchemyNative.analysisRows(rows, label: "Import Mode Formant:").contains(663))
        #expect(AlchemyNative.analysisRows(rows, label: "Import Mode:").contains(662))
        #expect(AlchemyNative.analysisRows(rows, label: "Source D File:").contains(680))
        #expect(AlchemyNative.analysisRows(rows, label: "VA Phase A:").contains(133))
        #expect(AlchemyNative.analysisRows(rows, label: "Source On B:").contains(150))
        #expect(AlchemyNative.analysisRows(rows, label: "Formant Synth On B:").contains(207))
    }

    @Test func additiveLevelUsesOnlyTheActiveImportedSource() throws {
        for (ordinal, source) in Patch.sourceIDs.enumerated() {
            var rows = example().components(separatedBy: "\r\n")
            let owner = rows.indices.filter { rows[$0] == "<source>" }[ordinal]
            let zone = rows.indices.filter { rows[$0] == "<zone>" }[ordinal]
            let replacements = ["SFile = ": "SFile = /tmp/sample.wav", "SOn = 0": "SOn = 1",
                                "SAdOn = 0": "SAdOn = 1", "SAdMode = 0": "SAdMode = 1"]
            for i in owner...zone { rows[i] = replacements[rows[i]] ?? rows[i] }
            rows[zone + 1] = "ZnFile = /tmp/sample.aaz"
            let before = try parse(rows.joined(separator: "\r\n"))
            let id = "source.\(source).additive.level"
            let count = "source.\(source).additive.partials"
            let variation = "source.\(source).additive.pitch_variation"
            #expect(Set(before.analysisControls.keys) == [id, count, variation])
            #expect(before.canEditLayerA(["source.a.enabled": false]) == (source != "a"))
            #expect(before.canEditLayerA(["source.a.enabled": true]) == (source != "a"))
            #expect(!before.canEditLayerA(["source.a.enabled": false, id: 0.5143]))
            #expect(!before.canEditLayerA(["source.a.oscillator.phase": 1.0]))
            var after = before
            try after.apply(changes: [id: 0.5143])
            let moves = try before.analysisSliders(to: after, keys: [id])
            #expect(moves == [.init(label: "Additive Volume \(source.uppercased()):", prior: 4050, target: 5143)])
            try after.apply(changes: [count: 0.5760, variation: 0.1469])
            let group = try before.analysisSliders(to: after, keys: [count, variation])
            #expect(group == [
                .init(label: "Additive Num Partials \(source.uppercased()):", prior: 4050, target: 5760),
                .init(label: "Additive Pitch Var \(source.uppercased()):", prior: 4050, target: 1469),
            ])
            for flag in ["SOn = 1", "SAdOn = 1", "SAdMode = 1", "SGrOn = 0"] {
                var inactive = rows
                let index = try #require((owner...zone).first { rows[$0] == flag })
                inactive[index] = String(flag.dropLast()) + (flag.hasSuffix("1") ? "0" : "1")
                let excluded = try parse(inactive.joined(separator: "\r\n"))
                #expect(excluded.analysisControls[id] == nil)
                #expect(!excluded.canEditLayerA(["source.a.enabled": false]))
            }
        }
    }

    @Test func liveLayerEditsRequireAnIndependentActiveAnalysis() throws {
        let change = ["source.a.enabled": false]
        for (ordinal, source) in Patch.sourceIDs.enumerated() {
            var rows = example().components(separatedBy: "\r\n")
            let owners = rows.indices.filter { rows[$0] == "<source>" }
            let zones = rows.indices.filter { rows[$0] == "<zone>" }
            for i in owners[ordinal]...zones[ordinal] {
                if rows[i] == "SFile = " { rows[i] = "SFile = /tmp/sample.wav" }
                if rows[i].hasPrefix("SOn = ") { rows[i] = "SOn = 1" }
                if rows[i] == "SAdOn = 0" { rows[i] = "SAdOn = 1" }
                if rows[i] == "SSpOn = 0" { rows[i] = "SSpOn = 1" }
            }
            rows[zones[ordinal] + 1] = "ZnFile = /tmp/sample.aaz"
            var patch = try parse(rows.joined(separator: "\r\n"))
            #expect(patch.combinedSource == source)
            #expect(patch.canEditLayerA(change) == (source != "a"))
            #expect(!patch.canEditLayerA(["source.a.enabled": false, "master.pan": 0.3]))
            #expect(!patch.canEditLayerA(["source.d.enabled": false]))
            var spectral = try parse(rows.joined(separator: "\r\n")
                .replacingOccurrences(of: "SSpOn = 1", with: "SSpOn = 1\r\nSSpVol = 0.7943\r\nSFmtAOn = 1\r\nSFmtASh = 0.5000\r\nSFmtSOn = 0\r\nSFmtSSh = 0.5000"))
            if source != "a" { try spectral.apply(changes: ["source.a.oscillator.phase": 1.0]) }
            let imported = spectral
            let volume = "source.\(source).spectral.level", shift = "source.\(source).formant.analysis.shift"
            #expect(Set(spectral.analysisControls.keys) == [volume, shift])
            try spectral.apply(changes: [volume: 0.6315, shift: 0.4823])
            let moves = try imported.analysisSliders(to: spectral, keys: [volume, shift])
            #expect(moves.map(\.prior) == [5000, 7943])
            #expect(moves.map(\.target) == [4823, 6315])
            #expect(moves.allSatisfy { $0.label.hasSuffix(" \(source.uppercased()):") })
            #expect(throws: Patch.Failure.self) {
                _ = try imported.analysisSliders(to: spectral, keys: ["master.pan"])
            }
            let plan = try spectral.combinedLayers(source: source)
            #expect(plan.imported.snapshot == imported.snapshot)
            #expect(plan.steps.map(\.action) == [.sliders(moves)])
            #expect(plan.steps.last?.snapshot == spectral.snapshot)
            let toggle = "source.\(source).formant.synthesis.enabled"
            let wrong = source == "a" ? "b" : "a"
            #expect(spectral.synthesisSwitch([toggle: true]) == source)
            #expect(spectral.synthesisSwitch(["source.\(wrong).formant.synthesis.enabled": true]) == nil)
            #expect(spectral.synthesisSwitch([toggle: true, volume: 0.7]) == nil)
            try spectral.apply(changes: [toggle: true])
            let preset = try spectral.combinedLayers(source: source)
            #expect(preset.imported.snapshot == imported.snapshot)
            #expect(preset.steps.map(\.action) == [.synthesis(source), .sliders(moves)])
            #expect(preset.steps.last?.snapshot == spectral.snapshot)
            let synthShift = "source.\(source).formant.synthesis.shift"
            #expect(imported.analysisControls[synthShift] == nil)
            try spectral.apply(changes: [synthShift: 0.4217])
            let shifted = try spectral.combinedLayers(source: source)
            #expect(shifted.imported.snapshot == imported.snapshot)
            #expect(shifted.steps.first?.action == .synthesis(source))
            #expect(shifted.steps.last?.snapshot == spectral.snapshot)
            if source != "a" {
                try spectral.apply(changes: ["source.a.enabled": false])
                let isolated = try spectral.combinedLayers(source: source)
                #expect(isolated.imported.snapshot == imported.snapshot)
                #expect(isolated.steps.map(\.action).prefix(2) == [.disable("a"), .synthesis(source)])
                #expect(isolated.steps.last?.snapshot == spectral.snapshot)
            }
            let phase = ["source.a.oscillator.phase": 0.0]
            #expect(patch.canEditLayerA(phase) == (source != "a"))
            #expect(!patch.canEditLayerA(["source.a.oscillator.phase": 0.0, "source.a.enabled": true]))
            #expect(!patch.canEditLayerA(["source.b.oscillator.phase": 0.0]))
            for invalid: Any in [true, -0.01, 1.01, 0.00001] as [Any] {
                #expect(throws: Patch.Failure.self) {
                    try patch.apply(changes: ["source.a.oscillator.phase": invalid])
                }
            }
            if source != "a" {
                var base = patch
                try base.apply(changes: ["source.a.oscillator.phase": 1.0])
                #expect(try base.combinedLayers(source: source).steps.isEmpty)
                var edited = base
                try edited.apply(changes: ["source.a.oscillator.phase": 0.3421])
                let phaseSnapshot = edited.snapshot
                try edited.apply(changes: ["source.a.enabled": false])
                let recipe = try edited.combinedLayers(source: source)
                #expect(recipe.imported.snapshot == base.snapshot)
                #expect(recipe.steps.map(\.action) == [.phase(3421), .disable("a")])
                #expect(recipe.steps.map(\.snapshot) == [phaseSnapshot, edited.snapshot])
                #expect(throws: Patch.Failure.self) { _ = try edited.combinedLayers(source: "a") }
                try edited.apply(changes: ["master.pan": 0.237])
                #expect(try edited.combinedLayers(source: source).imported.snapshot != base.snapshot)
            }
            var inactive = patch
            try inactive.apply(changes: ["source.a.enabled": false])
            #expect(!inactive.canEditLayerA(phase))
            try patch.apply(changes: ["source.a.oscillator.enabled": false])
            #expect(!patch.canEditLayerA(phase))
            try patch.apply(changes: ["source.\(source).enabled": false])
            #expect(!patch.canEditLayerA(change))
        }
    }

    @Test func followerRequiresARealBankAndAnUnambiguousRoute() throws {
        let row = "0.00000000\t0.50000000\t1.00000000\t"
        let map = ["<modmap>", "MmpMap = 3 2", row, row, row, ""].joined(separator: "\r\n")
        let text = example().replacingOccurrences(of: "<lfo>", with: "MmpNum = 1\r\n<lfo>") + map
        var patch = try parse(text)
        let route: [String: Any] = ["action": "add", "source": "envelope_follower.1",
                                    "destination": "master.amplitude", "depth": 0.48]
        let changes: [String: Any] = ["routes": [route], "envelope_follower.1.gain": 0.5555,
                                       "envelope_follower.1.attack": 0.358, "envelope_follower.1.release": 0.4625]
        try patch.apply(changes: changes)
        for line in ["EfNum = 1", "  Type = 7", "  Id = 0", "EfGain = 0.5555",
                     "EfAttck = 0.3580", "EfRelse = 0.4625"] {
            #expect(patch.lines.contains(line))
        }
        let snapshot = patch.snapshot
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: changes) }
        #expect(patch.snapshot == snapshot)
        try patch.apply(changes: ["envelope_follower.1.gain": 0.625])
        #expect(patch.lines.contains("EfGain = 0.6250"))
        for source in [example(), text.replacingOccurrences(of: "MmpNum = 1", with: "EfNum = 1\r\nMmpNum = 1")] {
            var invalid = try parse(source)
            let original = invalid.snapshot
            #expect(throws: Patch.Failure.self) { try invalid.apply(changes: changes) }
            #expect(invalid.snapshot == original)
        }
    }

    @Test func numberedFollowersGrowAtomicallyAndStayIsolated() throws {
        let row = "0.00000000\t0.50000000\t1.00000000\t"
        let map = ["<modmap>", "MmpMap = 3 2", row, row, row, ""].joined(separator: "\r\n")
        let text = example().replacingOccurrences(of: "<lfo>", with: "MmpNum = 1\r\n<lfo>") + map
        var patch = try parse(text)
        func route(_ id: Int) -> [String: Any] {
            let targets = ["master.amplitude", "master.pan", "master.tune_fine", "source.a.pan"]
            return ["action": "add", "source": "envelope_follower.\(id)",
                    "destination": targets[min(3, (id - 1) / 4)], "depth": 0.48]
        }
        for ids in [[2], [1, 3], [0], [17], [1, 1]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": ids.map(route)]) }
            #expect(patch.data == Data(text.utf8))
        }
        try patch.apply(changes: ["routes": [route(1)], "envelope_follower.1.attack": 0.3201])
        try patch.apply(changes: ["routes": (2...16).reversed().map(route), "envelope_follower.16.attack": 0.8017])
        #expect(patch.lines.contains("EfNum = 16"))
        for index in 0...8 {
            try patch.apply(changes: ["envelope_follower.16.input": index])
            #expect(patch.fields["envelope_follower.16.input"]?.decoded as? Int == index)
            #expect(patch.fields["envelope_follower.15.input"]?.decoded as? Int == 7)
        }
        for invalid in [-1, 9, 16] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["envelope_follower.16.input": invalid]) }
        }
        #expect(patch.availableSources["envelope_follower.16"]?.index == 15)
        #expect(patch.fields["envelope_follower.1.attack"]?.text == "0.3201")
        #expect(patch.fields["envelope_follower.15.attack"]?.text == "0.2951")
        #expect(patch.fields["envelope_follower.16.attack"]?.text == "0.8017")
        let prior = patch.snapshot
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [route(17)]]) }
        #expect(patch.snapshot == prior)
    }

    @Test func extensionControlsBindTheirOwnSourceAndRespectEngineState() throws {
        let extensionRows = ["<extensions>", "A-NsTun = 0.5000", "B-NsTun = 0.5000",
                             "A-VAWideUnison = 1", "MorAutoGain = 0", "MorTimeAlign = 1",
                             "OutputLimiterOn = 1", "SAArpCycleReset = 1", "S2ArpCycleReset = 1"]
        let text = example().replacingOccurrences(of: "<extensions>", with: extensionRows.joined(separator: "\r\n"))
        var patch = try parse(text)
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["source.a.noise.tune": 0.5625]) }
        try patch.apply(changes: ["source.a.noise.enabled": true, "source.a.noise.tune": 0.5625,
                                  "source.a.oscillator.wide_unison": false, "morph.auto_gain": true,
                                  "morph.time_align": false, "arp.b.cycle_reset": false])
        for line in ["A-NsTun = 0.5625", "B-NsTun = 0.5000", "A-VAWideUnison = 0", "MorAutoGain = 1",
                     "MorTimeAlign = 0", "OutputLimiterOn = 1", "SAArpCycleReset = 1", "S2ArpCycleReset = 0"] {
            #expect(patch.lines.contains(line))
        }
    }

    @Test func partialEffectsRespectSourceSlotAndActivity() throws {
        let rows = ["SAdMode = 0", "SAdE2On = 0", "SAdEfT2 = 0", "SAdEP5 = 0.0000", "SAdEP4 = 0.5000"]
        let text = example().replacingOccurrences(of: rows[0], with: rows.joined(separator: "\r\n"))
        let base = "source.a.additive.effect.2."
        var patch = try Patch(data: Data(text.utf8))
        try patch.apply(changes: ["source.a.additive.enabled": true, base + "type": 10,
                                  base + "enabled": true, base + "parameter.1": 0.45])
        #expect(patch.fields[base + "parameter.1"]?.text == "0.4500")
        #expect(patch.fields["source.a.additive.effect.1.parameter.4"]?.text == "0.5000")
        #expect(patch.fields["source.b.additive.effect.2.parameter.1"]?.text == "0.0000")
        for bad: [String: Any] in [[base + "type": 1], [base + "type": 0],
            [base + "enabled": false, base + "parameter.1": 0.5]] {
            var copy = patch
            #expect(throws: Patch.Failure.self) { try copy.apply(changes: bad) }
        }
    }

    @Test func soundComparisonPreservesTagIdentityAndStrictAuthorization() throws {
        func tagged(_ tags: String) throws -> Patch {
            let text = example().replacingOccurrences(of: "Author = Test", with: "Author = Test\r\nAttribs = " + tags)
            return try Patch(data: Data(text.utf8))
        }
        let plain = try tagged("4017,6001")
        for metadata in ["1,4017,6001,30000,30026", "4017,6001,1"] {
            let revised = try tagged(metadata)
            #expect(plain.snapshot != revised.snapshot)
            #expect(plain.soundFingerprint == revised.soundFingerprint)
        }
        #expect(try plain.soundFingerprint != tagged("4017,6002").soundFingerprint)
        #expect(try plain.soundFingerprint != tagged("4017,6001,30000").soundFingerprint)
    }

    @Test func sequenceRowsKeepWidthAndRefuseInvalidOrPartialValues() throws {
        let rows = ["<seq>", "SeqNStep = 2", "Value = 0.100 0.200 ", "Tie =   0     1     ",
                    "Length =1.000 0.700 ", "Swing = 0.500 0.500 ", ""]
        let header = example().replacingOccurrences(of: "AhdNum = 1", with: "AhdNum = 1\r\nSeqNum = 1")
        var patch = try parse(header + rows.joined(separator: "\r\n") + "<seq>\r\nSeqNStep = 7\r\n")
        let values = "sequencer.1.steps.values", ties = "sequencer.1.steps.ties"
        try patch.apply(changes: [values: [0.5, 0.3], ties: [true, false]])
        #expect(patch.lines.contains("Value = 0.500 0.300 "))
        #expect(patch.lines.contains("Tie =   1     0     "))
        #expect(patch.lines.contains("Length =1.000 0.700 "))
        let snapshot = patch.snapshot
        for bad: [String: Any] in [[values: [0.3]], [values: [0.0, 0.0001]], [ties: [1, 0]],
                                   [values: [0.3, 1.001]], [ties: [false]]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: bad) }
            #expect(patch.snapshot == snapshot)
        }
    }

    @Test func resizeStepsRequiresEveryRowAndPreservesHiddenSequence() throws {
        let rows = ["<seq>", "SeqNStep = 2", "Value = 0.100 0.200 ", "Tie =   0     1     ",
                    "Length =1.000 0.700 ", "Swing = 0.500 0.500 ", ""]
        let header = example().replacingOccurrences(of: "AhdNum = 1", with: "AhdNum = 1\r\nSeqNum = 1")
        var patch = try parse(header + rows.joined(separator: "\r\n") + "<seq>\r\nSeqNStep = 7\r\n")
        let bank = "sequencer.1.steps"
        let original = patch.data
        func resize(_ count: Int) -> [String: Any] {
            ["resize_steps": bank, bank + ".values": Array(repeating: 0.75, count: count),
             bank + ".ties": Array(repeating: false, count: count),
             bank + ".lengths": Array(repeating: 1.0, count: count),
             bank + ".swing": Array(repeating: 0.5, count: count)]
        }
        var invalid = [0, 2, 129].map(resize)
        for key in resize(4).keys { invalid.append(resize(4).filter { $0.key != key }) }
        for (id, value) in [("resize_steps", "sequencer.2.steps"), (bank + ".ties", [false]),
                            ("unknown", 1), (bank + ".values", [1, 1, 1, 2])] as [(String, Any)] {
            var edit = resize(4)
            edit[id] = value
            invalid.append(edit)
        }
        for edit in invalid {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: edit) }
            #expect(patch.data == original)
        }
        for count in [128, 1, 4] {
            try patch.apply(changes: resize(count))
            #expect(patch.lines.contains("SeqNStep = \(count)"))
            #expect(patch.lines.contains("SeqNStep = 7"))
            #expect(patch.fields[bank + ".values"]?.decoded as? [Double] == Array(repeating: 0.75, count: count))
        }
    }

    @Test func installedWaveIDsRoundTripAndNeverAcceptArbitraryPaths() throws {
        for (asset, count) in [(Patch.Asset.oscillator, 99), (.lfo, 72), (.noise, 13), (.formant, 31), (.window, 8)] {
            #expect(Set(asset.identifiers).count == count)
            for name in asset.identifiers {
                let native = try asset.encode(name, id: "asset")
                #expect(asset.decode(native) == name)
                #expect(native.hasPrefix("Alchemy/Libraries/" + asset.rawValue + "/"))
            }
            for invalid in ["../Saw", "/tmp/Sine.raw", "saw\nSOn = 1", "Basic/Sine.raw"] {
                #expect(throws: Patch.Failure.self) { try asset.encode(invalid, id: "asset") }
            }
        }
        var patch = try parse()
        try patch.apply(changes: ["source.a.waveform": "Complex/Harmonic Edge"])
        #expect(patch.fields["source.a.waveform"]?.decoded as? String == "Complex/Harmonic Edge")
    }

    @Test func mapGridIndicesAreIndependentAndAtomic() throws {
        let row = "0.00000000\t0.50000000\t1.00000000\t"
        let map = ["<modmap>", "MmpSnapX = 0", "MmpSnapY = 0", "MmpMode = 1",
                   "MmpMap = 3 2", row, row, row, ""].joined(separator: "\r\n")
        var patch = try parse(example() + map + map)
        let x = "modulation_map.1.snap_x", y = "modulation_map.2.snap_y"
        let original = patch.data
        for (horizontal, vertical) in zip(Patch.mapSnapX, Patch.mapSnapY.reversed()) {
            try patch.apply(changes: [x: horizontal, y: vertical])
            #expect(patch.fields[x]?.decoded as? Int == horizontal)
            #expect(patch.fields[y]?.decoded as? Int == vertical)
            #expect(patch.fields["modulation_map.1.snap_y"]?.text == "0")
            #expect(patch.fields["modulation_map.2.snap_x"]?.text == "0")
            #expect(patch.lines.filter { $0 == row }.count == 6)
        }
        try patch.apply(changes: [x: 0, y: 0])
        #expect(patch.data == original)
        for bad: [String: Any] in [[x: 30, y: 4], [x: 4, y: 7], [x: true], [y: 2.5], [x: -1], [y: 35]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: bad) }
            #expect(patch.data == original)
        }
        #expect(throws: Patch.Failure.self) { try parse(example() + map + "MmpSnapX = 1\r\n") }
    }

    @Test func envelopeLoopEndpointsUseTheirOwnPointCount() throws {
        func envelope(_ points: Int) -> String {
            let row = Array(repeating: "0.50000000", count: points).joined(separator: "\t") + "\t"
            return ["<mseg>", "MsgLoop = 2", "MsgLoopS = 1", "MsgLoopE = 1",
                    "MsegEnv = \(points) 2", row, row, row, ""].joined(separator: "\r\n")
        }
        var patch = try parse(example() + envelope(3) + envelope(5))
        let start = "mseg.1.loop_start", end = "mseg.1.loop_end"
        try patch.apply(changes: [start: 2, end: 2, "mseg.2.loop_end": 4])
        #expect(patch.fields[start]?.text == "2")
        #expect(patch.fields[end]?.text == "2")
        #expect(patch.fields["mseg.2.loop_start"]?.text == "1")
        #expect(patch.fields["mseg.2.loop_end"]?.text == "4")
        let original = patch.data
        for bad: [String: Any] in [[end: 1], [start: 0, end: 3], [start: -1], [start: true], [end: 0.5]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: bad) }
            #expect(patch.data == original)
        }
        for row in ["", "MsgLoopE = 0\r\n", "MsgLoopE = 2\r\nMsgLoopE = 1\r\n"] {
            let malformed = envelope(3).replacingOccurrences(of: "MsgLoopE = 1\r\n", with: row)
            #expect(throws: Patch.Failure.self) { try parse(example() + malformed) }
        }
    }

    @Test func envelopeAndMapKeepTheirOwnPointCountsAndOrder() throws {
        let row = "0.00000000\t0.50000000\t1.00000000\t"
        let rows = ["<mseg>", "MsegEnv = 3 2", row, row, row, "<modmap>", "MmpMap = 3 2", row, row, row, ""]
        var patch = try parse(example() + rows.joined(separator: "\r\n"))
        try patch.apply(changes: ["mseg.1.times": [0, 2.5, 3], "modulation_map.1.levels": [0, 0.2, 0.5]])
        try patch.apply(changes: ["mseg.1.levels": [1.0, 0.45, 0.0], "modulation_map.1.levels": [0.0, 0.78, 1.0]])
        #expect(patch.lines.contains("1.00000000\t0.44999999\t0.00000000\t"))
        #expect(patch.lines.contains("0.00000000\t0.77999997\t1.00000000\t"))
        #expect(patch.fields["mseg.1.times"]?.decoded as? [Double] == [0, 2.5, 3])
        #expect(patch.fields["modulation_map.1.positions"]?.decoded as? [Double] == [0, 0.5, 1])
        let before = patch.snapshot
        for bad: [String: Any] in [["mseg.1.times": [0, 1, 0.1]], ["mseg.1.levels": [0, 1.5, 0.1]],
                                   ["modulation_map.1.positions": [0, 0.2, 0.9]], ["mseg.1.curves": [0.1, 0.2]]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: bad) }
            #expect(patch.snapshot == before)
        }
    }

    @Test func pairedSettingsStayOutsideWritesAndRoutes() throws {
        let original = example().replacingOccurrences(of: "F1Drive = 0.6000", with: "F1Drive = 0.0350 0.0750")
        var patch = try Patch(data: Data(original.utf8))
        let key = "filter.1.drive"
        #expect(patch.readOnlyPairs == [key: [0.035, 0.075]])
        #expect(patch.fields[key] == nil)
        let report = patch.report()
        #expect(report["read_only_pairs"] as? [String: [Double]] == patch.readOnlyPairs)
        #expect((report["route_destinations"] as? [String])?.contains(key) == false)
        #expect(throws: Error.self) { try patch.apply(changes: [key: 0.3]) }
        #expect(patch.data == Data(original.utf8))
        try patch.apply(changes: ["master.pan": 0.4])
        #expect(patch.lines.contains("F1Drive = 0.0350 0.0750"))
        for row in ["0.0350 0.0751", "0.0350 0.0750\n  Type = 1", "0.0350 0.0750 1"] {
            let bad = original.replacingOccurrences(of: "0.0350 0.0750", with: row)
            #expect(throws: Error.self) { _ = try Patch(data: Data(bad.utf8)) }
        }
    }

    func example() -> String {
        var rows = [
            "<alchemypreset>", "Version = 166", "Name = Example", "Product = Alchemy", "Author = Test",
            "<perform>", "_RemixX = 0.025", "_RemixY = 0.410",
        ]
        let padKeys = ["_XyPad1x", "_XyPad1y", "_XyPad2x", "_XyPad2y"]
        rows += padKeys.map { "\($0) = label" }
        let knobs = (1...8).map { "_Contrl\($0)" } + padKeys + ["_EnvAtt", "_EnvDec", "_EnvSust", "_EnvRel", "PerVol"]
        for bank in 0...8 { rows += knobs.map { "\($0) = 0.\(bank)00" } }
        rows += [
            "<filters>", "FSerMix = 0.0200",
            "F1Cut = 0.0100 0.0000 1", "  Type = 2", "  Id = 0", "  ModMap = 1",
            "  Depth = 0.3300 0.0000 1", "    Type = 6", "    Id = 0", "    ModMap = 0",
            "    Depth = 0.6700", "F2Cut = 0.0800",
        ]
        for i in 1...2 {
            rows += ["F\(i)On = 1", "F\(i)Type = 6"]
            rows += ["Res", "Drive", "FxMix"].map { "F\(i)\($0) = 0.6000" }
        }
        rows += ["<master>"] + ["Volume", "Amp", "Pan", "TuneCrs", "TuneFine"].map { "\($0) = 0.3800" }
        rows += [
            "<morph>", "MorAll = 2", "MorLinMd = 2", "MorLock = 0", "MorAllX = 0.1300",
            "MorAllY = 0.6200", "Unknown = left", "Unknown = right",
        ]
        rows += (1...4).map { "S\($0)MorOn = 1" }
        for i in 1...4 {
            rows += [
                "<source>", "SOn = \(i == 1 ? 1 : 0)", "SVAOn = 1", "SNsOn = 0", "SAdOn = 0",
                "SGrOn = 0", "SSpOn = 0", "SKeyTrk = 1", "SStereo = 1", "SAmp = 0.\(i)100",
                "SVAShpe = Alchemy/Libraries/WaveOsc/Basic/Saw.raw", "SGrMode = 0", "SAdMode = 0",
            ]
            rows += [
                "SPan", "STunCrs", "STunFin", "SFilMix", "SPos", "SStrtch", "SVAVol",
                "SVASym", "SVAPhas", "SVAUnis", "SVANOsc", "SVASync", "SNsVol", "SNsHp", "SNsLp",
                "SAdVol", "SAdSym", "SAdPVar", "SAdNOsc", "SAdPtch", "SAdAmp", "SAdPan",
                "SGrVol", "SGrSize", "SGrDens", "SGrRTim", "SGrRPan", "SGrTaps", "SGrSpac", "SSampVl",
            ].map { "\($0) = 0.4050" }
            for filter in 1...3 {
                rows.append("SF\(filter)On = 0")
                rows += ["Cut", "Res", "Drv"].map { "SF\(filter)\($0) = 0.2100" }
            }
            rows += [
                "SFile = ", "ZnNum = 1", "GpNum = 1", "<zone>", "ZnFile = ", "ZnSmpOff = 0",
                "ZnSmpEnd = 0", "ZnLoopS = 1", "ZnLoopE = 2", "Opaque = 2 1", "0.12\t0.98\t",
            ]
        }
        rows += ["<modulators>", "LfoNum = 1", "AhdNum = 1", "<lfo>", "LfoBiPol = 1", "LfoSync = 0"]
        rows += ["LfoRate", "LfoAttck", "LfoDelay", "LfoPhase"].map { "\($0) = 0.2500" }
        rows += ["<ahdsr>", "AhdSync = 0"]
        rows += ["AhdAttck", "AhdHold", "AhdDecay", "AhdSustn", "AhdRelse"].map { "\($0) = 0.9000" }
        rows += ["<extensions>", "Other = retained", ""]
        return rows.joined(separator: "\r\n")
    }

    private func parse(_ text: String? = nil) throws -> Patch {
        try Patch(data: Data((text ?? example()).utf8))
    }

    private func parameters(_ patch: Patch) throws -> [String: Any] {
        let result = patch.report()
        #expect(JSONSerialization.isValidJSONObject(result))
        return try #require(result["parameters"] as? [String: Any])
    }

    @Test func browserSearchRowsSurviveEditsWithoutChangingTheSound() throws {
        let initial = try parse(example())
        for key in ["Browse1", "Browse2", "SrchAttr", "SrchCols", "SrchText"] {
            let row = key + " = Test"
            let text = example().replacingOccurrences(of: "Author = Test", with: "Author = Test\r\n" + row)
            var patch = try parse(text)
            #expect(patch.soundFingerprint == initial.soundFingerprint)
            try patch.apply(changes: ["master.pan": 0.4])
            #expect(patch.lines.contains(row))
            #expect(patch.soundFingerprint != initial.soundFingerprint)
        }
    }

    @Test func onlyReopenedBrowserDefaultIsEquivalent() throws {
        let blank = example().replacingOccurrences(of: "Product = Alchemy", with: "Product = Alchemy\r\nAttribs = ")
        let snapshot = try parse(blank).snapshot
        for value in ["1", "2", "1\r\nAttribs = 1"] {
            let patch = try parse(blank.replacingOccurrences(of: "Attribs = ", with: "Attribs = " + value))
            #expect((snapshot == patch.snapshot) == (value == "1"))
            #expect(patch.lines.contains("Attribs = " + String(value.prefix(1))))
        }
    }

    @Test(arguments: [
        "4007,4013,5100,6000,6004,6008,6013,6017,7000,7001,7004,7013,8003,8014,11001",
        "4009,5047,5049,6002,6008,6010,6012,6015,6020,7000,7001,7010,8008,8009,8011,8014,11001",
    ])
    func delayedFactoryBrowserTagsPreserveSoundIdentity(tags: String) throws {
        let indexed = "1," + tags + ",30000,30026"
        func document(_ value: String) -> String {
            example().replacingOccurrences(of: "Product = Alchemy", with: "Product = Alchemy\r\nAttribs = " + value)
        }
        let first = try parse(document(tags))
        let later = try parse(document(indexed))
        #expect(first.snapshot == later.snapshot)
        #expect(first.data != later.data)
        for other in [tags + ",30000", indexed + ",4", tags + "\r\nAttribs = " + indexed,
                      "1," + tags, String(indexed.dropLast()) + "7"] {
            let unexpected = try parse(document(other))
            #expect(first.snapshot != unexpected.snapshot)
        }
        let changed = try parse(document(indexed).replacingOccurrences(of: "F1Cut = 0.0100", with: "F1Cut = 0.0200"))
        #expect(first.snapshot != changed.snapshot)
    }

    @Test func opaqueRecordsSurviveAndParticipateInIdentity() throws {
        let original = example()
        let patch = try parse(original)
        #expect(patch.data == Data(original.utf8))
        #expect(!patch.isInitialized)
        let copy = original.replacingOccurrences(of: "Name = Example", with: "Name = Saved copy") + "  "
        #expect(try parse(copy).snapshot == patch.snapshot)
        let drift = copy.replacingOccurrences(of: "Unknown = right", with: "Unknown = changed")
        #expect(try parse(drift).snapshot != patch.snapshot)
        let peer = copy.replacingOccurrences(of: "SAmp = 0.4100", with: "SAmp = 0.4300")
        #expect(try parse(peer).snapshot != patch.snapshot)
    }

    @Test func distinctSourceAndEnvelopeEditsTargetOnlyNamedControls() throws {
        var patch = try parse()
        try patch.apply(changes: [
            "source.a.waveform": "square", "source.c.enabled": true, "source.c.level": 0.612,
            "source.d.enabled": true, "source.d.tune_coarse": 0.501,
            "filter.1.cutoff": 0.4, "envelope.1.attack": 0.134, "lfo.1.rate": 0.4,
        ])
        let values = try parameters(patch)
        let units = try #require(patch.report()["units"] as? [String: String])
        let precision = try #require(patch.report()["normalized_decimal_places"] as? [String: Int])
        #expect(units["source.a.waveform"] == "waveform")
        #expect(units["filter.1.cutoff"] == "normalized")
        #expect(precision["filter.1.cutoff"] == 4)
        #expect(precision["performance.macro.1"] == 3)
        #expect(values["source.a.waveform"] as? String == "square")
        #expect(values["source.b.waveform"] as? String == "saw")
        #expect(values["source.a.level"] as? Double == 0.11)
        #expect(values["source.c.level"] as? Double == 0.612)
        #expect(values["source.d.tune_coarse"] as? Double == 0.501)
        #expect(values["filter.1.cutoff"] as? Double == 0.4)
        #expect(values["envelope.1.attack"] as? Double == 0.134)
        #expect(values["lfo.1.rate"] as? Double == 0.4)
        #expect(patch.lines.contains("    Depth = 0.6700"))
        #expect(patch.lines.filter { $0 == "0.12\t0.98\t" }.count == 4)
    }

    @Test func invalidBatchesLeaveEveryByteIntact() throws {
        var patch = try parse()
        let original = patch.data
        let bad: [[String: Any]] = [
            [:], ["filter.1.cutoff": true], ["filter.1.cutoff": -0.01], ["filter.1.cutoff": 1.01],
            ["filter.1.cutoff": "0.5"], ["filter.1.type": true], ["filter.1.type": 0.5],
            ["source.a.enabled": 1], ["source.a.waveform": "foo\r\nSOn = 0"],
            ["filter.1.cutoff": 0.12345], ["performance.macro.5": 0.1234],
            ["filter.1.cutoff": Double.nan], ["filter.1.cutoff": Double.infinity],
            ["master.pan": 0.125, "source.b.level": 0.6], ["source.a.granular.enabled": true],
            ["source.a.additive.partials": 0.5], ["lfo.2.rate": 0.4], ["morph.mode": "unknown"],
        ]
        for changes in bad {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: changes) }
            #expect(patch.data == original)
        }
    }

    @Test func malformedLayoutsAndAmbiguousKeysRefuse() {
        let original = example()
        let substitutions = [
            ("Version = 166", "Version = 101"), ("<source>", "<layer>"),
            ("F2Cut = 0.0800", "F2Cut = 0.0800\r\nF2Cut = 0.0400"),
            ("LfoNum = 1", "LfoNum = 2"), ("_XyPad2y = label", ""),
            ("Depth = 0.3300 0.0000 1", "Depth = 0.3300 0.0000 2"),
            ("Depth = 0.6700", "Depth = NaN"), ("  ModMap = 1", "  Extra = 1"),
        ]
        for (from, to) in substitutions {
            let doc = original.replacingOccurrences(of: from, with: to)
            #expect(throws: Patch.Failure.self) { _ = try parse(doc) }
        }
        #expect(throws: Patch.Failure.self) { _ = try Patch(data: Data([0xff])) }
    }

    @Test func currentMacroAndSnapshotLabelsRemainIndependent() throws {
        var patch = try parse()
        try patch.apply(changes: [
            "performance.macro.1": 0.512,
            "performance.snapshot.2.macro.1": 0.625,
            "performance.snapshot.8.pad.2.y": 0.999,
            "morph.x": 0.24, "morph.y": 0.75,
        ])
        let values = try parameters(patch)
        #expect(patch.lines.filter { $0.hasPrefix("_Contrl1 = ") }.last == "_Contrl1 = 0.512")
        #expect(values["performance.release"] as? Double == 0.8)
        #expect(values["performance.macro.1"] as? Double == 0.512)
        #expect(values["performance.snapshot.1.macro.1"] as? Double == 0.0)
        #expect(values["performance.snapshot.2.macro.1"] as? Double == 0.625)
        #expect(values["performance.snapshot.8.pad.2.y"] as? Double == 0.999)
        #expect(values["performance.snapshot.7.pad.2.y"] as? Double == 0.6)
        #expect(values["morph.x"] as? Double == 0.24)
        #expect(values["morph.y"] as? Double == 0.75)
        #expect(patch.lines.contains("_XyPad2y = label"))
    }

    @Test func zoneLoopModesKeepMarkersAndOtherZonesIntact() throws {
        var rows = example().components(separatedBy: "\r\n")
        let index = try #require(rows.firstIndex(of: "ZnFile = "))
        rows.replaceSubrange(index...index, with: [
            "ZnFile = /tmp/sound.wav", "ZnLoKey = 44", "ZnHiKey = 51",
            "ZnLoVel = 64", "ZnHiVel = 127", "ZnLoopMd = 1", "ZnLoopS = 1", "ZnLoopE = 2",
            "ZnWarpMk = 4 1", "0 1 1.5 2", "0 0 0 0", "ZnSlceMk = 4 1", "0 1 1.5 2", "0 0 0 0"
        ])
        let id = "source.a.zone.1.loop_mode"
        var patch = try parse(rows.joined(separator: "\r\n"))
        #expect(patch.fields["source.b.zone.1.loop_mode"] == nil)
        for mode in [0, 2, 3, 4, 5, 6, 1] {
            try patch.apply(changes: [id: mode])
            rows[index + 5] = "ZnLoopMd = \(mode)"
            #expect(patch.lines == rows)
            #expect(patch.fields[id]?.decoded as? Int == mode)
        }
        for bad: Any in [-1, 7, 128, true, 1.2, "2"] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: [id: bad]) }
            #expect(patch.lines == rows)
        }
    }

    @Test func zoneFadeWidthsUseFinalBoundsAndPreserveOtherZones() throws {
        var lines = example().components(separatedBy: "\r\n")
        let first = try #require(lines.firstIndex(of: "ZnFile = "))
        let values = ["ZnFile = /tmp/zone.wav", "ZnLoKey = 44", "ZnHiKey = 51",
                      "ZnLoVel = 64", "ZnHiVel = 127", "ZnFadeL = 0", "ZnFadeR = 0",
                      "ZnFadeT = 0", "ZnFadeB = 0", "ZnFadMod = 1"]
        lines.replaceSubrange(first...first, with: values)
        var patch = try parse(lines.joined(separator: "\r\n"))
        let id = "source.a.zone.1."
        #expect(patch.fields["source.b.zone.1.fade_left"] == nil)
        try patch.apply(changes: [id + "fade_left": 7, id + "fade_mode": 0])
        #expect(patch.lines.contains("ZnFadeL = 7"))
        #expect(patch.lines.contains("ZnFadMod = 0"))
        let saved = patch.data
        for change: [String: Any] in [[id + "fade_left": 8], [id + "fade_right": -1],
                                     [id + "fade_bottom": 64], [id + "fade_top": 1.5],
                                     [id + "fade_mode": 2], [id + "fade_mode": false],
                                     [id + "high_key": 50], [id + "fade_left": true]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: change) }
            #expect(patch.data == saved)
        }
        try patch.apply(changes: [id + "high_key": 50, id + "fade_left": 0, id + "fade_top": 32])
        #expect(patch.lines.contains("ZnHiKey = 50"))
        #expect(patch.lines.contains("ZnFadeB = 32"))
        #expect(patch.lines.contains("ZnFadeT = 0"))
        try patch.apply(changes: [id + "fade_top": 0, id + "fade_bottom": 16])
        #expect(patch.lines.contains("ZnFadeT = 16"))
        #expect(patch.lines.contains("ZnFadeB = 0"))
    }

    @Test func performanceLabelsAreSeparateFromPositionsAndSnapshots() throws {
        let rows = ["<perform>", "Cont1Lbl = Bright", "Pad1Lbl = Intro", "PAhdLbl4 = Tail",
                    "Lbl1Ato = 1", "Lbl12Ato = 1", "Ctl1Lock = 0", "RelLock = 0", "Xy2yLock = 0"]
        let input = example().replacingOccurrences(of: "<perform>", with: rows.joined(separator: "\r\n"))
        var patch = try parse(input)
        let before = try parameters(patch)
        let edits: [String: Any] = [
            "performance.macro.1.label": "Low & High", "performance.macro.1.automatic_label": false,
            "performance.macro.1.locked": true, "performance.snapshot.1.label": "Verse 1",
            "performance.pad.2.y.label": "LFO 1/4", "performance.pad.2.y.locked": true,
            "performance.pad.2.y.automatic_label": false, "performance.release.label": "Fade",
            "performance.release.locked": true,
        ]
        try patch.apply(changes: edits)
        #expect(patch.lines.contains("Lbl12Ato = 0"))
        #expect(patch.lines.contains("Xy2yLock = 1"))
        #expect(patch.lines.contains("_XyPad2y = LFO 1/4"))
        #expect(patch.lines.contains("Pad1Lbl = Verse 1"))
        let expected = before.merging(edits) { _, value in value }
        let actual = try parameters(patch)
        let same = NSDictionary(dictionary: actual).isEqual(to: expected)
        #expect(same)
        try patch.apply(changes: ["performance.pad.2.y.label": ""])
        #expect(patch.fields["performance.pad.2.y.label"]?.text == "")
        let saved = patch.data
        for value: Any in [false, 7, "", " Name", "Name ", "A\nSOn = 1", "A\rB", "A\tB",
                           "<master>", "a=b", "A\0B", String(repeating: "X", count: 27)] as [Any] {
            #expect(throws: Patch.Failure.self) {
                try patch.apply(changes: ["performance.macro.1.label": value, "performance.release.locked": false])
            }
            #expect(patch.data == saved)
        }
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["performance.pad.2.y.locked": 1]) }
        #expect(throws: Patch.Failure.self) { try parse(input.replacingOccurrences(of: "Ctl1Lock = 0",
                                                                                   with: "Ctl1Lock = 0\r\nCtl1Lock = 1")) }
    }

    @Test func addEditAndRemoveRoutesWithoutRetargetingNestedDepth() throws {
        var patch = try parse()
        let original = patch.data
        let add: [String: Any] = [
            "action": "add", "source": "lfo.1", "destination": "filter.1.cutoff", "depth": 0.75,
        ]
        let set: [String: Any] = [
            "action": "set", "source": "lfo.1", "destination": "filter.1.cutoff", "depth": 0.25,
        ]
        let remove = ["action": "remove", "source": "lfo.1", "destination": "filter.1.cutoff"]
        try patch.apply(changes: ["routes": [add]])
        #expect(patch.lines.contains("F1Cut = 0.0100 0.0000 2"))
        #expect(patch.lines.contains("  Depth = 0.7500"))
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [add]]) }
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [set, set]]) }
        try patch.apply(changes: ["routes": [set]])
        #expect(patch.lines.contains("  Depth = 0.2500"))
        let routes = try #require(patch.report()["routes"] as? [[String: Any]])
        #expect(routes.count == 2)
        #expect(routes.first?["source"] as? String == "envelope.1")
        #expect(routes.first?["mod_map"] as? Int == 1)
        #expect(routes.last?["source"] as? String == "lfo.1")
        #expect(routes.last?["depth"] as? Double == 0.25)
        try patch.apply(changes: ["routes": [remove]])
        #expect(patch.data == original)
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [remove]]) }
        let nested = ["action": "remove", "source": "envelope.1", "destination": "filter.1.cutoff"]
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [nested]]) }
        #expect(patch.data == original)
    }

    @Test func nativeRouteDepthRequiresAnExactExistingBinding() throws {
        let text = example().replacingOccurrences(of: "  Type = 2", with: "  Type = 9")
        var patch = try Patch(data: Data(text.utf8))
        let change: [String: Any] = ["source": "native.9.0", "action": "set",
                                     "destination": "filter.1.cutoff", "depth": 0.37]
        try patch.apply(changes: ["routes": [change]])
        let expected = text.replacingOccurrences(of: "Depth = 0.3300", with: "Depth = 0.3700")
        #expect(patch.data == Data(expected.utf8))
        for (key, value) in [("action", "add"), ("action", "remove"),
                             ("source", "native.9.1"), ("destination", "master.pan")] {
            var bad = change
            bad[key] = value
            if value == "remove" { bad["depth"] = nil }
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [bad]]) }
            #expect(patch.data == Data(expected.utf8))
        }
    }

    @Test func requestedModulatorTotalsPreserveNeighborsAndAcceptEditsAtomically() throws {
        let text = example().replacingOccurrences(of: "AhdNum = 1", with: "AhdNum = 1\r\nSeqNum = 1")
            .replacingOccurrences(of: "<extensions>", with:
                "<seq>\r\nSeqShuff = 0.2300\r\n<seq>\r\nSeqNStep = 7\r\n" +
                ["Value = ", "Tie =   ", "Length =", "Swing = "].map {
                    $0 + String(repeating: $0.hasPrefix("Tie") ? "0     " : "0.500 ", count: 7)
                }.joined(separator: "\r\n") + "\r\n<extensions>")
        var patch = try parse(text)
        let original = patch.data
        #expect(patch.fields["sequencer.2.steps.values"] == nil)
        for count in ["SeqNum = 0", "SeqNum = 2", "SeqNum = 1\r\nSeqNum = 1", ""] {
            var invalid = try parse(text.replacingOccurrences(of: "SeqNum = 1", with: count))
            #expect(!invalid.fields.keys.contains { $0.hasPrefix("sequencer.") })
            #expect(throws: Patch.Failure.self) {
                try invalid.apply(changes: ["insert_modulators": ["sequencer": 3]])
            }
        }
        #expect(throws: Patch.Failure.self) {
            try patch.apply(changes: ["sequencer.2.steps.values": Array(repeating: 0.1, count: 7)])
        }
        for invalid in [0, 1, 17, true, "2", 2.25] as [Any] {
            #expect(throws: Patch.Failure.self) {
                try patch.apply(changes: ["insert_modulators": ["lfo": invalid]])
            }
        }
        #expect(throws: Patch.Failure.self) {
            try patch.apply(changes: ["insert_modulators": ["lfo": 3], "lfo.3.phase": -1])
        }
        #expect(patch.data == original)
        let totals = ["lfo": 16, "envelope": 16, "sequencer": 16]
        try patch.apply(changes: ["insert_modulators": totals, "lfo.16.phase": 0.314,
                                  "envelope.16.release": 0.7, "sequencer.16.sustain": 0.5])
        #expect(patch.fields["lfo.16.phase"]?.text == "0.3140")
        #expect(patch.fields["envelope.16.release"]?.text == "0.7000")
        #expect(patch.fields["sequencer.1.shuffle"]?.text == "0.2300")
        #expect(patch.fields["sequencer.16.steps.values"] != nil)
        #expect(!patch.fields.keys.contains { $0.hasPrefix("sequencer.17.") })
        #expect(patch.lines.filter { $0 == "SeqNStep = 7" }.count == 1)
        #expect(patch.lines.contains("Other = retained"))
        #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["insert_modulators": totals]) }
    }

    @Test func curveAndSequencerRoutesRequireActiveSlotsAndResolveLegacyDepthEdits() throws {
        let row = "0.00000000\t0.50000000\t1.00000000\t"
        let blocks = ["<mseg>", "MsegEnv = 3 2", row, row, row,
                      "<seq>", "SeqNStep = 2", "Value = 0.100 0.200 ", "Tie =   0     1     ",
                      "Length =1.000 0.700 ", "Swing = 0.500 0.500 ", "<seq>", "SeqNStep = 7", ""]
        let text = example().replacingOccurrences(of: "AhdNum = 1",
            with: "AhdNum = 1\r\nMsgNum = 1\r\nSeqNum = 1") + blocks.joined(separator: "\r\n")
        func route(_ name: String, _ action: String = "add") -> [String: Any] {
            ["action": action, "source": name, "destination": "master.pan", "depth": 0.78]
        }
        var patch = try parse(text)
        #expect(patch.availableSources["sequencer.2"] == nil)
        #expect(patch.availableSources["mseg.2"] == nil)
        #expect(try parse(text.replacingOccurrences(of: "MsgNum = 1", with: "MsgNum = 2"))
            .availableSources["mseg.1"] == nil)
        try patch.apply(changes: ["routes": [route("mseg.1"), route("sequencer.1")]])
        #expect(patch.fields["master.pan"]?.routes.map { $0.source.type } == [3, 4])
        let original = patch.data
        let orphan = try parse(patch.lines.joined(separator: patch.newline)
            .replacingOccurrences(of: "MsgNum = 1", with: "MsgNum = 2"))
        let reported = try #require(orphan.report()["routes"] as? [[String: Any]])
        #expect(reported.contains { $0["source"] as? String == "native.3.0" })
        #expect(reported.contains { $0["source"] as? String == "sequencer.1" })
        for name in ["mseg.2", "sequencer.2", "native.4.1"] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [route(name)]]) }
        }
        #expect(throws: Patch.Failure.self) {
            try patch.apply(changes: ["routes": [route("native.4.0", "set"), route("sequencer.1", "set")]])
        }
        #expect(patch.data == original)
        try patch.apply(changes: ["routes": [route("native.4.0", "set"), route("native.3.0", "set")]])
        let removal = ["action": "remove", "source": "sequencer.1", "destination": "master.pan"]
        try patch.apply(changes: ["routes": [removal]])
        #expect(patch.fields["master.pan"]?.routes.map { $0.source.name } == ["mseg.1"])
    }

    @Test func routeRequestsRefuseUnavailableSourcesAndDestinations() throws {
        var patch = try parse()
        let original = patch.data
        for (source, destination) in [
            ("lfo.2", "filter.1.cutoff"), ("macro.9", "master.pan"),
            ("envelope.1", "filter.1.enabled"), ("lfo.1", "lfo.1.rate"),
        ] {
            let change: [String: Any] = [
                "action": "add", "source": source, "destination": destination, "depth": 0.24,
            ]
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: ["routes": [change]]) }
            #expect(patch.data == original)
        }
    }

    @Test func additiveSynthesisKeepsTheOscillatorModeAndOtherSourcesIndependent() throws {
        var patch = try parse()
        try patch.apply(changes: [
            "source.a.additive.enabled": true, "source.a.oscillator.enabled": false,
            "source.a.additive.partials": 0.42, "source.a.additive.symmetry": 0.625,
        ])
        let restored = try Patch(data: patch.data)
        let values = try parameters(restored)
        #expect(values["source.a.additive.enabled"] as? Bool == true)
        #expect(values["source.a.additive.mode"] as? String == "0")
        #expect(values["source.a.oscillator.enabled"] as? Bool == false)
        #expect(values["source.a.additive.partials"] as? Double == 0.42)
        #expect(values["source.b.oscillator.enabled"] as? Bool == true)
        #expect(restored.samplePaths.isEmpty)
    }

    @Test func singleZoneImportAndExplicitRemapAreScopedToOneSource() throws {
        var patch = try parse()
        let input = URL(fileURLWithPath: "/tmp/Test input.wav")
        try patch.importSample(url: input, frames: 96_000, source: "b", mode: "granular")
        try patch.apply(changes: ["source.b.granular.density": 0.217, "source.b.granular.size": 0.347])
        let values = try parameters(patch)
        #expect(values["source.a.granular.enabled"] as? Bool == false)
        #expect(values["source.b.enabled"] as? Bool == true)
        #expect(values["source.b.oscillator.enabled"] as? Bool == false)
        #expect(values["source.b.granular.size"] as? Double == 0.347)
        #expect(patch.samplePaths == [input.path, input.path])
        let old = patch.snapshot
        try patch.remapSamples { _ in "~/Music/copied.caf" }
        #expect(patch.samplePaths == ["~/Music/copied.caf", "~/Music/copied.caf"])
        #expect(patch.snapshot != old)
        let edited = patch.data
        #expect(throws: Patch.Failure.self) { try patch.remapSamples { _ in "bad\nSOn = 0" } }
        #expect(throws: Patch.Failure.self) {
            try patch.importSample(url: input, frames: 96_000, source: "b", mode: "granular")
        }
        #expect(patch.data == edited)
    }

    @Test func invalidOrAmbiguousSampleInputsRefuseBeforeMutation() throws {
        var patch = try parse()
        let original = patch.data
        let url = URL(fileURLWithPath: "/tmp/example.wav")
        for (source, mode, frames) in [("b", "unknown", 900), ("b", "granular", 0), ("e", "granular", 900)] {
            #expect(throws: Patch.Failure.self) {
                try patch.importSample(url: url, frames: Int64(frames), source: source, mode: mode)
            }
        }
        #expect(patch.data == original)
        let multi = example().replacingOccurrences(of: "ZnNum = 1", with: "ZnNum = 2")
        var ambiguous = try parse(multi)
        #expect(throws: Patch.Failure.self) {
            try ambiguous.importSample(url: url, frames: 100, source: "a", mode: "granular")
        }
    }

    @Test func morphCrossfadeRequiresOneBooleanRow() throws {
        let id = "morph.ep_crossfade"
        let fixture = example().replacingOccurrences(of: "MorAll = 2", with: "MorAll = 2\r\nEPXfade = 1")
        var patch = try parse(fixture)
        let original = patch.data
        #expect(try parameters(patch)[id] as? Bool == true)
        try patch.apply(changes: [id: false])
        #expect(try parameters(Patch(data: patch.data))[id] as? Bool == false)
        try patch.apply(changes: [id: true])
        #expect(patch.data == original)
        for value: Any in [0, "true", 0.5] as [Any] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: [id: value, "morph.x": 0.1]) }
            #expect(patch.data == original)
        }
        var absent = try parse()
        #expect(try parameters(absent)[id] == nil)
        #expect(throws: Patch.Failure.self) { try absent.apply(changes: [id: true]) }
        for bad in ["2", "0\r\nEPXfade = 1"] {
            #expect(throws: Patch.Failure.self) {
                try parse(fixture.replacingOccurrences(of: "EPXfade = 1", with: "EPXfade = " + bad))
            }
        }
    }

    @Test func nativeModesRoundTripAndRejectUnavailableEngines() throws {
        var rows = example().components(separatedBy: "\r\n")
        rows[try #require(rows.firstIndex(of: "ZnFile = "))] = "ZnFile = " + AlchemyFactoryMedia.token + "a.aaz"
        var patch = try parse(rows.joined(separator: "\r\n"))
        try patch.importSample(url: URL(fileURLWithPath: "/tmp/Tone.wav"), frames: 96_000, source: "d", mode: "granular")
        try patch.apply(changes: [
            "source.a.additive.enabled": true, "source.a.additive.mode": "1",
            "source.d.granular.mode": "1", "morph.mode": "3", "morph.linear_mode": "1",
        ])
        let decoded = try parameters(Patch(data: patch.data))
        for (id, value) in [("source.d.granular.mode", "1"), ("source.a.granular.mode", "0"),
                            ("source.a.additive.mode", "1"), ("source.d.additive.mode", "0"),
                            ("morph.mode", "3"), ("morph.linear_mode", "1")] {
            #expect(decoded[id] as? String == value)
        }
        let original = patch.data
        let invalid: [[String: Any]] = [
            ["source.b.additive.mode": "1"], ["source.a.granular.mode": "1"],
            ["source.d.spectral.enabled": true], ["morph.mode": "6"],
            ["morph.linear_mode": "-1"], ["source.a.additive.mode": true],
            ["source.d.granular.mode": "1\nSOn = 0"],
        ]
        for change in invalid {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: change) }
            #expect(patch.data == original)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_RESIZE"] != nil))
    func resizedStepsMatchIndependentLogicExports() throws {
        let directory = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_RESIZE"])
        func read(_ name: String) throws -> Patch {
            let file = URL(fileURLWithPath: directory).appendingPathComponent(name + "118.acp")
            return try Patch(data: Data(contentsOf: file))
        }
        var patch = try read("fxpitch")
        let seq = "sequencer.1.steps."
        try patch.apply(changes: [
            seq + "values": [1.0, 0.2, 0.7, 0.1] + Array(repeating: 0.5, count: 12),
            "routes": [["action": "add", "source": "sequencer.1", "destination": "master.pan", "depth": 0.69] as [String: Any]]
        ])
        try patch.apply(changes: [
            "resize_steps": "sequencer.1.steps", seq + "values": [1.0, 0.2, 0.7, 0.1],
            seq + "ties": [false, false, false, false], seq + "lengths": [1, 1, 1, 1],
            seq + "swing": [0.5, 0.5, 0.5, 0.5]
        ])
        #expect(try read("shortseq").soundFingerprint == patch.soundFingerprint)
        try patch.apply(changes: [
            "insert_pattern": ["pattern": 1, "preset": "Arp/Bouncing.arp"] as [String: Any],
            "arp.global.mode": 1
        ])
        var edit: [String: Any] = ["resize_steps": "arp.pattern.1"]
        for (key, field) in patch.fields where key.hasPrefix("arp.pattern.1.") {
            let values = try #require(field.decoded as? [Any])
            edit[key] = Array(values.prefix(3))
        }
        #expect(edit.count == 10)
        try patch.apply(changes: edit)
        #expect(try read("shortarp").soundFingerprint == patch.soundFingerprint)
    }

    private func arpHeader() -> [String] {
        var rows = ["<arp>", "ArpSourc = 0"]
        rows += ["ArpAmp", "ArpPan", "ArpTCrs", "ArpTFine", "ArpSrc"].map { "\($0) = 0.5000" }
        for _ in 0..<5 {
            rows += ["ArpRate", "ArpShuff", "ArpSustn", "ArpMode", "ArpOct", "ArpKVel",
                     "ArpSplit", "ArpLatch", "ArpCur"].map { "\($0) = 0.5000" }
            rows += ["ArpSync = 1", "ArpTrig = 0", "ArpQuant = 0"]
        }
        return rows
    }

    private func arpPatternRows() -> [String] {
        var rows = arpHeader()
        for bank in 1...80 {
            rows.append("arpNumSteps = 2")
            if bank != 1 && bank != 80 {
                rows.append("ArpDefault = 1")
                continue
            }
            rows += ["ArpDefault = 0", "Tie =   0     1     "]
            rows += ["Length =", "Swing = ", "Amp =   ", "Tune =  ", "Pan =   ", "ArpMod1=", "ArpMod2=", "StrmRat="]
                .map { $0 + "0.500 0.700 " }
        }
        return rows
    }

    @Test func factoryStepsProtectDefaultBanksSequencerAndTrailingRecord() throws {
        let header = example().replacingOccurrences(of: "AhdNum = 1", with: "AhdNum = 1\r\nSeqNum = 1")
        var rows = arpPatternRows()
        for count in [2, 7] {
            rows += ["<seq>", "SeqNStep = \(count)"]
            rows += ["Value = ", "Tie =   ", "Length =", "Swing = "].map {
                $0 + String(repeating: $0.hasPrefix("Tie") ? "0     " : "0.500 ", count: count)
            }
        }
        let patch = try parse(header + rows.joined(separator: "\r\n"))
        let base = try #require(AlchemyFactorySteps(patch.lines))
        #expect(AlchemyFactorySteps(patch.lines, sections: patch.sections) == base)
        for i in patch.lines.indices {
            let row = patch.lines[i]
            var changed = patch.lines
            if row == "ArpDefault = 1" {
                changed[i - 1] = "arpNumSteps = 3"
            } else if row.hasPrefix("Tie =   ") {
                changed[i] = "Tie =   1" + row.dropFirst(9)
            } else if row.hasSuffix("0.700 ") || row.hasSuffix("0.500 ") {
                changed[i] = row.dropLast(6) + "0.300 "
            } else { continue }
            let result = try #require(AlchemyFactorySteps(changed))
            #expect(result != base)
        }
        #expect(AlchemyFactorySteps(Array(patch.lines.dropLast())) == nil)
        #expect(AlchemyFactorySteps(patch.lines + ["<arp>"]) == nil)
    }

    @Test func resizeStepsChangesOnlyOneExplicitArpeggiatorPattern() throws {
        let rows = arpPatternRows()
        var patch = try parse(example() + rows.joined(separator: "\r\n"))
        let original = patch.data
        var edit: [String: Any] = ["resize_steps": "arp.pattern.80", "arp.pattern.80.ties": [true, false, false]]
        for row in ["lengths", "swing", "amplitude", "tune", "pan", "mod1", "mod2", "strum"] {
            edit["arp.pattern.80." + row] = [0.1, 0.2, 0.3]
        }
        for key in edit.keys {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: edit.filter { $0.key != key }) }
            #expect(patch.data == original)
        }
        try patch.apply(changes: edit)
        #expect(patch.lines.filter { $0 == "arpNumSteps = 2" }.count == 79)
        #expect(patch.fields["arp.pattern.1.ties"]?.decoded as? [Bool] == [false, true])
        #expect(patch.fields["arp.pattern.80.strum"]?.decoded as? [Double] == [0.1, 0.2, 0.3])
        #expect(patch.fields["arp.pattern.2.strum"] == nil)
    }

    @Test func independentArpeggiatorBanksRequireCompleteLayout() throws {
        let rows = arpHeader()
        let text = example() + rows.joined(separator: "\r\n")
        var patch = try parse(text)
        try patch.apply(changes: ["arp.c.rate": 0.125, "arp.d.trigger": true, "arp.global.quantize": 6])
        let values = try parameters(Patch(data: patch.data))
        #expect(values["arp.c.rate"] as? Double == 0.125)
        #expect(values["arp.d.trigger"] as? Bool == true)
        #expect(values["arp.global.quantize"] as? Int == 6)
        for bank in ["global", "a", "b", "d"] {
            #expect(values["arp.\(bank).rate"] as? Double == 0.5)
        }
        let original = patch.data
        let options = try #require(patch.report()["choices"] as? [String: [Any]])
        #expect(options["arp.d.pattern"] as? [Double] == [
            0, 0.0667, 0.1333, 0.2, 0.2667, 0.3333, 0.4, 0.4667,
            0.5333, 0.6, 0.6667, 0.7333, 0.8, 0.8667, 0.9333, 1,
        ])
        for changes in [["arp.source": 4], ["arp.a.pattern": 0.2328],
                        ["arp.source": 4, "arp.d.pattern": 0.2328]] as [[String: Any]] {
            #expect(throws: Patch.Failure.self) { try patch.apply(changes: changes) }
            #expect(patch.data == original)
        }
        try patch.apply(changes: ["arp.source": 4, "arp.d.pattern": 0.3333])
        #expect(patch.fields["arp.d.pattern"]?.text == "0.3333")
        #expect(patch.fields["arp.a.pattern"]?.text == "0.5000")
        #expect(throws: Patch.Failure.self) { try parse(text + "\r\nArpRate = 0.0000") }
    }

    @Test func effectInsertionChecksIdentityAndProtectsOccupiedSlots() throws {
        var rows = ["<effects>"] + Array(repeating: "Slt1On = 0", count: 5)
        rows += ["NumEffects = 0", "LegacyMap1 = -1", ""]
        let empty = try parse(example() + rows.joined(separator: "\r\n"))
        let command: [String: Any] = ["rack": 2, "slot": 1, "preset": "Compressor/Light Compression.vcp"]
        let result = try empty.addingPart("insert_effect", value: command) { _ in
            ["EffectRack = 0", "EffectSlot = 0", "EffectType = 22", "ExtraData = n/a",
             "AutomatableParams = 1", "NonAutomatableParams = 0", "CoPAttck = 0.7000"]
        }
        #expect(result.fields["effects.2.1.enabled"]?.decoded as? Bool == true)
        #expect(result.fields["effects.2.1.type_22.CoPAttck"]?.decoded as? Double == 0.7)
        #expect(result.lines.contains("LegacyMap1 = -1"))
        #expect(throws: Patch.Failure.unavailable("occupied_effect_slot")) {
            try result.addingPart("insert_effect", value: command)
        }
        for (key, bad) in [("rack", 0 as Any), ("slot", false as Any), ("preset", "../bad" as Any)] {
            var invalid = command
            invalid[key] = bad
            #expect(throws: Patch.Failure.self) {
                try empty.addingPart("insert_effect", value: invalid) { _ in
                    Issue.record("Invalid parameters must be rejected before reading a preset")
                    return []
                }
            }
        }
    }

    @Test func delaySetupTargetsOnlyItsRackAndRejectsInvalidValues() throws {
        var rows = ["<effects>"] + (1...5).map { _ in "Slt1On = 1" }
        rows.append("NumEffects = 2")
        for rack in [0, 1] {
            rows += ["EffectRack = \(rack)", "EffectSlot = 0", "EffectType = 1", "ExtraData = n/a",
                     "AutomatableParams = 13", "NonAutomatableParams = 10"]
            rows += ["DelLRate", "DelRRate", "DelLOff", "DelROff", "DelMix", "DelFback", "DelFbaR",
                     "DelCross", "DelF1Cut", "DelF2Cut", "DelF1Res", "DelF2Res", "DelIPan"].map { $0 + " = 0.5000" }
            rows += ["DelSync = 1.000", "DelF1On = 0.000", "DelF2On = 1.000", "DelF1Typ = 4",
                     "DelF2Typ = 21", "DelMono = 0.000", "DelF1Ver = 0.000", "DelF2Ver = 0.000",
                     "DelF1Fat = 0.000", "DelF2Fat = 0.000"]
        }
        let text = example() + rows.joined(separator: "\r\n")
        var patch = try parse(text)
        let original = patch.data
        let prefix = "effects.2.1.type_1."
        for (key, bad) in [("DelMono", 1), ("DelSync", 0), ("DelF1Typ", 36), ("DelF2Typ", 29), ("DelF1Fat", 1), ("DelF2Fat", 0)] {
            #expect(throws: Patch.Failure.self) {
                try patch.apply(changes: [prefix + key: bad, prefix + "DelF1On": true])
            }
            #expect(patch.data == original)
        }
        try patch.apply(changes: [prefix + "DelSync": false, prefix + "DelMono": true,
                                  prefix + "DelF1On": true, prefix + "DelF2On": false,
                                  prefix + "DelF1Typ": 21, prefix + "DelF2Typ": 4,
                                  prefix + "DelF1Fat": true, prefix + "DelF2Fat": true])
        let reopened = try Patch(data: patch.data)
        for key in ["DelSync", "DelMono", "DelF1On", "DelF2On", "DelF1Typ", "DelF2Typ", "DelF1Fat", "DelF2Fat"] {
            let first = try #require(reopened.fields["effects.1.1.type_1." + key])
            let second = try #require(reopened.fields[prefix + key])
            #expect(first.text != second.text)
            #expect(!second.modulatable)
        }
        #expect(reopened.fields[prefix + "DelSync"]?.decoded as? Bool == false)
        #expect(reopened.fields[prefix + "DelMono"]?.text == "1.000")
        for bad in ["DelMono = 1", "DelMono = 0.125", "DelSync = 0.000", "DelMono = 1.000 0.0000 1"] {
            #expect(throws: Patch.Failure.self) {
                try parse(text.replacingOccurrences(of: "DelMono = 0.000", with: bad))
            }
        }
    }

    @Test func effectsBindByRackSlotAndType() throws {
        var rows = ["<effects>"] + (1...5).map { _ in "Slt1On = 1" }
        rows.append("NumEffects = 2")
        for rack in [0, 1] {
            rows += ["EffectRack = \(rack)", "EffectSlot = 0", "EffectType = 3", "ExtraData = n/a",
                     "AutomatableParams = 1", "NonAutomatableParams = 1", "ModMix = 0.0100", "Hidden = 0"]
        }
        let text = example() + rows.joined(separator: "\r\n")
        var patch = try parse(text)
        try patch.apply(changes: ["effects.2.1.type_3.ModMix": 0.75, "effects.1.1.enabled": false])
        let values = try parameters(Patch(data: patch.data))
        #expect(values["effects.2.1.type_3.ModMix"] as? Double == 0.75)
        #expect(values["effects.1.1.type_3.ModMix"] as? Double == 0.01)
        #expect(values["effects.2.1.enabled"] as? Bool == true)
        #expect(values["effects.1.1.enabled"] as? Bool == false)
        #expect(values["effects.2.1.type_3.Hidden"] == nil)
        #expect(throws: Patch.Failure.self) {
            try parse(text.replacingOccurrences(of: "EffectRack = 1", with: "EffectRack = 0"))
        }
    }
}

extension AlchemyPatchTests {
    @Test func delayedControlsRequireTheLivePageBeforeReadingCells() throws {
        typealias Controls = AlchemyNative.CombinedControls
        let rows = Array(0..<1114)
        func verified(_ page: [Int], _ targets: [Int], count: Int = 1114) throws -> Range<Int> {
            try Controls.visibleTargets(rows, page: page, count: count, indices: targets, equal: ==)
        }
        let page = Array(980..<1002)
        #expect(try verified(page, [990, 991]) == 980..<1002)
        #expect(try verified(page, [980]) == 980..<1002)
        for targets in [[], [990, 990], [979], [990, 1002], [-1], [1114]] {
            #expect(throws: AlchemyNative.Failure.self) { try verified(page, targets) }
        }
        #expect(throws: AlchemyNative.Failure.self) { try verified(page, [990], count: 1113) }
        #expect(throws: AlchemyNative.Failure.self) { try verified([989, 990, 992], [990]) }
        #expect(throws: AlchemyNative.Failure.self) { try verified([990, 990], [990]) }
        #expect(throws: AlchemyNative.Failure.self) { try verified(Array(1002..<1024), [990]) }
    }
}
