import Foundation
import MCP
import Testing
@testable import LogicProMCP

@MainActor
struct AlchemyDispatchTests {
    private let read: [String: Value] = ["project_ref": "prj_qa", "target_ref": "trk_qa"]
    private var edit: [String: Value] {
        read.merging(["instrument_ref": "alc_qa", "expected_snapshot": "snapshot"]) { _, new in new }
    }

    @Test func packagedAnalysisBindingIsOptionalAndSaveOnly() {
        var params = edit
        params["name"] = "Original"
        #expect(AlchemyRequest("save_alchemy_patch", params) != nil)
        let key = "expected_packaged_analysis_sha256"
        let digest = String(repeating: "1234abcd", count: 8)
        params[key] = .string(digest)
        #expect(AlchemyRequest("save_alchemy_patch", params)?.strings[key] == digest)
        for invalid: Value in [.bool(true), .string(digest.uppercased()), .string(digest + "f"),
                               .string(String(digest.dropLast())), .string(String(repeating: "g", count: 64))] {
            params[key] = invalid
            #expect(AlchemyRequest("save_alchemy_patch", params) == nil)
        }
        var load = edit
        load["preset_id"] = "id"
        load[key] = .string(digest)
        #expect(AlchemyRequest("load_alchemy_preset", load) == nil)
    }

    @Test func combinedAnalysisRequiresOneNamedSourceAndOneFile() {
        var params = edit
        params["source"] = "a"
        params["mode"] = "additive_spectral"
        params["path"] = "test.wav"
        #expect(AlchemyRequest("import_alchemy_audio", params) != nil)
        for source in ["b", "c", "d"] {
            params["source"] = .string(source)
            #expect(AlchemyRequest("import_alchemy_audio", params) != nil)
        }
        params["source"] = "e"
        #expect(AlchemyRequest("import_alchemy_audio", params) == nil)
        params["source"] = "a"
        params["path"] = nil
        #expect(AlchemyRequest("import_alchemy_audio", params) == nil)
    }

    @Test func formantChoiceRequiresAnalysisAndBoolean() {
        var params = edit
        params["source"] = "a"
        params["path"] = "test.wav"
        for mode in ["additive", "spectral", "sampler", "granular", "additive_spectral"] {
            params["mode"] = .string(mode)
            params["formant_analysis"] = nil
            #expect(AlchemyRequest("import_alchemy_audio", params) != nil)
            for enabled in [true, false] {
                params["formant_analysis"] = .bool(enabled)
                let request = AlchemyRequest("import_alchemy_audio", params)
                if ["additive", "spectral", "additive_spectral"].contains(mode) {
                    #expect(request?.formantAnalysis == enabled)
                } else { #expect(request == nil) }
            }
            params["formant_analysis"] = "false"
            #expect(AlchemyRequest("import_alchemy_audio", params) == nil)
        }
    }

    @Test func factoryControlsViewRequiresAnExplicitBooleanOnLoad() {
        var params = edit
        params["preset_id"] = "acp_qa"
        #expect(AlchemyRequest("load_alchemy_preset", params)?.keepControlsView == false)
        params["keep_controls_view"] = true
        #expect(LogicProServer.strictParamValidationResult(
            tool: "logic_plugins", command: "load_alchemy_preset", params: params
        ) == nil)
        #expect(AlchemyRequest("load_alchemy_preset", params)?.keepControlsView == true)
        params["close_editor"] = true
        #expect(AlchemyRequest("load_alchemy_preset", params)?.close == true)
        params["keep_controls_view"] = "true"
        #expect(AlchemyRequest("load_alchemy_preset", params) == nil)
        #expect(AlchemyRequest("get_alchemy_state", read.merging(["keep_controls_view": true]) { _, v in v }) == nil)
        #expect(AlchemyRequest("load_alchemy_preset", edit.merging(["keep_controls_view": true]) { _, v in v }) == nil)
    }

    @Test func controlsInventoryRequiresExplicitReadOnlyOptIn() throws {
        #expect(AlchemyRequest("get_alchemy_state", read)?.includeControls == false)
        var params = read
        params["include_controls"] = true
        #expect(AlchemyRequest("get_alchemy_state", params)?.includeControls == true)
        params["include_controls"] = "true"
        #expect(AlchemyRequest("get_alchemy_state", params) == nil)
        var write = edit
        write["include_controls"] = true
        write["confirmed"] = true
        #expect(AlchemyRequest("initialize_alchemy", write) == nil)
    }

    @Test func zoneMapsRejectOverlapsAmbiguousPathsAndUnknownFields() throws {
        func zone(_ a: Int, _ b: Int, _ lo: Int = 0, _ hi: Int = 127, extra: [String: Value] = [:]) -> Value {
            var row: [String: Value] = ["path": "tone.wav", "key": 60, "low_key": .int(a), "high_key": .int(b),
                                        "low_velocity": .int(lo), "high_velocity": .int(hi)]
            row.merge(extra) { _, next in next }
            return .object(row)
        }
        func parse(_ entries: [Value], _ extra: [String: Value] = [:]) -> AlchemyRequest? {
            var params = edit
            params["source"] = "b"
            params["mode"] = "sampler"
            params["zones"] = .array(entries)
            params.merge(extra) { _, next in next }
            return AlchemyRequest("import_alchemy_audio", params)
        }
        let full = (0...127).map { zone($0, $0, extra: ["path": .string("tone-\($0).wav")]) }
        #expect(parse(full)?.zones.count == 128)
        #expect(parse(Array(full.prefix(17)))?.zones.count == 17)
        #expect(parse(Array(full.dropLast()) + [zone(126, 127)]) == nil)
        // The final key has two disjoint velocity layers, for 129 zones.
        #expect(parse(Array(full.dropLast()) + [zone(127, 127, 0, 63), zone(127, 127, 64, 127)]) == nil)
        let keys = [zone(0, 63), zone(64, 127)]
        #expect(parse(keys)?.zones.count == 2)
        #expect(parse([zone(0, 127, 0, 64), zone(0, 127, 65, 127)])?.zones.count == 2)
        #expect(parse(keys, ["path": "other.wav"]) == nil)
        #expect(parse(keys, ["mode": "spectral"]) == nil)
        for bad in [zone(63, 127), zone(64, 128), zone(90, 89), zone(64, 127, 30, 20),
                    zone(64, 127, extra: ["key": true]), zone(64, 127, extra: ["unused": 1])] {
            #expect(parse([keys[0], bad]) == nil)
        }
    }

    private func dispatch(_ command: String, _ params: [String: Value], locked: Bool = false) async throws -> [String: Any] {
        let gate = VerifiedOpGate()
        if locked { #expect(gate.tryAcquire()) }
        defer { if locked { gate.release() } }
        let result = await PluginsDispatcher.alchemy(command: command, params: params, cache: StateCache(),
            targetRegistry: nil, gate: gate, liveTrackNames: nil, traceID: nil)
        let body = try #require(sharedJSONObject(sharedToolText(result)))
        #expect(body["state"] as? String == "C")
        #expect(body["verified"] as? Bool == false)
        #expect(body["write_attempted"] as? Bool == false)
        return body
    }

    @Test func exclusiveLeasePrecedesNativeAcquisition() async throws {
        for (command, params) in [
            ("get_alchemy_state", read), ("initialize_alchemy", edit.merging(["confirmed": .bool(true)]) { _, v in v }),
            ("edit_alchemy_patch", edit.merging(["changes": .object(["filter.1.cutoff": .double(0.4)])]) { _, v in v }),
            ("save_alchemy_patch", edit.merging(["name": "test"]) { _, v in v }),
        ] {
            let body = try await dispatch(command, params, locked: true)
            #expect(body["error"] as? String == "verified_op_in_progress")
        }
    }

    @Test func strictTypesAndExplicitReferencesBeforeLease() async throws {
        for (command, params) in [
            ("list_alchemy_presets", ["limit": Value.string("2")]),
            ("list_alchemy_presets", ["offset": .int(-1)]),
            ("get_alchemy_state", read.merging(["open_editor": .bool(true), "close_editor": .bool(true)]) { _, v in v }),
            ("get_alchemy_state", read.merging(["index": .int(1)]) { _, v in v }),
            ("initialize_alchemy", edit.merging(["confirmed": Value.string("true")]) { _, v in v }),
            ("initialize_alchemy", edit.merging(["confirmed": .bool(false)]) { _, v in v }),
            ("edit_alchemy_patch", edit.merging(["changes": .object([:])]) { _, v in v }),
            ("import_alchemy_audio", edit.merging(["source": "a", "mode": "unknown", "path": "input.wav"]) { _, v in v }),
            ("load_alchemy_preset", read.merging(["preset_id": "acp_qa"]) { _, v in v }),
            ("save_alchemy_patch", edit.merging(["name": "patch", "overwrite": .bool(true)]) { _, v in v }),
        ] {
            let body = try await dispatch(command, params, locked: true)
            #expect(body["error"] as? String == "invalid_params")
        }
    }

    @Test func absentRegistryCannotAuthorizeAnyPanel() async throws {
        let body = try await dispatch("get_alchemy_state", read)
        #expect(body["success"] as? Bool == false)
    }
}

@Test func alchemyRequiresExactBoundHeaderAndUniqueName() {
    let name = "Caf\u{e9}"
    let alternate = "Cafe\u{301}"
    #expect(AlchemySlot.unique([0: "Test", 1: name], index: 1, name: name))
    #expect(!AlchemySlot.unique([0: name, 1: "Test"], index: 1, name: name))
    #expect(!AlchemySlot.unique([0: alternate], index: 0, name: name))
    #expect(!AlchemySlot.unique([0: alternate, 1: name], index: 1, name: name))
    #expect(!AlchemySlot.unique([0: "", 1: name], index: 1, name: name))
    #expect(!AlchemySlot.unique(nil, index: 0, name: name))
}

extension AlchemyDispatchTests {
    @Test func controlsRowOptsIntoOneReadOnlyPage() {
        var params = read
        for i in [0, 612, 2047] {
            params["controls_row"] = .int(i)
            let request = AlchemyRequest("get_alchemy_state", params)
            #expect(request?.includeControls == true)
            #expect(request?.controlsRow == i)
        }
        params["include_controls"] = false
        #expect(AlchemyRequest("get_alchemy_state", params) == nil)
        params["include_controls"] = true
        #expect(AlchemyRequest("get_alchemy_state", params)?.controlsRow == 2047)
        for bad in [Value.int(-1), .int(2048), .bool(true), .string("12"), .double(2.5)] {
            params["controls_row"] = bad
            #expect(AlchemyRequest("get_alchemy_state", params) == nil)
        }
        var write = edit
        write["controls_row"] = 1
        write["confirmed"] = true
        #expect(AlchemyRequest("initialize_alchemy", write) == nil)
    }
}

extension AlchemyDispatchTests {
    @Test func refusalChecksTheRetainedEditorBeforeAndAfterMeasurement() throws {
        let size = CGSize(width: 1154, height: 884)
        let point = CGPoint(x: -200, y: 160)
        let initial = try #require(AlchemyNative.EditorLayout(title: "100%", origin: point, size: size))
        var checks = 0
        var reads = 0
        func restored(_ layout: AlchemyNative.EditorLayout?, panels: Bool = true,
                      loseAt: Int = 0, missingStart: Bool = false) -> Bool {
            checks = 0
            reads = 0
            return AlchemyNative.retainedLayoutMatches(missingStart ? nil : initial, panelsRestored: panels,
                holds: { checks += 1; return checks != loseAt },
                measure: { reads += 1; return layout })
        }
        #expect(restored(initial))
        #expect(checks == 2 && reads == 1)
        #expect(!restored(initial, loseAt: 2))
        #expect(reads == 1)
        #expect(!restored(initial, loseAt: 1))
        #expect(reads == 0)
        #expect(!restored(initial, panels: false))
        #expect(reads == 0)
        #expect(!restored(nil, missingStart: true))
        #expect(reads == 0)
        #expect(!restored(nil))
        #expect(!restored(.init(title: "Controls", origin: point, size: size)))
        #expect(!restored(.init(title: "125%", origin: point, size: size)))
        #expect(!restored(.init(title: "100%", origin: .zero, size: size)))
        #expect(!restored(.init(title: "100%", origin: point, size: CGSize(width: 1154, height: 885))))
    }

    @Test func requireTwoMatchingMeasurements() throws {
        typealias Layout = AlchemyNative.EditorLayout
        let origin = CGPoint(x: -800, y: 40)
        let size = CGSize(width: 1600, height: 1200)
        let first = try #require(Layout(title: "125%", origin: origin, size: size))
        let stable = try AlchemyNative.stableLayout { first }
        #expect(stable == first)
        let changes: [Layout?] = [
            nil,
            Layout(title: "Controls", origin: origin, size: size),
            Layout(title: "100%", origin: origin, size: size),
            Layout(title: "125%", origin: .zero, size: size),
            Layout(title: "125%", origin: origin, size: CGSize(width: 1599, height: 1200))
        ]
        for changed in changes {
            var samples = [first, changed].makeIterator()
            #expect(throws: AlchemyNative.Failure.self) {
                try AlchemyNative.stableLayout { samples.next() ?? nil }
            }
        }
        #expect(throws: AlchemyNative.Failure.self) {
            try AlchemyNative.stableLayout { nil }
        }
    }
}
