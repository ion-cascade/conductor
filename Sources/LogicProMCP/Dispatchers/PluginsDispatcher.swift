import Foundation
import MCP

/// Global serialization gate for verified mutating ops (R14): AX UI state is a
/// shared resource, so at most one editor-acquiring read/write/insert may be in flight
/// server-wide. A second concurrent request is refused with State C
/// `verified_op_in_progress` (`safe_to_retry:true`) rather than interleaving.
/// `get_inventory` is non-mutating and is NOT gated.
final class VerifiedOpGate: @unchecked Sendable {
    static let shared = VerifiedOpGate()
    private let lock = NSLock()
    private var inProgress = false

    /// Try to acquire the gate. Returns false if a verified op is already
    /// running. The caller MUST call `release()` when done (use defer).
    func tryAcquire() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if inProgress { return false }
        inProgress = true
        return true
    }

    func release() {
        lock.lock()
        inProgress = false
        lock.unlock()
    }
}

/// A single release for one acquired existing gate, including terminal/defer
/// paths. A later request's gate must never be released by an old defer.
final class VerifiedPluginSagaLease: @unchecked Sendable {
    private let lock = NSLock()
    private let gate: VerifiedOpGate
    private var active = true
    private var closing = false
    private var workers = 0
    init?(gate: VerifiedOpGate) {
        guard gate.tryAcquire() else { return nil }
        self.gate = gate
    }
    func matches(_ other: VerifiedOpGate) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return active && !closing && gate === other
    }
    func beginWorker() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard active, !closing else { return false }
        workers += 1
        return true
    }
    func endWorker() {
        lock.lock(); defer { lock.unlock() }
        workers -= 1
        if closing && workers == 0 && active { active = false; gate.release() }
    }
    func release() {
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        // A deadline can return before an inner AX worker exits. Close admission
        // immediately, but retain the actual gate until that worker unwinds.
        closing = true
        if workers == 0 { active = false; gate.release() }
    }
}

/// `logic_plugins` — verified plugin apply-back surface (R16 Plane 1).
///
/// Commands: get_inventory, get_host_parameter_manifest, get_param_verified, get_channel_eq_state_verified, set_param_verified, set_eq_band_verified,
/// insert_verified. The dispatcher
/// validates/normalizes input then routes through `ChannelRouter` to the
/// AX-only verified operations (`plugin.*`). Verified ops never fall back
/// (router chain is `[.accessibility]` alone) so a State C is always the honest
/// AX result.
struct PluginsDispatcher: OperationTraceDispatching {
    // An internal Saga scope holds the same gate across its complete before-set,
    // forward writes and compensation. No client-supplied lease is accepted.
    @TaskLocal static var sagaLease: VerifiedPluginSagaLease?
    // Keeps dispatcher cases auditable against the registry so fallback cannot bypass strict validation.
    static let handledCommands: Set<String> = OperationRegistry.commands(for: .logicPlugins)

    static let tool = commandTool(
        name: "logic_plugins",
        description: "Alchemy on English Logic 13.0.1. Use get_alchemy_state with include_controls=true for visible Controls rows or controls_row for the page containing a zero-based row. Conductor restores the prior position. Check controls_total and controls_complete for coverage. Rows are observations only. list_alchemy_presets accepts query, offset and limit. Select one uniquely named Alchemy track with its Inspector visible. get_alchemy_state uses project_ref and target_ref. Set open_editor:true to open the unlinked editor, or close_editor:true to finish. Reads use Save A Copy As and return native parameters, units and choices. Pass fresh instrument_ref and expected_snapshot from snapshot_hash for every write. initialize_alchemy needs confirmed:true. edit_alchemy_patch takes a changes object keyed by parameter ID. Set close_editor:true on the final Alchemy write to close after verified readback. To resize one sequence, set changes.resize_steps to a returned prefix such as sequencer.1.steps or arp.pattern.1 and supply every row under that prefix at the same new length (1–128). Within changes, insert_modulators can increase lfo, envelope and sequencer counts to requested totals up to 16. load_alchemy_preset takes preset_id. For keep_controls_view_after_initialize only, set keep_controls_view:true. Keep Controls selected when saving and reopening. Switching to Editor can clear the loop crossfade. save_alchemy_patch takes a new name. For a single spectral or combined source rewritten on reopen, pass expected_packaged_analysis_sha256 only to save current settings with the verified original analysis. Check saved_analysis_sha256, retain the preset’s extended attributes, initialize before recall and compare bounces. import_alchemy_audio takes an absolute path under your Music folder, source a–d and mode sampler, granular, additive, spectral or additive_spectral. Initialize before the first analysis. For additive layers, import each WAV into a vacant source before editing other settings. Keep one unlinked editor open. For additive, spectral or additive_spectral, optional formant_analysis selects a boolean for this import. Omit it to require Import Mode Formant on. Set formant_analysis independently on each combined import for A and B. Conductor selects the named source in Logic’s Controls file picker. Save a single combined import before reopening. On B–D, recall also restores A’s phase and enabled state. Initialize again before recall. Retain the analysis files. A fresh spectral export may have a distinct identity after reopening. Check prior_analysis_equivalence before relying on recall. Verify readback before further edits. " +
            "For Alchemy Sampler groups, read round_robin_orders by source. In changes, round_robin takes source and order, an array of all group numbers in playback order starting at 1. An empty array disables rotation. With rotation off, split_group takes the source letter and requires a zone group_index for the new group, starting at 0. merge_groups takes the source letter and returns all zones to group 1. " +
            "Retro Synth Analog: get_retro_synth_state takes a saved project_ref and selected track target_ref and returns \(RetroSynthProfile.parameters.count) native parameters, instrument_ref and snapshot_hash. options_for lists exact supported values for one parameter. Keep its unlinked Controls window open for repeated reads and edits. To prepare a closed window once, call get_retro_synth_state with open_editor:true; it leaves Controls visible and reports editor_opened:true, ui_restored:false and ui_policy_satisfied:true. Use get_retro_synth_state with close_editor:true to finish: it reads the state and closes the bound Controls window, reporting editor_closed:true, editor_retained:false and ui_restored:false. open_editor and close_editor cannot both be true. Without preparation a closed or graphical editor is refused without opening or switching views. initialize_retro_synth additionally requires confirmed:true and runs native Initialize Setting. set_retro_synth_parameter requires fresh instrument_ref, expected_snapshot, param, unit and typed value. Its readback verifies the requested value and preserved peers. Only English Logic 13.0 build 7801, Analog with LP 24dB Lush is qualified. Cutoff uses normalized units, not Hz. ADSR and LFO values use native quantization; LFO Sync and Rate are coupled. The selected uniquely named track, Inspector and stopped foreground project are required. " +
            "On Logic 13, get_preset_verified reads the selected Compressor insert’s Setting using target_ref. set_preset_verified also requires expected_current and path 02 Keyboards/Piano. " + "plan_parameter_changes takes an occupied target_ref and changes:[{param,value,unit}] and returns a read-only requested-supported-subset before-state/diff. Every request is validated before acquisition; unknown/unsupported/missing/extra fields remain visible. Raw B0 readers run under one UI lease with repeated value bookends and separate cleanup receipts. No audio mutation, atomic snapshot, retained plan or application authority. " + "get_param_verified reads one current occupied insert parameter without audio mutation. Inputs: target_ref (ins_...) and param; optional unit, project_ref, track, insert and plugin aliases only corroborate the observed binding. No value, mode, confirmation or caller-supplied project path. Raw units: threshold normalized 0..100 percentage, Channel EQ raw_ax_value, limiter_on/auto_release boolean. Compressor ratio, knee, attack, release, and makeup are read-only: raw_ax_value plus verbatim observed_display; none grants a write method. Compressor circuit_type, auto_gain, and distortion are read-only current strings; they neither open the popups nor grant write methods or complete choice lists. observed_display is verbatim, not an inferred conversion. Reads can acquire an editor and temporarily change views; data and UI cleanup outcomes are reported separately. " +
            "get_host_parameter_manifest reads every observed Controls-view row for one occupied target_ref. expected_build_fingerprint is required but explicitly reported as caller_expected_unverified because Logic's measured AX tree exposes no trusted build identifier. The manifest is read-only and unapproved; unreadable, unsupported and refused rows stay visible and never become write qualification. " +
            "get_channel_eq_state_verified reads the current referenced Channel EQ insert's eight bands in one owned Controls-view acquisition. Required target_ref; optional project_ref, track, insert, plugin aliases and project_expected_path only corroborate that binding. No param, unit, value, mode or confirmation. Returns frequency/gain/Q raw_ax_value with actual host displays, Cut slope host_choice_text, separate Boolean band enable and plugin bypass observations. Missing/unstable required data is partial, never an invented zero or complete state. Stable bookends are not an atomic snapshot; editor/view acquisition and cleanup are reported separately. " +
            "get_sidechain_verified reads an occupied Compressor target_ref and its native bus choices. set_sidechain_verified takes the same reference, source and expected_current from the prior read. " +
            "set_bypass_verified sets a stock insert’s bypass state in the Logic 13 Mixer using an occupied target_ref and Boolean expected_current and bypassed values. " +
            "Verified plugin apply-back for Logic Pro (logic_plugins.*). Commands: \(handledCommands.sorted().joined(separator: ", ")). Unlike legacy logic_mixer.set_plugin_param (Scripter, unverified State B), this surface identifies the target track/insert/plugin/param via AX, writes, and reads back — State A only when the observed value matches within tolerance. get_inventory -> { track: Int (required, >= 0), reveal_mixer?: Bool (default false) } reads without UI actuation by default. Explicit reveal requires a positively observable non-modal Logic window; unknown windows never authorize a menu click or fallback key. Binding refusals include binding_refusal_reason and binding_refusal_header_index. It returns a drift-safe insert chain (physical slot index, read_status ok|empty|unreadable, complete). set_param_verified -> { track: Int, insert: Int, plugin: canonical logic.stock.* id or alias, param: key (e.g. gain_db), value: Float, unit: String, mode: \"duplicate_applyback\", project_expected_path: String (required) }. set_eq_band_verified -> { track: Int, insert: Int, band: String (e.g. Peak 1), parameter: String (e.g. Frequency), value: Float, unit: raw_ax_value|Hz|dB|Q, mode: \"duplicate_applyback\", project_expected_path: String (required) }. Engineering-unit Channel EQ requests are checked against Logic's AXValueDescription; no Hz-to-raw mapping is used. insert_verified -> { track: Int, insert: Int, plugin: Gain|Channel EQ|Compressor, mode: \"duplicate_applyback\", project_expected_path: String (required), expected_name: String }. PRD-007 index binding: insert_verified is `corroborated` — a bare `track` index is REFUSED with index_binding_corroboration_required; supply expected_name (the track name you expect at that index, corroborated against the live header and required to be unique across the surface) or a target_ref instead; expected_name + target_ref together is invalid_params; every binding failure is pre-write with write_attempted:false and takes no verified-op gate. mode confirmed_live is not supported in Release 1 (State C unsupported_mode). ADR-002 (on by default; disable with LOGIC_MCP_ADR002_TARGET_REF=0): set_param_verified, set_eq_band_verified, and insert_verified ALSO accept a session-stable { target_ref: String } from logic://tracks (trk_…) or logic_plugins.get_inventory (ins_…); plugin-insert refs resolve track and physical insert, and explicit track/insert values must agree when supplied or the op fails closed (stale_target_reference); when the kill-switch is set, any supplied target_ref fails closed with target_ref_unavailable; omit target_ref to use explicit selectors.",
        commandDescription: "Verified plugin command to execute"
    )

    static func handle(
        // The server-wide verified-op gate (R14). Production always takes `.shared`. Tests pass a gate
        // of their own, so no suite holds or releases the one another suite's dispatch takes (#1104).
        verifiedGate: VerifiedOpGate = .shared,
        command: String,
        params: [String: Value],
        router: ChannelRouter,
        cache: StateCache,
        targetRegistry: TargetRegistry? = nil,
        // PRD-007 — live AX track-header scan for `insert_verified`'s index-path
        // corroboration. The verified plugin surface historically passed nil to
        // the resolver and did its F1 identity cross-check INSIDE the AX write
        // (via `expected_track_name`), which is unreachable on the bare-index
        // path and cannot see across tracks to detect a duplicate name. The
        // ratchet needs a pre-write, dispatcher-side check with a typed
        // fail-closed shape, so the scan is threaded in here the way
        // TrackDispatcher already does. Nil by default: the deterministic suite
        // never touches live AX; production wires the real reader at the
        // dispatch chokepoint.
        liveTrackNames: (@Sendable () -> [Int: String]?)? = nil
    ) async -> CallTool.Result {
        // Instruments validate their closed typed input before resolving either
        // reference. Legacy insert routes retain their shared binding guards.
        let instrumentCommand = AlchemyRequest.commands.contains(command) || ["get_retro_synth_state", "initialize_retro_synth", "set_retro_synth_parameter"].contains(command)
        if !instrumentCommand {
            if let projectFailure = await TargetRefResolver.validateProjectReference(
                params,
                targetRegistry: targetRegistry,
                operation: "plugin.\(command)"
            ) {
                return projectFailure
            }

            // PRD-007: reject two competing bindings BEFORE ref resolution, so a
            // stale ref cannot mask the caller's actual mistake.
            if let conflict = IndexBindingGuard.conflictingBindingFailure(
                policy: indexBindingPolicy(for: command),
                operation: "logic_plugins.\(command)",
                params: params
            ) {
                return conflict
            }
        }

        switch command {
        case "get_alchemy_state", "list_alchemy_presets", "initialize_alchemy", "edit_alchemy_patch",
             "load_alchemy_preset", "save_alchemy_patch", "import_alchemy_audio":
            let writing = !AlchemyRequest.reads.contains(command)
            let trace = writing ? await startTraceIfEnabled(command: command) : nil
            let result = await alchemy(command: command, params: params, cache: cache, targetRegistry: targetRegistry,
                                       gate: verifiedGate, liveTrackNames: liveTrackNames, traceID: trace)
            return await finalizeTrace(result, traceID: trace)

        case "get_retro_synth_state", "initialize_retro_synth", "set_retro_synth_parameter":
            let writing = command != "get_retro_synth_state"
            let traceID = writing ? await startTraceIfEnabled(command: command) : nil
            let result = await withWriteBoundaryArmed(traceID) {
                await retroSynth(command: command, params: params, cache: cache,
                    targetRegistry: targetRegistry, gate: verifiedGate,
                    liveTrackNames: liveTrackNames, traceID: traceID)
            }
            return await finalizeTrace(result, traceID: traceID)

        case "get_gain_automation", "set_gain_automation_point":
            let operation = "logic_plugins.\(command)"
            let routed = "plugin.\(command)"
            let writing = command == "set_gain_automation_point"
            guard let reference = nonEmptyString(params, "target_ref") else {
                return toolInvalidParamsResult("Use an occupied Gain insert reference from get_inventory.")
            }
            var arguments: [String: String] = [:]
            if writing {
                guard let position = nonEmptyString(params, "position"),
                      case .int(let expected) = params["expected_current"],
                      case .int(let value) = params["value"] else {
                    return toolInvalidParamsResult("Supply the exact point position, expected_current and value.")
                }
                arguments = ["position": position, "expected_current": String(expected), "value": String(value)]
            }
            let automationArguments = arguments
            let traceID = writing ? await startTraceIfEnabled(command: command) : nil
            let result = await runVerified(operation: routed, gate: verifiedGate) {
                switch await TargetRefResolver.resolveMutationIndex(params, targetRegistry: targetRegistry,
                    cache: cache, operation: operation, indexKeys: ["track"],
                    invalidIndexResult: toolInvalidParamsResult("Use a current Gain insert reference."),
                    acceptedKinds: [.pluginInsert]) {
                case .failure(let failure):
                    return failure
                case .success(let resolved):
                    guard let registry = targetRegistry, let binding = resolved.binding,
                          let path = await registry.currentProjectIdentity?.projectFilePath,
                          binding.pluginInsertIndex == 3,
                          TargetRefResolver.pluginInsertIdentity(from: binding) == "logic.stock.effect.gain" else {
                        return TargetRefResolver.staleTargetReferenceResult(reference, operation: operation)
                    }
                    var bound = automationArguments
                    bound["track"] = String(resolved.index)
                    bound["expected_track_name"] = binding.descriptor.trackName
                    bound["expected_plugin_identity"] = "logic.stock.effect.gain"
                    bound["insert"] = "3"
                    bound["project_expected_path"] = path
                    let routeArguments = bound
                    let response = await withWriteBoundaryArmed(traceID) {
                        await router.route(operation: routed, params: routeArguments)
                    }
                    return TargetRefResolver.addEvidence(resolved.reference,
                        fingerprint: binding.observedFingerprint, to: toolTextResult(response))
                }
            }
            return await finalizeTrace(result, traceID: traceID)

        case "get_host_parameter_manifest":
            let operation = "logic_plugins.get_host_parameter_manifest"
            let allowed = OperationRegistry.spec(tool: "logic_plugins", command: command)?.allowedParams ?? []
            guard params.keys.allSatisfy({ allowed.contains($0) || $0 == "command" }),
                  nonEmptyString(params, "target_ref") != nil,
                  let buildFingerprint = nonEmptyString(params, "expected_build_fingerprint"),
                  ["track", "insert"].allSatisfy({
                      switch params[$0] {
                      case nil: return true
                      case .int(let value): return value >= 0
                      case .double(let value): return value.isFinite && value >= 0 && Int(exactly: value) != nil
                      default: return false
                      }
                  }),
                  ["plugin", "plugin_id", "plugin_name"].allSatisfy({
                      params[$0] == nil || nonEmptyString(params, $0) != nil
                  }) else {
                return toolInvalidParamsResult(
                    "get_host_parameter_manifest requires an occupied insert target_ref and non-empty expected_build_fingerprint; it accepts no write inputs"
                )
            }
            return await runVerified(operation: "plugin.get_host_parameter_manifest", gate: verifiedGate) {
                switch await TargetRefResolver.resolveMutationIndex(
                    params,
                    targetRegistry: targetRegistry,
                    cache: cache,
                    operation: operation,
                    indexKeys: ["track"],
                    invalidIndexResult: toolInvalidParamsResult("get_host_parameter_manifest requires target_ref"),
                    acceptedKinds: [.pluginInsert]
                ) {
                case .failure(let result):
                    return result
                case .success(let resolved):
                    guard let targetRegistry,
                          let binding = resolved.binding,
                          let project = await targetRegistry.currentProjectIdentity,
                          let projectPath = project.projectFilePath,
                          let plugin = TargetRefResolver.pluginInsertIdentity(from: binding),
                          !plugin.isEmpty else {
                        return TargetRefResolver.staleTargetReferenceResult(
                            params["target_ref"]?.stringValue,
                            operation: operation
                        )
                    }
                    var readParams = [
                        "track": String(resolved.index),
                        "plugin": plugin,
                        "expected_build_fingerprint": buildFingerprint,
                        "project_expected_path": projectPath,
                        "expected_track_name": binding.descriptor.trackName,
                    ]
                    for key in ["plugin", "plugin_id", "plugin_name"] {
                        if let requested = nonEmptyString(params, key),
                           (VerifiedPluginCatalog.canonicalPluginID(from: requested) ?? requested)
                            != (VerifiedPluginCatalog.canonicalPluginID(from: plugin) ?? plugin) {
                            return TargetRefResolver.staleTargetReferenceResult(
                                params["target_ref"]?.stringValue,
                                operation: operation
                            )
                        }
                    }
                    if let failure = applyPluginInsertBinding(
                        resolved,
                        params: params,
                        writeParams: &readParams,
                        operation: operation
                    ) {
                        return failure
                    }
                    let result = await router.route(
                        operation: "plugin.get_host_parameter_manifest",
                        params: readParams
                    )
                    guard !Task.isCancelled,
                          await targetRegistry.resolve(binding.reference) != nil,
                          await targetRegistry.currentProjectIdentity == project else {
                        return toolTextResult(AccessibilityChannel.parameterReadContextFailure(
                            result,
                            error: .staleTargetReference,
                            operation: operation
                        ))
                    }
                    return TargetRefResolver.addEvidence(
                        resolved.reference,
                        fingerprint: binding.observedFingerprint,
                        to: toolTextResult(result)
                    )
                }
            }

        case "get_param_verified", "get_channel_eq_state_verified", "plan_parameter_changes",
             "get_preset_verified", "set_preset_verified", "set_bypass_verified",
             "get_sidechain_verified", "set_sidechain_verified":
            // Reads need the same editor/view custody as writes, but never arm a write boundary.
            let wholeEQState = command == "get_channel_eq_state_verified"
            let parameterPlan = command == "plan_parameter_changes"
            let presetWrite = command == "set_preset_verified"
            let presetRead = command == "get_preset_verified"
            let bypassWrite = command == "set_bypass_verified"
            let sidechainWrite = command == "set_sidechain_verified"
            let sidechainRead = command == "get_sidechain_verified"
            let operation = "logic_plugins.\(command)"
            let allowed = OperationRegistry.spec(tool: "logic_plugins", command: command)?.allowedParams ?? []
            guard params.keys.allSatisfy({ allowed.contains($0) || $0 == "command" }),
                  nonEmptyString(params, "target_ref") != nil,
                  wholeEQState || parameterPlan || presetRead || presetWrite || bypassWrite || sidechainRead || sidechainWrite || nonEmptyString(params, "param") != nil,
                  !presetWrite || (nonEmptyString(params, "path") != nil && nonEmptyString(params, "expected_current") != nil),
                  !bypassWrite || (params["bypassed"]?.boolValue != nil && params["expected_current"]?.boolValue != nil),
                  !sidechainWrite || (nonEmptyString(params, "source") != nil && nonEmptyString(params, "expected_current") != nil),
                  !parameterPlan || !(params["changes"]?.arrayValue?.isEmpty ?? true),
                  ["track", "insert"].allSatisfy({
                      switch params[$0] {
                      case nil: return true
                      case .int(let value): return value >= 0
                      case .double(let value): return value.isFinite && value >= 0 && Int(exactly: value) != nil
                      default: return false
                      }
                  }),
                  ["unit", "plugin", "plugin_id", "plugin_name", "project_expected_path"].allSatisfy({
                      params[$0] == nil || nonEmptyString(params, $0) != nil
                  }) else {
                if sidechainWrite {
                    return toolInvalidParamsResult("set_sidechain_verified requires an occupied Compressor target_ref, source and expected_current.")
                }
                return toolInvalidParamsResult(bypassWrite ? "set_bypass_verified requires an occupied insert target_ref and Boolean bypassed and expected_current." : "\(command) requires an occupied insert target_ref; scalar reads also require a named param. No value, mode or confirmation is accepted")
            }
            let writing = presetWrite || bypassWrite || sidechainWrite
            let traceID = await startTraceIfEnabled(command: command)
            let response = await runVerified(operation: "plugin.\(command)", gate: verifiedGate) {
                switch await TargetRefResolver.resolveMutationIndex(
                    params, targetRegistry: targetRegistry, cache: cache, operation: operation,
                    indexKeys: ["track"],
                    invalidIndexResult: toolInvalidParamsResult("get_param_verified requires target_ref"),
                    acceptedKinds: [.pluginInsert]
                ) {
                case .failure(let result): return result
                case .success(let resolved):
                    guard let targetRegistry, let binding = resolved.binding,
                          let project = await targetRegistry.currentProjectIdentity,
                          let projectPath = project.projectFilePath,
                          let plugin = TargetRefResolver.pluginInsertIdentity(from: binding), !plugin.isEmpty else {
                        return TargetRefResolver.staleTargetReferenceResult(params["target_ref"]?.stringValue, operation: operation)
                    }
                    if wholeEQState, plugin != "logic.stock.effect.channel_eq" {
                        return TargetRefResolver.staleTargetReferenceResult(params["target_ref"]?.stringValue, operation: operation)
                    }
                    if let expectedPath = nonEmptyString(params, "project_expected_path"),
                       !AppleScriptChannel.projectPathsMatch(expectedPath, projectPath) {
                        return toolTextResult(.error(HonestContract.encodeV2StateC(
                            error: .projectIdentityMismatch,
                            extras: ["operation": operation, "write_attempted": false]
                        )))
                    }
                    var readParams = [
                        "track": String(resolved.index), "plugin": plugin,
                        "project_expected_path": projectPath, "expected_track_name": binding.descriptor.trackName,
                    ]
                    if let param = nonEmptyString(params, "param") { readParams["param"] = param }
                    if let unit = nonEmptyString(params, "unit") { readParams["unit"] = unit }
                    if bypassWrite, let bypassed = params["bypassed"]?.boolValue,
                       let expected = params["expected_current"]?.boolValue {
                        readParams["bypassed"] = String(bypassed)
                        readParams["expected_current"] = String(expected)
                    }
                    if sidechainWrite {
                        readParams["source"] = nonEmptyString(params, "source")
                        readParams["expected_current"] = nonEmptyString(params, "expected_current")
                    }
                    if presetWrite {
                        readParams["path"] = nonEmptyString(params, "path")
                        readParams["expected_current"] = nonEmptyString(params, "expected_current")
                    }
                    for key in ["plugin", "plugin_id", "plugin_name"] {
                        if let requested = nonEmptyString(params, key),
                           (VerifiedPluginCatalog.canonicalPluginID(from: requested) ?? requested) != plugin {
                            return TargetRefResolver.staleTargetReferenceResult(params["target_ref"]?.stringValue, operation: operation)
                        }
                    }
                    if let failure = applyPluginInsertBinding(resolved, params: params, writeParams: &readParams, operation: operation) {
                        return failure
                    }
                    let result: ChannelResult
                    if parameterPlan, let changes = params["changes"]?.arrayValue {
                        result = await Self.parameterPlan(changes: changes, pluginID: plugin, readParams: readParams,
                            router: router, contextIsCurrent: {
                                guard !Task.isCancelled, await targetRegistry.resolve(binding.reference) != nil,
                                      await targetRegistry.currentProjectIdentity == project else { return false }
                                return true
                            })
                    } else if writing {
                        let arguments = readParams
                        result = await withWriteBoundaryArmed(traceID) {
                            await router.route(operation: "plugin.\(command)", params: arguments)
                        }
                    } else {
                        result = await router.route(operation: "plugin.\(command)", params: readParams)
                    }
                    guard !Task.isCancelled, await targetRegistry.resolve(binding.reference) != nil,
                          await targetRegistry.currentProjectIdentity == project else {
                        if writing {
                            return toolTextResult(.success(HonestContract.encodeStateB(reason: .readbackUnavailable,
                                extras: ["operation": operation, "safe_to_retry": false, "effect_unknown": true])))
                        }
                        if parameterPlan { return toolTextResult(Self.parameterPlanContextFailure(result)) }
                        return toolTextResult(AccessibilityChannel.parameterReadContextFailure(
                            result, error: .staleTargetReference, operation: operation
                        ))
                    }
                    return TargetRefResolver.addEvidence(
                        resolved.reference, fingerprint: binding.observedFingerprint, to: toolTextResult(result)
                    )
                }
            }
            return await finalizeTrace(response, traceID: traceID)

        case "get_inventory":
            // Non-mutating read — not gated by the verified-op serializer. The
            // channel owns validation and emits the HC v2 envelope (the verified
            // surface speaks HC v2 only), so the dispatcher just coerces the
            // track param if present and routes; a missing/invalid track is
            // reported by the channel as HC v2 invalid_params.
            var inventoryParams: [String: String] = [:]
            if let track = intParamOrNil(params, "track", "track_index", "index") {
                inventoryParams["track"] = String(track)
            }
            if params["reveal_mixer"] != nil {
                guard case .value(let reveal) = strictBoolParam(params,"reveal_mixer") else {
                    return toolInvalidParamsResult("reveal_mixer must be a Boolean")
                }
                inventoryParams["reveal_mixer"] = reveal ? "true" : "false"
            }
            let targetSnapshot: TargetRegistrySnapshot?
            if FeatureFlags.adr002TargetRef, let targetRegistry {
                targetSnapshot = await targetRegistry.currentSnapshot
            } else {
                targetSnapshot = nil
            }
            let result = await routedTextResult(router, operation: "plugin.get_inventory", params: inventoryParams)
            return await addInventoryTargetReferences(
                to: result,
                cache: cache,
                targetRegistry: targetRegistry,
                targetSnapshot: targetSnapshot
            )

        case "set_param_verified":
            let traceID = await startTraceIfEnabled(command: command)
            var resolvedReference: TargetReference?
            var resolvedFingerprint: String?
            let result = await runVerified(operation: "plugin.set_param_verified", gate: verifiedGate) {
                var writeParams = verifiedWriteParams(params)
                if params["target_ref"] != nil {
                    switch await TargetRefResolver.resolveMutationIndex(
                        params,
                        targetRegistry: targetRegistry,
                        cache: cache,
                        operation: "logic_plugins.set_param_verified",
                        indexKeys: ["track"],
                        invalidIndexResult: toolInvalidParamsResult(
                            "set_param_verified requires explicit 'track' (Int >= 0)"
                        ),
                        acceptedKinds: [.track, .pluginInsert]
                    ) {
                    case .success(let resolved):
                        writeParams["track"] = String(resolved.index)
                        resolvedReference = resolved.reference
                        resolvedFingerprint = resolved.binding?.observedFingerprint
                        // ADR-002 F1: thread the ref's bound track name so the AX
                        // write can cross-check it against the live header before
                        // writing (defends the stale-cache/out-of-band-reorder window).
                        if let boundTrackName = resolved.binding?.descriptor.trackName {
                            writeParams["expected_track_name"] = boundTrackName
                        }
                        if let failure = applyPluginInsertBinding(
                            resolved,
                            params: params,
                            writeParams: &writeParams,
                            operation: "logic_plugins.set_param_verified"
                        ) {
                            return failure
                        }
                    case .failure(let result):
                        return result
                    }
                }
                return await withWriteBoundaryArmed(traceID) {
                    await routedTextResult(router, operation: "plugin.set_param_verified",
                                           params: writeParams)
                }
            }
            return await finalizeTrace(
                TargetRefResolver.addEvidence(
                    resolvedReference,
                    fingerprint: resolvedFingerprint,
                    to: result
                ),
                traceID: traceID
            )

        case "set_eq_band_verified":
            let traceID = await startTraceIfEnabled(command: command)
            var resolvedReference: TargetReference?
            var resolvedFingerprint: String?
            let result = await runVerified(operation: "plugin.set_eq_band_verified", gate: verifiedGate) {
                var writeParams = eqBandVerifiedParams(params)
                if params["target_ref"] != nil {
                    switch await TargetRefResolver.resolveMutationIndex(
                        params,
                        targetRegistry: targetRegistry,
                        cache: cache,
                        operation: "logic_plugins.set_eq_band_verified",
                        indexKeys: ["track"],
                        invalidIndexResult: toolInvalidParamsResult(
                            "set_eq_band_verified requires explicit 'track' (Int >= 0)"
                        ),
                        acceptedKinds: [.track, .pluginInsert]
                    ) {
                    case .success(let resolved):
                        writeParams["track"] = String(resolved.index)
                        resolvedReference = resolved.reference
                        resolvedFingerprint = resolved.binding?.observedFingerprint
                        if let boundTrackName = resolved.binding?.descriptor.trackName {
                            writeParams["expected_track_name"] = boundTrackName
                        }
                        if let failure = applyPluginInsertBinding(
                            resolved,
                            params: params,
                            writeParams: &writeParams,
                            operation: "logic_plugins.set_eq_band_verified"
                        ) {
                            return failure
                        }
                    case .failure(let result):
                        return result
                    }
                }
                return await withWriteBoundaryArmed(traceID) {
                    await routedTextResult(
                        router,
                        operation: "plugin.set_eq_band_verified",
                        params: writeParams
                    )
                }
            }
            return await finalizeTrace(
                TargetRefResolver.addEvidence(
                    resolvedReference,
                    fingerprint: resolvedFingerprint,
                    to: result
                ),
                traceID: traceID
            )

        case "insert_verified":
            // PRD-007: corroborate the bare-index target BEFORE taking the
            // verified-op gate or starting a trace — a refusal here has no side
            // effect of any kind. Skipped when `track` is absent/malformed: the
            // channel's own schema step reports that precisely, and a missing
            // selector cannot mutate a wrong target anyway.
            if let requestedTrack = intParamOrNil(params, "track"), requestedTrack >= 0,
               let bindingFailure = IndexBindingGuard.evaluate(
                   policy: indexBindingPolicy(for: command),
                   operation: "logic_plugins.insert_verified",
                   params: params,
                   index: requestedTrack,
                   liveTrackNames: liveTrackNames
               ) {
                return bindingFailure
            }
            let traceID = await startTraceIfEnabled(command: command)
            var resolvedReference: TargetReference?
            var resolvedFingerprint: String?
            let result = await runVerified(operation: "plugin.insert_verified", gate: verifiedGate) {
                var writeParams = insertVerifiedParams(params)
                if params["target_ref"] != nil {
                    switch await TargetRefResolver.resolveMutationIndex(
                        params,
                        targetRegistry: targetRegistry,
                        cache: cache,
                        operation: "logic_plugins.insert_verified",
                        indexKeys: ["track"],
                        invalidIndexResult: toolInvalidParamsResult(
                            "insert_verified requires explicit 'track' (Int >= 0)"
                        ),
                        acceptedKinds: [.track, .pluginInsert]
                    ) {
                    case .success(let resolved):
                        writeParams["track"] = String(resolved.index)
                        resolvedReference = resolved.reference
                        resolvedFingerprint = resolved.binding?.observedFingerprint
                        // ADR-002 F1: thread the ref's bound track name so the AX
                        // insert can cross-check it against the live header before
                        // mutating topology (defends the stale-cache/reorder window).
                        if let boundTrackName = resolved.binding?.descriptor.trackName {
                            writeParams["expected_track_name"] = boundTrackName
                        }
                        if let failure = applyPluginInsertBinding(
                            resolved,
                            params: params,
                            writeParams: &writeParams,
                            operation: "logic_plugins.insert_verified"
                        ) {
                            return failure
                        }
                    case .failure(let result):
                        return result
                    }
                }
                let result = await withWriteBoundaryArmed(traceID) {
                    await router.route(
                        operation: "plugin.insert_verified",
                        params: writeParams
                    )
                }
                if FeatureFlags.adr002TargetRef, channelResultIsVerified(result) {
                    await targetRegistry?.bumpTopologyGeneration()
                }
                return toolTextResult(result)
            }
            return await finalizeTrace(
                TargetRefResolver.addEvidence(
                    resolvedReference,
                    fingerprint: resolvedFingerprint,
                    to: result
                ),
                traceID: traceID
            )

        default:
            return Self.unhandledCommandResult(command, label: "plugins")
        }
    }

    /// PRD-007: the registry is the single source of the index-binding tier —
    /// dispatchers never hardcode which ops are ratcheted.
    private static func indexBindingPolicy(for command: String) -> IndexBindingPolicy? {
        OperationRegistry.spec(tool: ToolID.logicPlugins.rawValue, command: command)?.indexBinding
    }

    // MARK: - Verified-op serialization (R14)

    /// Acquire the global verified-op gate, run `body`, and release. If the gate
    /// is held, refuse with State C `verified_op_in_progress` before touching AX.
    private static func runVerified(
        operation: String,
        gate: VerifiedOpGate,
        _ body: () async -> CallTool.Result
    ) async -> CallTool.Result {
        let inheritedLease = sagaLease
        let acquired: Bool
        if let inheritedLease { acquired = inheritedLease.matches(gate) }
        else { acquired = gate.tryAcquire() }
        guard acquired else {
            return toolTextResult(HonestContract.encodeV2StateC(
                error: .verifiedOpInProgress,
                extras: [
                    "operation": "logic_plugins.\(operation.replacingOccurrences(of: "plugin.", with: ""))",
                    "what_was_attempted": "begin a verified op",
                    "what_was_observed": "another verified op is already in progress (serialized server-wide)",
                    "safe_to_retry": true,
                    "write_attempted": false,
                    "terminal": true,
                    "terminal_scope": "mcp_request_only",
                    "human_intervention_required": false,
                    "human_intervention_requests": 0,
                    "human_dependent_transitions": 0,
                ]
            ), isError: true)
        }
        defer { if inheritedLease == nil { gate.release() } }
        return await body()
    }

    // MARK: - Param coercion

    /// Coerce the MCP `set_param_verified` arguments to the string params the
    /// channel layer parses. Missing keys are omitted so the channel's R6 step-1
    /// schema validation reports them precisely.
    private static func verifiedWriteParams(_ params: [String: Value]) -> [String: String] {
        var out: [String: String] = [:]
        if let track = intParamOrNil(params, "track") { out["track"] = String(track) }
        if let insert = intParamOrNil(params, "insert") { out["insert"] = String(insert) }
        if let plugin = nonEmptyString(params, "plugin", "plugin_id", "plugin_name") { out["plugin"] = plugin }
        if let param = nonEmptyString(params, "param") { out["param"] = param }
        if let value = doubleParamOrNil(params, "value") { out["value"] = String(value) }
        if let unit = nonEmptyString(params, "unit") { out["unit"] = unit }
        if let mode = nonEmptyString(params, "mode") { out["mode"] = mode }
        if let path = nonEmptyString(params, "project_expected_path") { out["project_expected_path"] = path }
        return out
    }

    private static func eqBandVerifiedParams(_ params: [String: Value]) -> [String: String] {
        var out: [String: String] = [:]
        if let track = intParamOrNil(params, "track") { out["track"] = String(track) }
        if let insert = intParamOrNil(params, "insert") { out["insert"] = String(insert) }
        if let band = nonEmptyString(params, "band") { out["band"] = band }
        if let parameter = nonEmptyString(params, "parameter") { out["parameter"] = parameter }
        if let value = doubleParamOrNil(params, "value") { out["value"] = String(value) }
        if let unit = nonEmptyString(params, "unit") { out["unit"] = unit }
        if let mode = nonEmptyString(params, "mode") { out["mode"] = mode }
        if let path = nonEmptyString(params, "project_expected_path") { out["project_expected_path"] = path }
        return out
    }

    private static func insertVerifiedParams(_ params: [String: Value]) -> [String: String] {
        var out: [String: String] = [:]
        if let track = intParamOrNil(params, "track") { out["track"] = String(track) }
        if let insert = intParamOrNil(params, "insert", "slot") { out["insert"] = String(insert) }
        if let plugin = nonEmptyString(params, "plugin", "plugin_id", "plugin_name") { out["plugin"] = plugin }
        if let mode = nonEmptyString(params, "mode") { out["mode"] = mode }
        if let path = nonEmptyString(params, "project_expected_path") { out["project_expected_path"] = path }
        return out
    }

    /// First non-empty string among `keys`, or nil. Trims whitespace so a blank
    /// value is treated as absent (the channel reports it as a schema error).
    private static func nonEmptyString(_ params: [String: Value], _ keys: String...) -> String? {
        for key in keys {
            guard let raw = params[key]?.stringValue else { continue }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            // audit P2 #20: return the TRIMMED value, not the padded `raw` — the
            // doc promises a trimmed token and forwarding padding drifts the wire.
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }
}
