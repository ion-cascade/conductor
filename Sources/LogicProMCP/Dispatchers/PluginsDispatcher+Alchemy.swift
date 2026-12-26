@preconcurrency import ApplicationServices
import Foundation
import MCP

struct AlchemyRequest {
    static let reads: Set<String> = ["get_alchemy_state", "list_alchemy_presets"]
    private static let extra: [String: Set<String>] = [
        "get_alchemy_state": ["open_editor", "close_editor", "include_controls", "controls_row"], "list_alchemy_presets": ["query", "offset", "limit"],
        "edit_alchemy_patch": ["changes"], "initialize_alchemy": ["confirmed"],
        "save_alchemy_patch": ["name", "expected_packaged_analysis_sha256"], "load_alchemy_preset": ["preset_id", "keep_controls_view"],
        "import_alchemy_audio": ["path", "source", "mode", "zones", "formant_analysis"],
    ]
    static let commands = Set(extra.keys)
    let writing: Bool
    let open: Bool
    let close: Bool
    let includeControls: Bool
    var controlsRow: Int?
    let keepControlsView: Bool
    let strings: [String: String]
    var formantAnalysis: Bool?
    var zones = [AlchemyPatch.ZoneInput]()
    var changes: [String: Any] = [:]
    var offset = 0
    var limit = 50

    init?(_ command: String, _ params: [String: Value]) {
        guard var specific = Self.extra[command] else { return nil }
        writing = !Self.reads.contains(command)
        var required: Set<String> = command == "list_alchemy_presets" ? [] : ["project_ref", "target_ref"]
        if writing {
            specific.insert("close_editor")
            required.formUnion(["instrument_ref", "expected_snapshot"])
            required.formUnion(specific.subtracting(["changes", "close_editor", "keep_controls_view", "confirmed", "zones", "formant_analysis", "expected_packaged_analysis_sha256"]))
            if command == "import_alchemy_audio", params["zones"] != nil { required.remove("path") }
        }
        let keys = Set(params.keys)
        guard keys.isSubset(of: required.union(specific)), required.isSubset(of: keys) else { return nil }
        strings = params.compactMapValues { value in
            if case .string(let string) = value { return string }
            return nil
        }
        if let raw = params["expected_packaged_analysis_sha256"] {
            guard case .string(let hash) = raw, hash.utf8.count == 64,
                  hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        }
        for key in required {
            guard let text = strings[key], !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        }
        func flag(_ key: String) -> Bool? {
            guard let raw = params[key] else { return false }
            if case .bool(let v) = raw { return v }
            return nil
        }
        guard let a = flag("open_editor"), let b = flag("close_editor"), !(a && b) else { return nil }
        guard let controls = flag("include_controls") else { return nil }
        guard let keep = flag("keep_controls_view") else { return nil }
        keepControlsView = keep
        if let row = params["controls_row"] {
            guard case .int(let index) = row, (0..<2048).contains(index),
                  controls || params["include_controls"] == nil else { return nil }
            controlsRow = index
        }
        includeControls = controls || controlsRow != nil
        open = a
        close = b
        switch command {
        case "list_alchemy_presets":
            if params["query"] != nil && strings["query"] == nil { return nil }
            if let raw = params["offset"] {
                guard case .int(let value) = raw, value >= 0 else { return nil }
                offset = value
            }
            if let raw = params["limit"] {
                guard case .int(let value) = raw, (1...100).contains(value) else { return nil }
                limit = value
            }
        case "initialize_alchemy":
            guard flag("confirmed") == true else { return nil }
        case "edit_alchemy_patch":
            guard case .object(let object) = params["changes"], (1...128).contains(object.count),
                  let bytes = try? JSONEncoder().encode(object),
                  let decoded = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return nil }
            changes = decoded
        case "import_alchemy_audio":
            guard let source = strings["source"], ["a", "b", "c", "d"].contains(source),
                  let mode = strings["mode"], ["granular", "sampler", "additive", "spectral", "additive_spectral"].contains(mode) else { return nil }
            if let raw = params["formant_analysis"] {
                guard case .bool(let enabled) = raw, ["additive", "spectral", "additive_spectral"].contains(mode) else { return nil }
                formantAnalysis = enabled
            }
            if let raw = params["zones"] {
                guard params["path"] == nil, mode == "sampler" || mode == "granular",
                      case .array(let rows) = raw, AlchemyPatch.ZoneInput.countRange.contains(rows.count) else { return nil }
                let keys = Set(AlchemyPatch.ZoneInput.CodingKeys.allCases.map(\.rawValue))
                for row in rows {
                    guard case .object(let fields) = row, Set(fields.keys) == keys,
                          case .string = fields["path"],
                          fields.allSatisfy({ item in
                              if item.key == "path" { return true }
                              if case .int = item.value { return true }
                              return false
                          }) else { return nil }
                }
                guard let data = try? JSONEncoder().encode(raw),
                      let entries = try? JSONDecoder().decode([AlchemyPatch.ZoneInput].self, from: data),
                      AlchemyPatch.ZoneInput.validated(entries) else { return nil }
                zones = entries
            }
        default: break
        }
    }
}

@MainActor
private enum AlchemySession {
    struct Binding {
        let project: String
        let track: String
        let host: LogicHostIdentity
        let instrument: String
        let slot: AXUIElement
        let snapshot: String
        let sampleDigest: String?
        let projectPair: AlchemySampleReadback.ProjectPair?
        let additiveExports: [String: String]
        let companions: AlchemySampleReadback.Companions
        let spectralIdentities: [String: AlchemySampleReadback.SpectralIdentity]
    }
    static var current: Binding?
}

extension PluginsDispatcher {
    static func alchemyHostExit(operation: String, attempted: Bool) -> CallTool.Result {
        let hint = "Logic exited. Reopen the saved project and read fresh project, track and instrument state."
        var body: [String: Any] = [
            "operation": operation, "verified": false, "write_attempted": attempted,
            "ui_restored": false, "safe_to_retry": false, "reason": "logic_host_exited",
        ]
        guard attempted else {
            return toolTextResult(.error(HonestContract.encodeStateC(error: .readbackUnavailable, hint: hint, extras: body)))
        }
        body["state"] = "B"
        body["success"] = false
        body["hint"] = hint
        return toolTextResult(ResourceHandlers.encodeJSONObject(body))
    }

    // A refusal can follow a slow library check or an editor export without
    // passing through the throwing cleanup path. Check after encoding it.
    @MainActor
    static func finishAlchemyFailure(_ response: CallTool.Result, host: LogicHostIdentity?,
                                     operation: String, attempted: Bool) -> CallTool.Result {
        guard let host, host.exited else { return response }
        if AlchemySession.current?.host == host { retireAlchemySession() }
        return alchemyHostExit(operation: operation, attempted: attempted)
    }

    // A large patch is encoded twice (text and structured MCP content). Keep
    // the new instrument reference private until both are ready and the
    // original host is still alive. The caller handles exits and write state.
    @MainActor
    static func finishAlchemyResponse(_ result: [String: Any], host: LogicHostIdentity,
                                      currentPID: () -> pid_t?, peerLayoutsCurrent: () -> Bool = { false },
                                      targetCurrent: () -> Bool,
                                      publish: () -> Void) throws -> CallTool.Result {
        let response = toolTextResult(ResourceHandlers.encodeJSONObject(result))
        guard case .object(let body)? = response.structuredContent, body["state"] == .string("A"),
              body["success"] == .bool(true), body["verified"] == .bool(true),
              case .string? = body["instrument_ref"] else {
            throw AlchemyNative.Failure.unavailable("alchemy_response_unavailable")
        }
        try Task.checkCancellation()
        guard host.matches(currentPID()) else { throw AlchemyNative.Failure.unavailable("instrument_host") }
        // Encoding thousands of parameters can outlive a selection or window.
        // Recheck the actual target and bracket the AX reads with host checks.
        // A peer may have moved or switched views while the response was
        // encoded. Check its layout before the final owner and focus checks.
        if body["ui_restored"] == .bool(true), !peerLayoutsCurrent() {
            throw AlchemyNative.Failure.unavailable("target_changed")
        }
        guard targetCurrent() else { throw AlchemyNative.Failure.unavailable("target_changed") }
        try Task.checkCancellation()
        guard host.matches(currentPID()) else { throw AlchemyNative.Failure.unavailable("instrument_host") }
        publish()
        return response
    }

    @MainActor
    static func retireAlchemySession() {
        AlchemySession.current = nil
    }

    @MainActor
    static func alchemy(command: String, params: [String: Value], cache: StateCache, targetRegistry: TargetRegistry?,
                        gate: VerifiedOpGate, liveTrackNames: (@Sendable () -> [Int: String]?)?,
                        traceID: TraceID?,
                        initialHost: () -> LogicHostIdentity? = { ProcessUtils.currentHostIdentity() }) async -> CallTool.Result {
        let operation = "plugin." + command
        var observedHost: LogicHostIdentity?
        var source: AlchemyNative?
        var originalLayout: AlchemyNative.EditorLayout?
        @MainActor func refuse(_ error: HonestContract.FailureError, _ hint: String, reason: String? = nil,
                    restored: Bool? = nil) -> CallTool.Result {
            var extras: [String: Any] = ["operation": operation, "verified": false, "write_attempted": false]
            extras["reason"] = reason
            if let restored {
                extras["ui_restored"] = restored
            } else if let source {
                extras["ui_restored"] = source.restoredExistingEditor(originalLayout)
            }
            let result = toolTextResult(.error(HonestContract.encodeStateC(error: error, hint: hint, extras: extras)))
            return finishAlchemyFailure(result, host: observedHost, operation: operation, attempted: false)
        }
        guard let request = AlchemyRequest(command, params) else {
            return refuse(.invalidParams, "Check this command’s required fields and types. Use only one editor action per request.")
        }
        let args = request.strings
        let library = AlchemyLibrary()
        if command == "list_alchemy_presets" {
            do {
                var report = try library.list(query: args["query"] ?? "", offset: request.offset, limit: request.limit)
                report["operation"] = operation
                report["state"] = "A"
                report["verified"] = true
                report["success"] = true
                report["write_attempted"] = false
                return toolTextResult(ResourceHandlers.encodeJSONObject(report))
            } catch {
                return refuse(.readbackUnavailable, "Check that the Alchemy preset folders are readable.",
                              reason: (error as? AlchemyLibrary.Failure)?.rawValue)
            }
        }
        guard let project = args["project_ref"], let track = args["target_ref"] else {
            return refuse(.invalidParams, "Use the current project and track references.")
        }
        guard gate.tryAcquire() else { return refuse(.verifiedOpInProgress, "Another verified editor operation is in progress.") }
        defer { gate.release() }
        // Resolution suspends while validating project and track authority.
        // Preserve the original process boundary through that suspension,
        // including the early failure path before a slot is available.
        observedHost = initialHost()
        let resolved: TargetRefResolver.Resolved
        switch await resolveAlchemyTrack(params, registry: targetRegistry, cache: cache, operation: operation) {
        case .failure(let result):
            let text = result.content.compactMap { item -> String? in
                if case .text(let text, _, _) = item { return text }
                return nil
            }.first
            guard let text, var payload = decodedJSONObject(text), payload["state"] as? String == "C" else {
                return refuse(.readbackUnavailable, "Refresh the project and track references.")
            }
            payload["verified"] = false
            payload["write_attempted"] = false
            payload["operation"] = operation
            let response = toolTextResult(ResourceHandlers.encodeJSONObject(payload), isError: true)
            return finishAlchemyFailure(response, host: observedHost, operation: operation, attempted: false)
        case .success(let value): resolved = value
        }
        guard let reference = resolved.reference, let binding = resolved.binding,
              let physical = binding.physicalTrack, let targetRegistry else {
            AlchemySession.current = nil
            return refuse(.readbackUnavailable, "Select one uniquely named Alchemy track in the saved foreground project and show the Inspector.")
        }
        guard let host = physical.runtime.logicProPID().flatMap(LogicHostIdentity.read) else {
            AlchemySession.current = nil
            return refuse(.readbackUnavailable, "Read fresh state when Logic is available.", reason: "instrument_host")
        }
        if let original = observedHost, original != host {
            return refuse(.staleTargetReference, "Read fresh Alchemy state before editing this instrument.")
        }
        observedHost = host
        guard let slot = AlchemySlot.acquire(physical: physical, index: resolved.index, name: binding.descriptor.trackName),
              liveTrackNames == nil || AlchemySlot.unique(liveTrackNames?(), index: resolved.index, name: slot.name) else {
            AlchemySession.current = nil
            return refuse(.readbackUnavailable, "Select one uniquely named Alchemy track in the saved foreground project and show the Inspector.")
        }
        var previousPair: AlchemySampleReadback.ProjectPair?
        var issuedDigest: String?
        var issuedAdditive = [String: String]()
        var issuedCompanions = AlchemySampleReadback.Companions()
        var issuedIdentities = [String: AlchemySampleReadback.SpectralIdentity]()
        if request.writing {
            guard let current = AlchemySession.current, current.host == host, current.project == project, current.track == track,
                  current.instrument == args["instrument_ref"], CFEqual(current.slot, slot.group) else {
                return refuse(.staleTargetReference, "Read fresh Alchemy state before editing this instrument.")
            }
            previousPair = current.projectPair
            issuedDigest = current.sampleDigest
            issuedAdditive = current.additiveExports
            issuedCompanions = current.companions
            issuedIdentities = current.spectralIdentities
            guard current.snapshot == args["expected_snapshot"] else {
                return refuse(.staleSnapshot, "Use the snapshot from the latest Alchemy read.")
            }
        }
        AlchemySession.current = nil
        var acquisitionStarted = false
        var saved = false
        var recorded = false
        var extras: [String: Any] = [:]
        var preset: AlchemyLibrary.Preset?
        var userPatch: AlchemyPatch?
        var installed: AlchemyInstalledPreset?
        var sample: AlchemyLibrary.Sample?
        var mapped: [AlchemyLibrary.Sample] = []
        do {
            if let name = args["name"] { try library.preflight(name: name) }
            if let id = args["preset_id"] {
                let selected = try library.load(id: id)
                if selected.origin == "user" {
                    let copy = try AlchemyPatch(data: selected.data)
                    guard !AlchemyInstalledPreset.losesCrossfadeOnReopen(copy) else {
                        return refuse(.invalidParams, "Logic clears this preset’s source A loop crossfade on reopening. Select another preset.",
                                      reason: "factory_crossfade_not_preserved")
                    }
                    guard copy.hasSupportedPerformanceOctave else {
                        return refuse(.invalidParams, "Use a preset with a zero performance octave. Logic may reset it on load.",
                                      reason: "performance_octave_unverified")
                    }
                    userPatch = copy
                } else {
                    let revision = AlchemyLibrary.digest(selected.data)
                    guard AlchemyInstalledRevisions.digest(origin: selected.origin, category: selected.category,
                                                           name: selected.name) == revision else {
                        return refuse(.invalidParams, "Select a recognized library revision or a saved patch.",
                                      reason: "unverified_factory_revision")
                    }
                    switch AlchemyLibrary.FactoryAccess.forRevision(revision) {
                    case .audioUnverified:
                        return refuse(.invalidParams, "This sound did not pass the audio comparison after reopening. Choose another preset.",
                                      reason: "factory_audio_unverified")
                    case .controlsOnly where request.keepControlsView: break
                    case .crossfadeLoss, .controlsOnly:
                        return refuse(.invalidParams, "Logic clears this preset’s source A loop crossfade on reopening. Select another preset.",
                                      reason: "factory_crossfade_not_preserved")
                    case .editor: break
                    }
                }
                if selected.origin != "user", AlchemyFactoryProfile.resolve(selected) == nil {
                    let candidate = try AlchemyInstalledPreset(selected, home: library.home)
                    guard candidate.hasSliceEvidence else {
                        return refuse(.invalidParams, "Conductor cannot verify this preset’s slice markers. Select another preset.",
                                      reason: "unverified_factory_slices")
                    }
                    installed = candidate
                }
                if request.keepControlsView && installed?.controlsRecallSound == nil {
                    return refuse(.invalidParams, "Only use keep_controls_view for a listed Controls recall preset.",
                                  reason: "controls_recall_unavailable")
                }
                preset = selected
            }
            if let path = args["path"] { sample = try library.sample(path: path) }
            var remaining = AlchemyLibrary.maximumSampleBytes
            for entry in request.zones {
                let selected = try library.sample(path: entry.path)
                guard selected.data.count <= remaining else { throw AlchemyLibrary.Failure.invalidSample }
                remaining -= selected.data.count
                mapped.append(selected)
            }
            acquisitionStarted = true
            let native = try await AlchemyNative.acquire(slot: slot, identity: host, openEditor: request.open)
            source = native
            let openingLayout = try native.measuredLayout()
            originalLayout = openingLayout
            let initial = try await native.readback()
            guard host.matches(physical.runtime.logicProPID()) else { throw AlchemyNative.Failure.unavailable("instrument_host") }
            let before = initial.patch
            if request.writing && (before.snapshot != args["expected_snapshot"] || issuedDigest != initial.sampleDigest ||
                !initial.companions.retains(issuedCompanions) ||
                issuedIdentities != initial.spectralIdentities || issuedAdditive != initial.additiveExports) {
                return refuse(.staleSnapshot, "The instrument changed. Review its current settings before editing.")
            }
            let projectURL = URL(string: slot.physical.document)
            let sliderEdit = command == "edit_alchemy_patch" && !request.changes.isEmpty &&
                Set(request.changes.keys).isSubset(of: before.analysisControls.keys)
            if command == "edit_alchemy_patch", !sliderEdit, before.requestsAdditiveSliders(Set(request.changes.keys)) {
                return refuse(.invalidParams, "Use active additive sources with unmodulated sliders.",
                              reason: "additive_slider_unavailable")
            }
            let synthesis = command == "edit_alchemy_patch" ? before.synthesisSwitch(request.changes) : nil
            let analysisLayer = command == "edit_alchemy_patch" ? before.analysisLayerSwitch(request.changes) : nil
            let layerEdit = sliderEdit || synthesis != nil || analysisLayer != nil ||
                (command == "edit_alchemy_patch" && before.canEditLayerA(request.changes))
            let paired = initial.spectralIdentities.isEmpty || Set(initial.spectralIdentities.keys) == before.managedAnalysisSources
            let savingPair = command == "save_alchemy_patch" ? AlchemySampleReadback.ProjectPair(initial, project: projectURL) : nil
            let packagedHash = args["expected_packaged_analysis_sha256"]
            var packagedOriginal: AlchemyPatch?
            if let packagedHash {
                guard let key = before.combinedSource ?? before.singleSpectralSource, initial.spectralIdentities[key]?.packaged == packagedHash else {
                    return refuse(.staleSnapshot, "Check the original packaged analysis before saving.",
                                  reason: "packaged_analysis_mismatch")
                }
                if before.singleSpectralSource != nil {
                    packagedOriginal = try AlchemySampleReadback.spectralOriginal(initial, project: projectURL, digest: packagedHash)
                } else {
                    packagedOriginal = try AlchemySampleReadback.ProjectPair.combinedOriginal(
                        initial, project: projectURL, digest: packagedHash)
                }
            }
            if command == "save_alchemy_patch", before.spectralOnlySources.count == 2, savingPair == nil {
                return refuse(.invalidParams, "Reopen the project and verify both spectral analyses before saving this preset.",
                              reason: "spectral_pair_reference_required")
            }
            let originalSave = command == "save_alchemy_patch" && (initial.spectralIdentities.isEmpty || savingPair != nil)
            if request.writing && command != "initialize_alchemy" && !originalSave && before.hasLayeredSpectralAnalysis &&
                (!layerEdit || !paired) {
                return refuse(.invalidParams, "Use a source switch or active analysis controls. Keep the original layered project.",
                              reason: "multiple_spectral_exports")
            }
            var expected = before
            if command == "edit_alchemy_patch" { try expected.apply(changes: request.changes) }
            if packagedOriginal == nil && savingPair == nil && !initial.spectralIdentities.isEmpty && !layerEdit && (command == "edit_alchemy_patch" || command == "save_alchemy_patch") {
                if before.combinedSource != nil {
                    return refuse(.invalidParams, "Logic exported a different combined analysis. Keep the original patch and WAV.",
                                  reason: "combined_analysis_changed")
                }
                guard native.holdsTarget(), OperationTraceContext.claimDeadlineEffect(
                    "alchemy_retain_observed_analysis", rejectTaskCancellationWithoutContext: true
                ) else { throw AlchemyNative.Failure.unavailable("analysis_authority") }
                try initial.retainForWrite(candidate: expected, project: projectURL)
            }
            var observation = before
            var observedDigest = initial.sampleDigest
            var observedAdditive = initial.additiveExports
            var observedCompanions = initial.companions
            var observedIdentities = initial.spectralIdentities
            var sourceDigests = initial.sourceDigests
            var expectedSamples = AlchemySampleExpectation(initial)
            var factory: AlchemyFactoryProfile?
            var analyzing: String?
            var portable: AlchemyPortablePair?
            var pairLoad: (AlchemySampleReadback.ProjectPair, String, AlchemyPatch)?
            var spectralReplay = false
            var combinedRecall: AlchemyPatch.CombinedRecipe?
            let importBase = initial
            switch command {
            case "initialize_alchemy":
                try await native.initialize()
            case "save_alchemy_patch":
                let toSave = try savingPair?.originalPatch(for: before, project: projectURL) ?? packagedOriginal ?? before
                var spectralProof: AlchemyPortablePair?
                if savingPair != nil || packagedOriginal != nil {
                    let original = try AlchemySampleReadback.observe(toSave, exportedAt: nil, project: projectURL)
                    if savingPair != nil {
                        portable = try AlchemyPortablePair(original: original, measured: initial, project: projectURL)
                    }
                    if let packagedHash, toSave.singleSpectralSource != nil {
                        _ = try toSave.spectralRecipe(library: library, project: projectURL)
                        spectralProof = try AlchemyPortablePair(spectral: original, measured: initial,
                                                                project: projectURL, digest: packagedHash)
                    }
                    expectedSamples = AlchemySampleExpectation(original)
                }
                if try spectralProof == nil && toSave.combinedRecipe(library: library, project: projectURL) == nil {
                    guard packagedOriginal == nil else { throw AlchemySampleReadback.Failure.layout }
                    try AlchemySampleReadback.validateAnalysisCandidate(toSave, project: projectURL)
                }
                try expectedSamples.verifyOriginals(toSave, project: projectURL)
                guard let name = args["name"], native.holdsTarget(),
                      OperationTraceContext.claimDeadlineEffect("alchemy_publish_patch", rejectTaskCancellationWithoutContext: true)
                else { throw AlchemyNative.Failure.unavailable("save_authority") }
                let result = try library.save(name: name, data: toSave.data, pair: spectralProof ?? portable)
                saved = true
                let recalled = try AlchemyPatch(data: result.data)
                guard recalled.snapshot == toSave.snapshot else {
                    throw AlchemyNative.Failure.unavailable("saved_patch_changed")
                }
                try expectedSamples.verifyOriginals(recalled, project: projectURL)
                if let portable {
                    try portable.verify(initial, project: projectURL)
                    guard try AlchemyPortablePair.read(result) == portable else { throw AlchemyLibrary.Failure.unverified }
                    extras["cross_project_pair"] = true
                }
                if let spectralProof, let packagedHash {
                    let original = try AlchemySampleReadback.spectralOriginal(initial, project: projectURL, digest: packagedHash)
                    guard original.snapshot == recalled.snapshot, try AlchemyPortablePair.read(result) == spectralProof
                    else { throw AlchemyLibrary.Failure.unverified }
                }
                if let packagedHash {
                    extras["saved_analysis_origin"] = "verified_packaged_original"
                    extras["saved_analysis_sha256"] = packagedHash
                }
                extras["saved_preset"] = result.report
            case "load_alchemy_preset":
                guard let preset else { throw AlchemyLibrary.Failure.stalePreset }
                if let installed {
                    guard before.isInitialized else {
                        return refuse(.invalidParams, "Initialize this instance before loading a factory sound.",
                                      reason: "initialization_required")
                    }
                    if installed.settingName != preset.name, try native.presetName() != "Manual" {
                        return refuse(.invalidParams, "Initialize this instance before loading the bundled setting.",
                                      reason: "initialization_required")
                    }
                    try library.requireCurrent(preset)
                    try await native.loadInstalled(installed, keepControlsView: request.keepControlsView)
                } else if let profile = AlchemyFactoryProfile.resolve(preset) {
                    guard before.isInitialized else {
                        return refuse(.invalidParams, "Start from an initialized instance for factory sound recall.",
                                      reason: "initialization_required")
                    }
                    try library.requireCurrent(preset)
                    factory = profile
                    try await native.loadFactory(preset)
                } else {
                    guard let userPatch else { throw AlchemyLibrary.Failure.stalePreset }
                    let selected = try AlchemySampleReadback.observe(userPatch, exportedAt: nil, project: projectURL)
                    expected = selected.patch
                    guard let midi = expected.midiConfiguration, before.midiConfiguration == midi else {
                        return refuse(.invalidParams, "Use an instance with matching MIDI mode, bend range and controller assignments.",
                                      reason: "midi_configuration_mismatch")
                    }
                    expectedSamples = AlchemySampleExpectation(selected)
                    let restore: AlchemyPatch.CombinedRecipe?
                    if expected.singleSpectralSource != nil, let proof = try AlchemyPortablePair.read(preset) {
                        try proof.requireSpectralOriginal(selected)
                        restore = try expected.spectralRecipe(library: library, project: projectURL)
                        spectralReplay = true
                    } else {
                        restore = try expected.combinedRecipe(library: library, project: projectURL)
                    }
                    if let recipe = restore {
                        guard before.isInitialized else {
                            return refuse(.invalidParams, "Initialize this instance before restoring the analysis.",
                                          reason: "initialization_required")
                        }
                        let input = try AlchemySampleReadback.AdditiveInput(recipe.sample, project: projectURL, library: library)
                        guard try library.load(id: preset.id).data == preset.data else { throw AlchemyLibrary.Failure.stalePreset }
                        try expectedSamples.verifyOriginals(expected, project: projectURL)
                        if recipe.first != nil {
                            if let proof = try AlchemyPortablePair.read(preset) {
                                try proof.requireOriginal(selected)
                                portable = proof
                                try await native.load(expected, named: preset.name, samples: expectedSamples, userPreset: preset)
                                extras["loaded_preset"] = preset.report
                                break
                            }
                            guard let previousPair else {
                                return refuse(.invalidParams, "Initialize from the reopened project containing both analyses, then use the returned reference.",
                                              reason: "paired_analysis_reference_required")
                            }
                            let snapshot = try previousPair.projectedSnapshot(expected, project: projectURL)
                            pairLoad = (previousPair, snapshot, expected)
                            try await native.load(expected, named: preset.name, samples: expectedSamples, userPreset: preset)
                        } else {
                            combinedRecall = recipe
                            analyzing = recipe.source
                            sample = recipe.sample
                            try await native.importAnalysis(input, source: recipe.source, mode: spectralReplay ? .spectral : .combined, formant: recipe.formant ? nil : false, userPreset: preset)
                        }
                    } else {
                        try AlchemySampleReadback.validateAnalysisCandidate(expected, project: projectURL)
                        try await native.load(expected, named: preset.name, samples: expectedSamples, userPreset: preset)
                    }
                }
                extras["loaded_preset"] = preset.report
            case "import_alchemy_audio":
                if !mapped.isEmpty, let id = args["source"], let mode = args["mode"] {
                    try expected.importZones(request.zones, samples: mapped, source: id, mode: mode)
                    let imported = try AlchemySampleExpectation.withVerifiedInputs(mapped[...]) {
                        try AlchemySampleReadback.observe(expected, exportedAt: nil, project: projectURL)
                    }
                    expectedSamples = try expectedSamples.adding(id, observed: AlchemySampleExpectation(imported))
                    expected = imported.patch
                    extras["zones"] = mapped.map(\.report)
                    try await native.load(expected, named: "Conductor Edit", samples: expectedSamples, inputs: mapped)
                    break
                }
                guard let sample, let id = args["source"], let mode = args["mode"] else {
                    throw AlchemyLibrary.Failure.invalidSample
                }
                extras["sample"] = sample.report
                if mode == "additive" || mode == "spectral" || mode == "additive_spectral" {
                    guard initial.spectralIdentities.isEmpty,
                          before.acceptsAnalysis(source: id, spectral: mode == "spectral", combined: mode == "additive_spectral") else {
                        return refuse(.invalidParams, "Initialize first or choose a vacant source with the same analysis mode.",
                                      reason: "initialization_required")
                    }
                    let input = try AlchemySampleReadback.AdditiveInput(sample, project: projectURL, library: library)
                    analyzing = id
                    let analysis: AlchemyNative.AnalysisMode = mode == "additive_spectral" ? .combined :
                        (mode == "spectral" ? .spectral : .additive)
                    try await native.importAnalysis(input, source: id, mode: analysis, formant: request.formantAnalysis, directImport: true)
                    extras["formant_analysis"] = request.formantAnalysis ?? true
                    break
                }
                try expected.importSample(url: sample.url, frames: sample.frames, source: id, mode: mode)
                let imported = try AlchemySampleExpectation.withVerifiedInput(sample) {
                    try AlchemySampleReadback.observe(expected, exportedAt: nil, project: projectURL)
                }
                expectedSamples = try expectedSamples.adding(id, observed: AlchemySampleExpectation(imported))
                expected = imported.patch
                try await native.load(expected, named: "Conductor Edit", samples: expectedSamples, inputs: [sample])
            case "edit_alchemy_patch":
                if layerEdit {
                    guard before.snapshot != expected.snapshot else { break }
                    if before.layeredCombinedSources.count == 2,
                       let pair = AlchemySampleReadback.ProjectPair(initial, project: projectURL) {
                        let original = try pair.originalPatch(for: expected, project: projectURL)
                        guard try original.combinedRecipe(library: library, project: projectURL)?.first != nil
                        else { throw AlchemySampleReadback.Failure.layout }
                        let selected = try AlchemySampleReadback.observe(original, exportedAt: nil, project: projectURL)
                        expectedSamples = AlchemySampleExpectation(selected)
                        pairLoad = (pair, expected.snapshot, original)
                        try await native.load(original, named: "Conductor Edit", samples: expectedSamples)
                        break
                    }
                    let phase = "source.a.oscillator.phase"
                    if let synthesis, let enabled = expected.fields["source.\(synthesis).formant.synthesis.enabled"]?.decoded as? Bool {
                        try await native.editAnalysisLayer(.synthesis(synthesis, enabled), combinedSource: before.combinedSource)
                    } else if sliderEdit {
                        let changes = try before.analysisSliders(to: expected, keys: Set(request.changes.keys))
                        try await native.editAnalysisLayer(.sliders(changes), combinedSource: before.combinedSource)
                    } else if let analysisLayer,
                              let enabled = expected.fields["source.\(analysisLayer).enabled"]?.decoded as? Bool {
                        try await native.editAnalysisLayer(.enabled(analysisLayer, enabled))
                    } else if request.changes[phase] != nil,
                       let prior = before.fields[phase]?.decoded as? Double,
                       let target = expected.fields[phase]?.decoded as? Double {
                        try await native.editAnalysisLayer(.phase(from: Int((prior * 10000).rounded()),
                                                           to: Int((target * 10000).rounded())))
                    } else if request.changes["source.a.enabled"] != nil,
                              let enabled = expected.fields["source.a.enabled"]?.decoded as? Bool {
                        try await native.editAnalysisLayer(.enabled("a", enabled))
                    } else { throw AlchemyNative.Failure.unavailable("layer_edit") }
                    break
                }
                try AlchemySampleReadback.validateAnalysisCandidate(expected, project: projectURL)
                try expectedSamples.verifyOriginals(expected, project: projectURL)
                if before.snapshot != expected.snapshot { try await native.load(expected, named: "Conductor Edit", samples: expectedSamples) }
            default: break
            }
            if !recorded && (native.submitted || saved) {
                await recordClaimedWriteBoundary(traceID)
                recorded = true
            }
            if native.submitted {
                if analyzing != nil, let sample {
                    // A missing or incomplete zone in the subsequent independent
                    // export is uncertain, never a reason to repeat the import.
                    try await Task.sleep(for: .seconds(3))
                    try AlchemySampleExpectation.withVerifiedInput(sample) {}
                }
                // A single import may publish only its own source. Only
                // validated whole-patch loads can replace multiple analyses.
                let publishAll = portable == nil && pairLoad == nil && analyzing == nil && command != "initialize_alchemy" && installed == nil && !layerEdit
                let publications: Set<String> = publishAll ? expected.managedAnalysisSources : Set([analyzing].compactMap { $0 })
                let after = try await native.readback(publishingAnalysisFor: publications,
                                                      reloading: publishAll && expected.hasAnalysis ? expected : nil)
                observation = after.patch
                observedDigest = after.sampleDigest
                observedAdditive = after.additiveExports
                observedCompanions = after.companions
                observedIdentities = after.spectralIdentities
                sourceDigests = after.sourceDigests
                if command == "initialize_alchemy" {
                    guard observation.isInitialized else { throw AlchemyNative.Failure.unavailable("initialization_changed") }
                } else if let installed {
                    guard installed.matches(after),
                          !request.keepControlsView || installed.controlsRecallSound == observation.soundFingerprint else {
                        throw AlchemyNative.Failure.unavailable("factory_readback_mismatch")
                    }
                } else if let factory {
                    guard observation.snapshot == factory.snapshot, after.sampleDigest == nil else {
                        throw AlchemyNative.Failure.unavailable("factory_readback_mismatch")
                    }
                } else if let portable {
                    try portable.verify(after, project: projectURL)
                    try expectedSamples.verifyOriginals(expected, project: projectURL)
                    extras["recall_method"] = "portable_analysis_pair"
                } else if let (pair, snapshot, original) = pairLoad {
                    try pair.verify(after, snapshot: snapshot)
                    try expectedSamples.verifyOriginals(original, project: projectURL)
                    extras["recall_method"] = "project_analysis_pair"
                } else if let analyzing, let sample {
                    // Pin all prior source identities independently of the
                    // parameter comparison, including otherwise silent peers.
                    _ = try AlchemySampleExpectation(importBase).adding(analyzing, observed: AlchemySampleExpectation(after))
                    guard after.sampleDigest != nil,
                          observation.verifiesAdditiveImport(from: importBase.patch, source: analyzing, sample: sample,
                                                            project: projectURL, spectral: spectralReplay || args["mode"] == "spectral",
                                                            combined: (combinedRecall != nil && !spectralReplay) || args["mode"] == "additive_spectral",
                                                            formant: combinedRecall?.formant ?? request.formantAnalysis ?? true)
                    else { throw AlchemyNative.Failure.unavailable("analysis_unverified") }
                    if let recipe = combinedRecall {
                        guard observation.snapshot == recipe.importedSnapshot, let preset else {
                            throw AlchemyNative.Failure.unavailable("analysis_import_mismatch")
                        }
                        try expectedSamples.verify(AlchemySampleExpectation(after))
                        if !recipe.steps.isEmpty {
                            try await native.withAnalysisControls { controls in
                                for step in recipe.steps {
                                    guard try library.load(id: preset.id).data == preset.data,
                                          await targetRegistry.resolve(reference) != nil,
                                          await targetRegistry.resolveCurrentProject(.init(rawValue: project)) != nil,
                                          native.holdsTarget() else { throw AlchemyNative.Failure.unavailable("target_changed") }
                                    try expectedSamples.verifyOriginals(expected, project: projectURL)
                                    switch step.action {
                                    case .synthesis(let id): try await controls.apply(.synthesis(id, true))
                                    case .sliders(let changes): try await controls.apply(.sliders(changes))
                                    case .phase(let ticks): try await controls.apply(.phase(from: 10000, to: ticks))
                                    case .disable(let id): try await controls.apply(.enabled(id, false))
                                    }
                                    let current = try await native.readback()
                                    guard current.patch.snapshot == step.snapshot,
                                          current.companions.retains(observedCompanions),
                                          current.spectralIdentities == after.spectralIdentities else {
                                        throw AlchemyNative.Failure.unavailable("layer_recall_mismatch")
                                    }
                                    try expectedSamples.verify(AlchemySampleExpectation(current))
                                    observation = current.patch
                                    observedDigest = current.sampleDigest
                                    observedCompanions = current.companions
                                    sourceDigests = current.sourceDigests
                                }
                            }
                        }
                        guard observation.snapshot == expected.snapshot,
                              try library.load(id: preset.id).data == preset.data else {
                            throw AlchemyNative.Failure.unavailable("analysis_reload_mismatch")
                        }
                        try expectedSamples.verifyOriginals(expected, project: projectURL)
                    }
                } else if layerEdit {
                    guard observation.snapshot == expected.snapshot,
                          initial.additiveExports == after.additiveExports,
                          after.companions.retains(initial.companions),
                          initial.spectralIdentities == after.spectralIdentities else {
                        throw AlchemyNative.Failure.unavailable("layer_readback_changed")
                    }
                    try expectedSamples.verify(AlchemySampleExpectation(after))
                } else if expected.hasAnalysis {
                    guard AlchemySampleReadback.verifiesAnalysisReload(expected: expected, observed: observation,
                                                                      project: projectURL) else {
                        throw AlchemyNative.Failure.unavailable("analysis_reload_mismatch")
                    }
                    try expectedSamples.verifyOriginals(expected, project: projectURL)
                } else {
                    let predicted = command == "edit_alchemy_patch"
                        ? try expected.expectedTransformSelection(from: before, keys: Set(request.changes.keys))
                        : expected
                    guard AlchemySampleReadback.matches(after, expected: predicted,
                                                        digest: expectedSamples.aggregate, project: projectURL) else {
                        throw AlchemySampleReadback.SettingMismatch(before: before, expected: predicted,
                            actual: observation, expectedDigest: expectedSamples.aggregate, observedDigest: after.sampleDigest)
                    }
                    try expectedSamples.verify(AlchemySampleExpectation(after))
                }
                if let preset { try library.requireCurrent(preset) }
                if !publications.isEmpty {
                    try AlchemySampleExpectation(after).verifyOriginals(observation, project: projectURL)
                }
                if !mapped.isEmpty { try AlchemySampleExpectation.withVerifiedInputs(mapped[...]) {} }
                if let sample {
                    let current = try library.sample(path: sample.url.path)
                    guard current.revision == sample.revision, current.sha256 == sample.sha256 else {
                        throw AlchemyNative.Failure.unavailable("sample_changed")
                    }
                }
            }
            guard await targetRegistry.resolve(reference) != nil,
                  await targetRegistry.resolveCurrentProject(.init(rawValue: project)) != nil,
                  native.holdsTarget() else { throw AlchemyNative.Failure.unavailable("target_changed") }
            if request.includeControls {
                let original = try native.presetName()
                let page = try await native.controlsInventory(revealing: request.controlsRow)
                if let row = request.controlsRow { extras["controls_row"] = row }
                extras["controls_view"] = page.rows
                extras["controls_scope"] = "visible_rows"
                extras["controls_total"] = page.total
                extras["controls_complete"] = page.rows.count == page.total
                guard native.holdsTarget(), try native.presetName() == original else {
                    throw AlchemyNative.Failure.unavailable("controls_preset_changed")
                }
            }
            let setting = try native.presetName()
            if let installed, setting != installed.settingName {
                throw AlchemyNative.Failure.unavailable("loaded_setting_name")
            }
            let finalLayout = try native.measuredLayout()
            if request.keepControlsView {
                guard finalLayout.title == "Controls" else {
                    throw AlchemyNative.Failure.unavailable("controls_recall_view")
                }
                extras["recall_method"] = "factory_controls_view"
                extras["required_reopen_view"] = "controls"
            }
            let openingMode = before.savedSettings["GuiMode"]
            let finalMode = observation.savedSettings["GuiMode"]
            let preserved = openingLayout == finalLayout &&
                (openingLayout.title == "Controls" || openingMode == finalMode)
            extras["editor_layout_before"] = openingLayout.report(guiMode: openingMode)
            extras["editor_layout"] = finalLayout.report(guiMode: finalMode)
            extras["editor_layout_preserved"] = preserved
            if request.close {
                guard await native.close() else { throw AlchemyNative.Failure.unavailable("close_unverified") }
            }
            guard host.matches(physical.runtime.logicProPID()) else { throw AlchemyNative.Failure.unavailable("instrument_host") }
            let id = "alc_" + UUID().uuidString.lowercased()
            var result = observation.report()
            let switched = before.snapshot == observation.snapshot ? nil : analysisLayer
            result.merge(observation.layeredRenderEvidence(afterEnabling: switched)) { _, current in current }
            if !observedAdditive.isEmpty { result["additive_reencoded_sha256_by_source"] = observedAdditive }
            if !observedIdentities.isEmpty {
                result["spectral_analysis_by_source"] = observedIdentities.mapValues(\.report)
                if observedIdentities.count == 1, let identity = observedIdentities.values.first {
                    result["packaged_analysis_sha256"] = identity.packaged
                    result["fresh_analysis_sha256"] = identity.fresh
                }
                result["analysis_identity"] = "fresh_spectral_export"
                result["prior_analysis_equivalence"] = "unverified"
            }
            result["sample_digest"] = observedDigest
            result["source_digests"] = sourceDigests
            result.merge(extras) { _, value in value }
            let restoredUI = !request.close && preserved && native.restoredExistingEditor(openingLayout)
            result.merge([
                "operation": operation, "state": "A", "verified": true, "success": true,
                "write_attempted": native.submitted || saved, "changed": before.snapshot != observation.snapshot,
                "instrument": "Alchemy", "profile": "logic13.alchemy.acp.v166", "preset": setting,
                "snapshot_hash": observation.snapshot, "instrument_ref": id, "project_ref": project, "target_ref": track,
                "editor_opened": native.openedEditor, "editor_closed": request.close, "editor_retained": !request.close,
                "ui_restored": restoredUI,
                "verify_source": "native_alchemy_save_copy",
            ]) { _, value in value }
            let next: AlchemySession.Binding? = request.close ? nil : .init(
                project: project, track: track, host: host, instrument: id, slot: slot.group,
                snapshot: observation.snapshot, sampleDigest: observedDigest,
                projectPair: command == "initialize_alchemy" ? .init(initial, project: projectURL) : nil,
                additiveExports: observedAdditive, companions: observedCompanions, spectralIdentities: observedIdentities
            )
            return try finishAlchemyResponse(result, host: host, currentPID: { physical.runtime.logicProPID() },
                peerLayoutsCurrent: { native.peers.allSatisfy { $0.layoutRestored(ax: native.runtime.ax) } },
                targetCurrent: {
                    if request.close { return native.confirmedClosed() }
                    return native.holdsTarget() && (try? native.presetName())?.utf8.elementsEqual(setting.utf8) == true
                        && (try? native.measuredLayout()) == finalLayout && native.holdsTarget()
                        && (!restoredUI || native.originalFocusRestored)
                }) {
                AlchemySession.current = next
            }
        } catch {
            let attempted = saved || source?.submitted == true || (error as? AlchemyLibrary.Failure) == .unverified
            if attempted && !recorded { await recordClaimedWriteBoundary(traceID) }
            if host.exited {
                AlchemySession.current = nil
                return alchemyHostExit(operation: operation, attempted: attempted)
            }
            let restored: Bool
            if let source {
                if source.openedEditor {
                    // The original layout had no editor. Verify the close and the prior focus.
                    restored = source.panelRestored ? await source.closeAfterFailedOpen() : false
                } else {
                    restored = source.restoredExistingEditor(originalLayout)
                }
            } else {
                restored = (error as? AlchemyNative.AcquisitionFailure)?.uiRestored ?? !acquisitionStarted
            }
            // Closing can suspend while Logic exits. A successful close of
            // the old window cannot establish restoration in a new host.
            if host.exited {
                AlchemySession.current = nil
                return alchemyHostExit(operation: operation, attempted: attempted)
            }
            let reason: String
            if case AlchemyNative.Failure.unavailable(let key) = error { reason = key }
            else if error is AlchemySampleReadback.SettingMismatch { reason = "native_setting_mismatch" }
            else if let failure = error as? AlchemySampleReadback.Failure { reason = failure.rawValue }
            else if let failure = error as? AlchemyLibrary.Failure { reason = failure.rawValue }
            else if let failure = error as? AlchemyNative.AcquisitionFailure { reason = failure.reason }
            else if let failure = error as? AlchemyPatch.Failure { reason = String(describing: failure) }
            else { reason = "alchemy_observation_unavailable" }
            if attempted {
                var failure: [String: Any] = [
                    "operation": operation, "state": "B", "success": false, "verified": false, "write_attempted": true,
                    "ui_restored": restored, "safe_to_retry": false, "reason": reason,
                    "hint": "Inspect the setting and read fresh state before taking any further action.",
                ]
                if let mismatch = error as? AlchemySampleReadback.SettingMismatch {
                    failure["immediate_readback"] = mismatch.report
                }
                let result = toolTextResult(ResourceHandlers.encodeJSONObject(failure))
                return finishAlchemyFailure(result, host: host, operation: operation, attempted: true)
            }
            if error is AlchemyPatch.Failure {
                return refuse(.invalidParams, "Check the patch layout, available controls, units and supported choices.",
                              reason: reason, restored: restored)
            }
            return refuse(.readbackUnavailable,
                          "Check the Alchemy editor and preset. Keep Logic stopped, with one unlinked editor and no other dialogs.",
                          reason: reason, restored: restored)
        }
    }

    nonisolated private static func resolveAlchemyTrack(_ params: [String: Value], registry: TargetRegistry?,
                                                       cache: StateCache, operation: String) async -> TargetRefResolver.Outcome {
        await TargetRefResolver.resolveMutationIndex(params, targetRegistry: registry, cache: cache,
            operation: operation, invalidIndexResult: toolInvalidParamsResult("A track target_ref is required."))
    }
}
