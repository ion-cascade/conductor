import Foundation
import MCP

/// #957 (ADR-003 remainder): what each command's parameters must be, and which are required, as the
/// dispatchers enforce them today.
///
/// The registry already names each command's parameters (`OperationSpec.allowedParams`), and the
/// opt-in rich schema projects those names (#1093). Value types and required keys were checked only
/// inside the dispatchers, through coercing helpers (`intParamOrNil` takes an integer, an integral
/// number or a string of digits; `stringParam` takes any scalar) and per-command refusals, and the
/// registry recorded none of it.
///
/// A rule here is a claim about the running dispatcher, not a second validator:
/// - `enforced(kind, sample)`: a value outside `kind` is refused before any channel runs. `sample`
///   is a value the dispatcher accepts for this parameter.
/// - `unconstrained(reason)`: the dispatcher coerces, defaults or ignores a value of another type,
///   so the schema states nothing about the parameter's type.
///
/// A required group is satisfied by any one of its keys. A dependent-required entry says that when
/// its key is present, every listed companion must also be present. When every unconditional group
/// and triggered dependency is satisfied with samples, the dispatcher routes the call. When one is
/// missing, it refuses before any channel runs. `Issue957ParameterContractCensusTests` drives every
/// dispatcher to check each of these claims, so a rule that states more than the runtime enforces
/// fails a test.
enum ParamKind: String, Sendable, Equatable {
    /// `intParamOrNil` / the MIDI dispatcher's `strictInt`: an integer, an integral number, or a
    /// string of digits.
    case integer
    /// `doubleParamOrNil`: a number or a numeric string.
    case number
    /// A JSON integer without string coercion.
    case jsonInteger = "JSON integer"
    /// A JSON number without string coercion.
    case jsonNumber = "JSON number"
    /// `stringParam`: a string, number or boolean, read as text.
    case scalar
    /// A raw `.stringValue` read: a string only.
    case string
    /// `strictBoolParam`: a JSON boolean only.
    case boolean
    /// `boolParamOrNil`: a boolean, "true"/"false"/"yes"/"no"/"1"/"0", or 0/1.
    case booleanLike
    /// A JSON object.
    case object
    /// A list given as a JSON array or as a comma-separated string.
    case listOrString
    /// A JSON array.
    case array
    /// A named value (string) or a number, as `step_input`'s duration takes either.
    case stringOrInteger

    /// The JSON schema for values of this kind. It admits every value the dispatcher accepts and
    /// may admit some it refuses (a string that is not a number, for `integer`), so the schema
    /// never refuses a request the server would take.
    var schema: Value {
        switch self {
        case .integer:
            return .object(["anyOf": .array([.object(["type": "integer"]), .object(["type": "string"])])])
        case .number:
            return .object(["anyOf": .array([.object(["type": "number"]), .object(["type": "string"])])])
        case .jsonInteger:
            return .object(["type": "integer"])
        case .jsonNumber:
            return .object(["type": "number"])
        case .scalar:
            return .object(["type": .array(["string", "number", "boolean"])])
        case .string:
            return .object(["type": "string"])
        case .boolean:
            return .object(["type": "boolean"])
        case .booleanLike:
            return .object(["type": .array(["boolean", "string", "integer"])])
        case .object:
            return .object(["type": "object"])
        case .listOrString:
            return .object(["type": .array(["array", "string"])])
        case .array:
            return .object(["type": "array"])
        case .stringOrInteger:
            return .object(["type": .array(["string", "integer"])])
        }
    }

    /// A value of a JSON type this kind does not admit, which the census sends to show a refusal.
    var outsideValue: Value {
        switch self {
        case .object, .array, .listOrString, .boolean:
            return .int(7)
        case .jsonInteger, .jsonNumber:
            return .string("1")
        default:
            return .object(["not": "this kind"])
        }
    }
}

struct ParamRule: Sendable, Equatable {
    let kind: ParamKind?
    let sample: Value?
    let reason: String?
    /// The only values the dispatcher takes, read from the dispatcher's own list, never typed here.
    let allowed: [String]?

    /// `allowed`, when given, must be the list the dispatcher checks the value against.
    static func enforced(_ kind: ParamKind, _ sample: Value, allowed: [String]? = nil) -> ParamRule {
        ParamRule(kind: kind, sample: sample, reason: nil, allowed: allowed)
    }

    /// `sample`, when given, is a value the dispatcher accepts, used to satisfy a required group.
    static func unconstrained(_ reason: String, sample: Value? = nil) -> ParamRule {
        ParamRule(kind: nil, sample: sample, reason: reason, allowed: nil)
    }

    /// The parameter's schema: its kind's, narrowed to `allowed` when there is a list, and empty
    /// when the rule is unconstrained.
    var schema: Value {
        guard let kind else { return .object([:]) }
        guard let allowed, var object = kind.schema.objectValue else { return kind.schema }
        object["enum"] = .array(allowed.map { .string($0) })
        return .object(object)
    }
}

struct OperationParameterContract: Sendable, Equatable {
    let params: [String: ParamRule]
    /// Each group is satisfied by any one of its alternatives. An alternative is one key, or keys
    /// joined by `+` that must all be present (`category+preset`).
    let required: [[String]]
    /// Optional parameters that acquire companions when present. Symmetric entries express an
    /// all-or-none group without making that group unconditionally required.
    let dependentRequired: [String: [String]]

    init(
        params: [String: ParamRule],
        required: [[String]],
        dependentRequired: [String: [String]] = [:]
    ) {
        self.params = params
        self.required = required
        self.dependentRequired = dependentRequired
    }

    /// The keys of one alternative.
    static func keys(of alternative: String) -> [String] {
        alternative.split(separator: "+").map(String.init)
    }
}

extension OperationRegistry {
    // MARK: - Shared rules

    private static let targetRef = ParamRule.unconstrained(
        "a stable target reference is resolved against the target registry; a stale or ill-formed one answers stale_target_reference")
    private static let trackReference = ParamRule.enforced(.string, .string("trk_lpm_reference"))
    private static let stripReference = ParamRule.enforced(.string, .string("mix_lpm_reference"))
    private static let insertReference = ParamRule.enforced(.string, .string("ins_lpm_reference"))
    private static let projectRef = ParamRule.unconstrained(
        "the project reference is compared with the open project; a mismatch answers its own refusal")
    private static func index(_ sample: Int = 0) -> ParamRule { .enforced(.integer, .int(sample)) }
    private static let port = ParamRule.enforced(.string, .string("midi"), allowed: MIDIDispatcher.validPorts.sorted())
    private static let channel = ParamRule.enforced(.integer, .int(1))
    private static let indexGroup = ["index", "track", "target_ref"]
    /// Corroborates an index-bound write. With a target_ref it is not read at all, and without one a
    /// value that is not a string reads as absent and the write is refused for want of it (#1104
    /// review R1: declared a string, it refused requests the runtime takes).
    private static let expectedName = ParamRule.unconstrained(
        "compared with the track at the index; not read when a target_ref is given", sample: .string("Track 1"))
    /// The planner parses its own input; these samples pass that parse and are then refused only
    /// because no plan or inspection with these ids is retained.
    private static let planSessionRepairSamples: [String: Value] = [
        "plan_id": .string("plan-957"), "snapshot_id": .string("snapshot-957"), "policy": .object([:]),
    ]
    /// The plugin write fields. The dispatcher omits one that does not read; the Accessibility channel
    /// then refuses before reading anything: a missing selector or value at its step 1 (invalid_params),
    /// a mode other than duplicate_applyback (unsupported_mode), a missing project path
    /// (project_path_required). A plugin-insert target_ref supplies the track and the insert.
    private static func pluginWriteRules(_ keys: [String], reasons: [String: String] = [:]) -> [String: ParamRule] {
        Dictionary(uniqueKeysWithValues: keys.map { key in
            (key, ParamRule.unconstrained(reasons[key] ?? pluginWriteReasons[key]
                                            ?? "omitted when it does not read; the channel's step 1 then refuses a missing one",
                                          sample: pluginWriteSamples[key]))
        })
    }
    private static let pluginWriteReasons: [String: String] = [
        "mode": "only duplicate_applyback is taken; any other value, or none, is refused as unsupported_mode before anything is read",
        "project_expected_path": "required: refused as project_path_required when absent, then compared with Logic's front document",
        "unit": "optional; when absent the unit comes from the parameter's metadata",
    ]
    /// A named Channel EQ write refuses a missing unit (invalid_params), after the front-document
    /// comparison, so the census does not reach it; declared from the channel's own check.
    private static let channelEQReasons: [String: String] = [
        "unit": "required for a named Channel EQ parameter: refused as invalid_params when absent",
    ]
    /// Values that pass the channel's checks up to the front-document comparison.
    private static let pluginWriteSamples: [String: Value] = [
        "track": .int(0), "insert": .int(0), "slot": .int(0), "plugin": .string("Gain"), "plugin_id": .string("Gain"),
        "plugin_name": .string("Gain"), "param": .string("Gain"), "band": .string("Low Cut"),
        "parameter": .string("Frequency"), "value": .int(0), "unit": .string("Hz"), "mode": .string("duplicate_applyback"),
        "project_expected_path": .string("/tmp/lpm-957.logicx"),
    ]
    /// Export inputs: placeholders the census replaces with a project package and an output folder it makes.
    private static let exportSamples: [String: Value] = [
        "path": .string("/tmp/lpm-957.logicx"), "project": .string("/tmp/lpm-957.logicx"),
        "projects": .array([.string("/tmp/lpm-957.logicx")]),
        "output_root": .string("/tmp/lpm-957-out"), "outputRoot": .string("/tmp/lpm-957-out"),
    ]

    /// Every Alchemy change binds both the track and the currently observed patch.
    private static func alchemyWrite(_ operands: [String: ParamRule], alternatives: [String] = [],
                                     optional: Set<String> = []) -> OperationParameterContract {
        var params: [String: ParamRule] = [
            "project_ref": .enforced(.string, "prj_lpm_reference"), "target_ref": trackReference,
            "instrument_ref": .enforced(.string, "alc_reference"), "expected_snapshot": .enforced(.string, "snapshot"),
        ]
        params.merge(operands) { binding, _ in binding }
        var groups = params.keys.sorted().filter { !alternatives.contains($0) && !optional.contains($0) }.map { [$0] }
        params["close_editor"] = .enforced(.boolean, .bool(false))
        if !alternatives.isEmpty { groups.append(alternatives) }
        return .init(params: params, required: groups)
    }

    /// Commands with parameters. A command with none has no entry.
    static let parameterContracts: [OperationID: OperationParameterContract] = {
        var contracts: [String: OperationParameterContract] = [
            // logic_transport
            "transport.set_tempo": .init(params: ["bpm": .enforced(.number, .int(120)), "tempo": .enforced(.number, .int(120))],
                                         required: [["bpm", "tempo"]]),
            "transport.goto_position": .init(params: [
                "bar": index(9),
                "position": .unconstrained("read as text with 1.1.1.1 as the default, so an object or array goes to bar 1",
                                           sample: .string("9.1.1.1")),
            ], required: [["bar", "position"]]),
            "transport.set_cycle_range": .init(params: ["start": index(1), "end": index(4)], required: [["start"], ["end"]]),

            // logic_mixer
            "mixer.set_volume": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "value": .enforced(.number, .double(0.5)), "volume": .enforced(.number, .double(0.5)),
            ], required: [indexGroup, ["value", "volume"]]),
            "mixer.set_pan": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "value": .enforced(.number, .int(0)), "pan": .enforced(.number, .int(0)),
            ], required: [indexGroup, ["value", "pan"]]),
            "mixer.set_mute": .init(params: [
                "target_ref": stripReference, "project_ref": projectRef, "enabled": .enforced(.booleanLike, .bool(true)),
            ], required: [["target_ref"], ["enabled"]]),
            "mixer.set_solo": .init(params: [
                "target_ref": stripReference, "project_ref": projectRef, "enabled": .enforced(.booleanLike, .bool(true)),
            ], required: [["target_ref"], ["enabled"]]),
            "mixer.set_master_volume": .init(params: ["value": .enforced(.number, .double(0.5)), "volume": .enforced(.number, .double(0.5))],
                                             required: [["value", "volume"]]),
            "mixer.bank": .init(params: ["direction": .enforced(.scalar, .string("right"), allowed: MixerDispatcher.bankDirections),
                                         "count": index(1)],
                                required: [["direction"]]),
            "mixer.insert_plugin": .init(params: [
                "track": index(), "track_index": index(), "index": index(),
                "slot": index(), "insert": index(),
                "plugin_name": .unconstrained("read as text; one alias that does not read as text is skipped for the next",
                                              sample: .string("Gain")),
                "plugin": .unconstrained("read as text; one alias that does not read as text is skipped for the next",
                                         sample: .string("Gain")),
                "name": .unconstrained("read as text; one alias that does not read as text is skipped for the next",
                                       sample: .string("Gain")),
                "confirmed": .enforced(.boolean, .bool(false)),
                "configuration": .unconstrained("read as text and checked by the channel against the strip's menu"),
                "channel_configuration": .unconstrained("read as text and checked by the channel against the strip's menu"),
            ], required: [["track", "track_index", "index"], ["slot", "insert"], ["plugin_name", "plugin", "name"]]),
            "mixer.set_plugin_param": .init(params: [
                "track": index(), "insert": index(0), "param": index(), "value": .enforced(.number, .double(0.5)),
            ], required: [["track"], ["insert"], ["param"], ["value"]]),
            "mixer.set_output_verified": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "destination": .enforced(.object, .object(["kind": "bus", "number": .int(1)])),
                "expected_current": .enforced(.object, .object(["kind": "bus", "number": .int(2)])),
            ], required: [indexGroup, ["destination"]]),
            "mixer.get_output_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
            ], required: [["target_ref"]]),
            "mixer.get_input_bus_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
            ], required: [["target_ref"]]),
            "mixer.set_input_bus_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "destination": .enforced(.object, .object(["kind": "bus", "number": .int(1)])),
                "expected_current": .enforced(.object, .object(["kind": "bus", "number": .int(256)])),
                "replace_existing": .enforced(.boolean, .bool(true)),
            ], required: [["target_ref"], ["destination"], ["expected_current"], ["replace_existing"]]),
            "mixer.get_send_destination_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "ordinal": index(1),
            ], required: [["target_ref"],["ordinal"]]),
            "mixer.get_send_bypass_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "ordinal": index(1),
            ], required: [["target_ref"], ["ordinal"]]),
            "mixer.set_send_bypass_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "ordinal": index(1), "bypassed": .enforced(.boolean, .bool(true)),
                "expected_current": .enforced(.boolean, .bool(false)),
            ], required: [["target_ref"], ["ordinal"], ["bypassed"], ["expected_current"]]),
            "mixer.set_send_level_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "ordinal": index(1), "level_db": .enforced(.string, .string("-6")),
                "expected_current": .enforced(.string, .string("-∞")),
            ], required: [["target_ref"], ["ordinal"], ["level_db"], ["expected_current"]]),
            "mixer.set_send_mode_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "ordinal": index(1), "mode": .enforced(.string, .string("pre_fader")),
                "expected_current": .enforced(.string, .string("post_fader")),
            ], required: [["target_ref"], ["ordinal"], ["mode"], ["expected_current"]]),
            "mixer.set_send_output_verified": .init(params: [
                "target_ref": .enforced(.string, .string("mix_lpm_contract_291")), "project_ref": projectRef,
                "ordinal": .enforced(.integer, .int(1)),
                "destination": .enforced(.object, .object(["kind": "physical", "ports": .array([.int(3), .int(4)])])),
                "expected_current": .enforced(.object, .object(["kind": "stereo_output"])),
                "replace_existing": .enforced(.boolean, .bool(true)),
            ], required: [["target_ref"], ["ordinal"], ["destination"], ["expected_current"], ["replace_existing"]]),

            // logic_navigate
            "navigate.goto_bar": .init(params: ["bar": index(9)], required: [["bar"]]),
            "navigate.goto_marker": .init(params: [
                "index": index(),
                "name": .unconstrained("read as text, and not read at all when an index is given", sample: .string("Verse")),
            ], required: [["index", "name"]]),
            "navigate.create_marker": .init(params: [
                "name": .unconstrained("read as text; a value that does not read as text leaves the marker to be named by Logic"),
            ], required: []),
            "navigate.delete_marker": .init(params: ["index": index()], required: [["index"]]),
            "navigate.rename_marker": .init(params: ["index": index(), "name": .enforced(.scalar, .string("Verse"))],
                                       required: [["index"], ["name"]]),
            "navigate.set_zoom": .init(params: [
                "axis": .enforced(.string, .string("horizontal"), allowed: ["horizontal", "vertical"]),
                "level": .unconstrained("read as text with fit as the default; vertical fit is refused", sample: .string("8")),
                "direction": .unconstrained("read as text with fit as the default; vertical fit is refused", sample: .string("8")),
            ], required: [["level", "direction"]]),
            "navigate.toggle_view": .init(params: [
                "view": .unconstrained("read as text with mixer as the default", sample: .string("mixer")),
                "visible": .enforced(.boolean, .bool(true)),
            ],
                                     required: [["view"]]),

            // logic_edit
            "edit.quantize": .init(params: [
                "value": .enforced(.string, .string("1/16"), allowed: EditDispatcher.validQuantizeGrids),
                "grid": .enforced(.string, .string("1/16"), allowed: EditDispatcher.validQuantizeGrids),
            ], required: [["value", "grid"]]),

            // logic_midi
            "midi.get_region_notes": .init(params: [
                "target_ref": .enforced(.string, .string("reg_lpm_reference")),
            ], required: [["target_ref"]]),
            "midi.edit_region_expression": .init(params: [
                "target_ref": .enforced(.string, .string("reg_lpm_reference")),
                "position": .enforced(.string, .string("1.1.1.1")),
                "channel": .enforced(.integer, .int(1)),
                "expected_current": .enforced(.integer, .int(100)),
                "value": .enforced(.integer, .int(20)),
            ], required: [["target_ref"], ["position"], ["channel"], ["expected_current"], ["value"]]),
            "midi.edit_region_note": .init(params: [
                "target_ref": .enforced(.string, .string("reg_lpm_reference")),
                "expected_channel": .enforced(.integer, .int(1)),
                "expected_pitch": .enforced(.integer, .int(60)),
                "expected_velocity": .enforced(.integer, .int(94)),
                "expected_position": .enforced(.string, .string("1.1.1.1")),
                "expected_length": .enforced(.string, .string("0.0.3.0")),
                "pitch": .enforced(.integer, .int(65)),
                "velocity": .enforced(.integer, .int(88)),
                "position": .enforced(.string, .string("1.1.1.7")),
                "length": .enforced(.string, .string("0.0.3.6")),
            ], required: [["target_ref"], ["expected_channel"], ["expected_pitch"], ["expected_velocity"],
                          ["expected_position"], ["expected_length"], ["pitch", "velocity", "position", "length"]]),
            "midi.send_note": .init(params: [
                "note": index(60), "velocity": index(100), "duration_ms": index(200), "channel": channel, "port": port,
            ], required: [["note"]]),
            "midi.send_chord": .init(params: [
                "notes": .enforced(.listOrString, .array([.int(60), .int(64)])), "velocity": index(100),
                "duration_ms": index(200), "channel": channel, "port": port,
            ], required: [["notes"]]),
            "midi.send_cc": .init(params: ["controller": index(7), "value": index(100), "channel": channel, "port": port],
                                  required: [["controller"], ["value"]]),
            "midi.send_program_change": .init(params: ["program": index(1), "channel": channel, "port": port],
                                              required: [["program"]]),
            "midi.send_pitch_bend": .init(params: ["value": index(8192), "channel": channel, "port": port],
                                          required: [["value"]]),
            "midi.send_aftertouch": .init(params: ["value": index(64), "channel": channel, "port": port],
                                          required: [["value"]]),
            "midi.send_sysex": .init(params: [
                "bytes": .unconstrained("an array of bytes or hex text; a value of another type is skipped for data",
                                        sample: .array([.int(0xF0), .int(0x7E), .int(0xF7)])),
                "data": .unconstrained("hex text only, and not read when bytes is given", sample: .string("F0 7E F7")),
            ], required: [["bytes", "data"]]),
            "midi.play_sequence": .init(params: ["notes": .enforced(.string, .string("60,0,200")), "port": port],
                                        required: [["notes"]]),
            "midi.step_input": .init(params: ["note": index(60), "duration": .enforced(.stringOrInteger, .string("1/8"))],
                                     required: [["note"], ["duration"]]),
            "midi.mmc_locate": .init(params: [
                "bar": index(9),
                "time": .unconstrained("not read when a bar is given; alone, a value that is not HH:MM:SS:FF text is refused",
                                       sample: .string("00:00:01:00")),
            ],
                                     required: [["bar", "time"]]),
            "midi.import_file": .init(params: ["path": .enforced(.string, .string("/tmp/lpm-957.mid"))], required: [["path"]]),
            "midi.export_track_midi": .init(params: [
                "project_ref": .enforced(.string, .string("prj_00000000-0000-0000-0000-000000000001")),
                "target_ref": .enforced(.string, .string("trk_00000000-0000-0000-0000-000000000002")),
                "path": .enforced(.string, .string("/tmp/lpm-track.mid")),
                "allow_temporary_track_rename": .enforced(.boolean, .bool(false)),
            ], required: [["project_ref"], ["target_ref"], ["path"]]),
            "midi.read_track_notes": .init(params: [
                "project_ref": .enforced(.string, .string("prj_00000000-0000-0000-0000-000000000001")),
                "target_ref": .enforced(.string, .string("trk_00000000-0000-0000-0000-000000000002")),
                "allow_temporary_track_rename": .enforced(.boolean, .bool(false)),
            ], required: [["project_ref"], ["target_ref"]]),
            "midi.create_virtual_port": .init(params: ["name": .unconstrained("read as text with Virtual Port as the default")],
                                              required: []),

            // logic_tracks
            "tracks.select": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "name": .unconstrained("read as text, and not read at all when an index is given", sample: .string("Track 1")),
            ], required: [["index", "track", "name", "target_ref"]]),
            "tracks.delete": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "expected_name": expectedName,
            ], required: [indexGroup, ["expected_name", "target_ref"]]),
            "tracks.duplicate": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "expected_name": expectedName,
            ], required: [indexGroup, ["expected_name", "target_ref"]]),
            "tracks.rename": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "name": .enforced(.scalar, .string("Lead")),
            ], required: [indexGroup, ["name"]]),
            "tracks.set_automation": .init(params: [
                "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                "mode": .enforced(.scalar, .string("read"), allowed: TrackDispatcher.automationModes),
            ], required: [indexGroup, ["mode"]]),
            "tracks.set_instrument": .init(params: [
                "index": index(), "target_ref": targetRef, "project_ref": projectRef,
                "expected_name": expectedName,
                "path": .unconstrained("read as text, and not needed when category and preset are given",
                                       sample: .string("Bass/Electric Bass")),
                "category": .unconstrained("read as text, and not needed when a path is given", sample: .string("Bass")),
                "preset": .unconstrained("read as text, and not needed when a path is given", sample: .string("Electric Bass")),
            ], required: [["index", "target_ref"], ["path", "category+preset"], ["expected_name", "target_ref"]]),
            "tracks.resolve_path": .init(params: ["path": .enforced(.scalar, .string("Bass/Electric Bass"))], required: [["path"]]),
            "tracks.scan_library": .init(params: ["mode": .unconstrained("read as text; an empty mode leaves the channel's default")],
                                        required: []),
            "tracks.get_pan_automation": .init(params: ["target_ref": trackReference, "project_ref": projectRef],
                required: [["target_ref"]]),
            "tracks.set_pan_automation_point": .init(params: [
                "target_ref": trackReference, "project_ref": projectRef,
                "position": .enforced(.string, "1.1.1.1"),
                "expected_current": .enforced(.integer, .int(64)), "value": .enforced(.integer, .int(74)),
                "linked_position": .enforced(.string, "1.4.4.240"),
            ], required: [["target_ref"], ["position"], ["expected_current"], ["value"]]),
            "tracks.create_volume_automation_at_region_borders": .init(params: [
                "target_ref": trackReference, "project_ref": projectRef,
                "start": .enforced(.string, "1.1.1.1"), "end": .enforced(.string, "2.1.1.1"),
            ], required: [["target_ref"], ["start"], ["end"]]),
            "tracks.get_volume_automation": .init(params: ["target_ref": trackReference, "project_ref": projectRef],
                required: [["target_ref"]]),
            "tracks.set_volume_automation_point": .init(params: [
                "target_ref": trackReference, "project_ref": projectRef,
                "position": .enforced(.string, "1.1.1.1"), "linked_position": .enforced(.string, "1.4.4.240"),
                "expected_current": .enforced(.integer, .int(90)), "value": .enforced(.integer, .int(80)),
            ], required: [["target_ref"], ["position"], ["expected_current"], ["value"]]),
            "tracks.insert_volume_automation_point": .init(params: [
                "project_ref": projectRef,
                "target_ref": .enforced(.string, .string("trk_lpm_reference")),
                "position": .enforced(.string, .string("1.3.1.1")),
                "previous_position": .enforced(.string, .string("1.1.1.121")),
                "next_position": .enforced(.string, .string("1.4.4.240")),
                "expected_current": .enforced(.integer, .int(80)),
            ], required: [["target_ref"], ["position"], ["previous_position"], ["next_position"], ["expected_current"]]),
            "tracks.move_volume_automation_point": .init(params: [
                "target_ref": trackReference, "project_ref": projectRef,
                "position": .enforced(.string, "1.1.1.1"), "new_position": .enforced(.string, "1.1.1.121"),
                "expected_current": .enforced(.integer, .int(80)),
                "previous_position": .enforced(.string, "0.4.4.240"), "previous_value": .enforced(.integer, .int(90)),
                "next_position": .enforced(.string, "1.4.4.240"), "next_value": .enforced(.integer, .int(80)),
            ], required: [["target_ref"], ["position"], ["new_position"], ["expected_current"],
                          ["previous_position"], ["previous_value"], ["next_position"], ["next_value"]]),
            "tracks.create_pan_automation_point": .init(params: [
                "target_ref": trackReference, "project_ref": projectRef,
                "position": .enforced(.string, "2.1.1.1"), "initial_position": .enforced(.string, "1.1.1.1"),
            ], required: [["target_ref"], ["position"], ["initial_position"]]),
            "tracks.scan_plugin_presets": .init(params: ["submenuOpenDelayMs": index(250)], required: []),
            "tracks.record_sequence": .init(params: [
                "bar": index(9), "notes": .enforced(.string, .string("60:0:480")), "tempo": .enforced(.number, .int(120)),
                "instrument": .unconstrained("read and reported back as ignored; it never selects an instrument"),
                "instrument_path": .unconstrained("read and reported back as ignored; it never selects an instrument"),
                "target_track": index(0),
                "target_expected_name": .enforced(.string, .string("Track 1")),
            ], required: [["notes"]], dependentRequired: [
                "target_track": ["target_expected_name"],
                "target_expected_name": ["target_track"],
            ]),
            "tracks.sort_verified": .init(params: [
                "criterion": .enforced(.scalar, .string("midi_channel"), allowed: TrackSortCriterion.allCases.map(\.rawValue)),
                "expected_order": .enforced(.array, .array([.string("trk:1")])),
                "confirmed": .unconstrained("read only after expected_order resolves to live tracks"),
            ], required: [["criterion"], ["expected_order"]]),

            // logic_system
            "system.help": .init(params: [
                "category": .unconstrained("a value that is not a string skips the unknown-category refusal and returns the full help"),
            ], required: []),
            "system.list_recent_traces": .init(params: ["limit": index(5)], required: []),
            "system.get_trace": .init(params: ["trace_id": .enforced(.string, .string("lpmcp_00000000-0000-0000-0000-000000000957"))],
                                      required: [["trace_id"]]),
            "system.clear_traces": .init(params: ["confirmed": .enforced(.boolean, .bool(true))], required: [["confirmed"]]),
            "system.export_support_bundle": .init(params: ["dir": .enforced(.string, .string("lpm-957-bundle"))], required: []),
            "system.setup_arm_key": .init(params: [
                "consent": .unconstrained("only the string \"true\" consents; any other value, a JSON true included, reads as no consent"),
            ], required: []),
            "system.setup_midi_key_commands": .init(params: [
                "consent": .enforced(.string, .string("true"), allowed: ["true"]),
                "mode": .enforced(.string, .string("check"), allowed: ["check"]),
            ], required: [["consent"], ["mode"]]),
            "system.setup_control_surface": .init(params: [
                "consent": .unconstrained("only the string \"true\" consents; any other value, a JSON true included, reads as no consent"),
            ], required: []),

            // logic_audio: analysis runs in the server, so a refusal is the reply, not a channel left idle.
            "audio.analyze_file": .init(params: Dictionary(uniqueKeysWithValues: [
                "expected_channel_count", "expected_duration_seconds", "expected_sample_rate", "max_decoded_frames",
                "max_duration_drift_seconds", "max_input_duration_seconds", "max_input_file_size_bytes", "max_peak_dbfs",
                "max_silence_ratio", "maximum_decoded_frames", "maximum_duration_drift_seconds",
                "maximum_input_duration_seconds", "maximum_input_file_size_bytes", "maximum_peak_dbfs",
                "maximum_silence_ratio", "min_duration_seconds", "min_file_size_bytes", "minimum_duration_seconds",
                "minimum_file_size_bytes", "near_silence_dbfs", "near_silence_threshold_dbfs",
            ].map { ($0, ParamRule.unconstrained("a value that does not read as a number leaves the policy's default")) })
                .merging([
                    "output_root": .unconstrained("a value that is not a string is kept as a path no confinement accepts, refused later as unsafe_path"),
                    "path": .unconstrained("read as text; a missing or unreadable path is analyzed and reported as not existing, not refused"),
                ]) { _, new in new },
                required: []),
            "audio.analyze_spectrum": .init(params: [
                "path": .unconstrained("read as text; the analyzer refuses a path it cannot open",
                                    sample: .string("/tmp/lpm-957-no-such-file.wav")),
                "target_curve": .enforced(.array, .array([
                    .object(["center_hz": .double(20), "energy_dbfs": .double(-40)]),
                    .object(["center_hz": .double(20_000), "energy_dbfs": .double(-10)]),
                ])),
            ],
                                            required: [["path"]]),
            "audio.compare_spectra": .init(params: [
                "comparison_mode": .enforced(.string, .string("absolute"),
                                    allowed: SpectralComparisonResult.Mode.allCases.map(\.rawValue)),
                "before_path": .unconstrained("read as text; the analyzer refuses a path it cannot open",
                                    sample: .string("/tmp/lpm-957-no-such-file.wav")),
                "after_path": .unconstrained("read as text; the analyzer refuses a path it cannot open",
                                    sample: .string("/tmp/lpm-957-no-such-file.wav")),
                "output_root": .unconstrained("a value that is not a string is kept as a path no confinement accepts, refused later as unsafe_path"),
            ], required: [["before_path"], ["after_path"]]),
            "audio.recommend_eq": .init(params: [
                "path": .unconstrained("read as text; the analyzer refuses a path it cannot open",
                                    sample: .string("/tmp/lpm-957-no-such-file.wav")),
                "minimum_level": .enforced(.number, .double(0.6)),
            ], required: [["path"]]),

            // logic_plugins: the dispatcher omits a value that does not read, and the channel's own
            // schema step refuses the request, so those refusals come after a channel ran.
            "plugins.get_sidechain_verified": .init(params: ["target_ref": insertReference, "project_ref": projectRef], required: [["target_ref"]]),
            "plugins.set_sidechain_verified": .init(params: [
                "target_ref": insertReference, "project_ref": projectRef,
                "source": .enforced(.string, .string("Bus 2 ← Audio 1")),
                "expected_current": .enforced(.string, .string("Internal")),
            ], required: [["target_ref"], ["source"], ["expected_current"]]),
            "plugins.set_bypass_verified": .init(params: [
                "target_ref": insertReference, "project_ref": projectRef,
                "bypassed": .enforced(.boolean, .bool(true)), "expected_current": .enforced(.boolean, .bool(false)),
            ], required: [["target_ref"], ["bypassed"], ["expected_current"]]),
            "plugins.get_preset_verified": .init(params: ["target_ref": insertReference, "project_ref": projectRef],
                required: [["target_ref"]]),
            "plugins.set_preset_verified": .init(params: [
                "target_ref": insertReference, "project_ref": projectRef,
                "path": .enforced(.string, "02 Keyboards/Piano"),
                "expected_current": .enforced(.string, "Factory Default"),
            ], required: [["target_ref"], ["path"], ["expected_current"]]),
            "plugins.list_alchemy_presets": .init(params: [
                "query": .enforced(.string, "Bass"), "offset": .enforced(.jsonInteger, .int(0)),
                "limit": .enforced(.jsonInteger, .int(50)),
            ], required: []),
            "plugins.get_alchemy_state": .init(params: [
                "include_controls": .enforced(.boolean, .bool(true)),
                "controls_row": .enforced(.jsonInteger, .int(0)),
                "project_ref": .enforced(.string, "prj_lpm_reference"), "target_ref": trackReference,
                "open_editor": .enforced(.boolean, .bool(true)),
                "close_editor": .enforced(.boolean, .bool(false)),
            ], required: [["project_ref"], ["target_ref"]]),
            "plugins.initialize_alchemy": alchemyWrite(["confirmed": .enforced(.boolean, .bool(true))]),
            "plugins.load_alchemy_preset": alchemyWrite([
                "preset_id": .enforced(.string, .string("acp_" + String(repeating: "a", count: 64))),
                "keep_controls_view": .enforced(.boolean, .bool(false)),
            ], optional: ["keep_controls_view"]),
            "plugins.edit_alchemy_patch": alchemyWrite([
                "changes": .enforced(.object, .object(["filter.1.cutoff": .double(0.5)])),
            ]),
            "plugins.import_alchemy_audio": alchemyWrite([
                "path": .enforced(.string, "/Users/producer/Music/Tone.wav"),
                "source": .enforced(.string, "a"), "mode": .enforced(.string, "granular"),
                "formant_analysis": .enforced(.boolean, .bool(false)),
                "zones": .enforced(.array, .array([
                    .object(["path": "/Users/producer/Music/Low.wav", "key": 48, "low_key": 0,
                             "high_key": 59, "low_velocity": 0, "high_velocity": 127]),
                    .object(["path": "/Users/producer/Music/High.wav", "key": 72, "low_key": 60,
                             "high_key": 127, "low_velocity": 0, "high_velocity": 127]),
                ])),
            ], alternatives: ["path", "zones"], optional: ["formant_analysis"]),
            "plugins.save_alchemy_patch": alchemyWrite([
                "name": .enforced(.string, "Fixture Lead"),
                "expected_packaged_analysis_sha256": .enforced(.string, .string(String(repeating: "a", count: 64))),
            ], optional: ["expected_packaged_analysis_sha256"]),
            "plugins.get_retro_synth_state": .init(params: [
                "project_ref": .enforced(.string, "prj_lpm_reference"), "target_ref": trackReference,
                "options_for": .enforced(.string, "amp_attack"),
                "open_editor": .enforced(.boolean, .bool(true)),
                "close_editor": .enforced(.boolean, .bool(false)),
            ], required: [["project_ref"], ["target_ref"]]),
            "plugins.initialize_retro_synth": .init(params: [
                "project_ref": .enforced(.string, "prj_lpm_reference"), "target_ref": trackReference,
                "confirmed": .enforced(.boolean, .bool(true)),
            ], required: [["project_ref"], ["target_ref"], ["confirmed"]]),
            "plugins.set_retro_synth_parameter": .init(params: [
                "project_ref": .enforced(.string, "prj_lpm_reference"), "target_ref": trackReference,
                "instrument_ref": .enforced(.string, "rsy_reference"),
                "expected_snapshot": .enforced(.string, "snapshot"),
                "param": .enforced(.string, "oscillator_mix"), "unit": .enforced(.string, "normalized"),
                "value": .unconstrained("A parameter-specific native number, Boolean or choice string is required.", sample: .double(0.5)),
            ], required: [["project_ref"], ["target_ref"], ["instrument_ref"], ["expected_snapshot"], ["param"], ["unit"], ["value"]]),
            "plugins.get_inventory": .init(params: Dictionary(uniqueKeysWithValues: ["index", "track", "track_index"].map {
                ($0, ParamRule.unconstrained("omitted when it does not read as an integer; the channel then refuses the request",
                                             sample: .int(0)))
            }).merging(["reveal_mixer": .enforced(.boolean, .bool(false))],uniquingKeysWith:{ _,new in new }), required: [["index", "track", "track_index"]]),
            "plugins.get_host_parameter_manifest": .init(params: [
                "target_ref": .enforced(.string, .string("ins_lpm_contract_306")),
                "project_ref": projectRef,
                "expected_build_fingerprint": .enforced(.string, .string("vendor-build-1")),
                "plugin": .enforced(.string, .string("Compressor")),
                "plugin_id": .enforced(.string, .string("logic.stock.effect.compressor")),
                "plugin_name": .enforced(.string, .string("Compressor")),
                "track": .enforced(.integer, .int(0)),
                "insert": .enforced(.integer, .int(6)),
            ], required: [["target_ref"], ["expected_build_fingerprint"]]),
            "plugins.get_gain_automation": .init(params: [
                "project_ref": projectRef,
                "target_ref": .enforced(.string, .string("ins_lpm_reference")),
            ], required: [["target_ref"]]),
            "plugins.set_gain_automation_point": .init(params: [
                "project_ref": projectRef,
                "target_ref": .enforced(.string, .string("ins_lpm_reference")),
                "position": .enforced(.string, .string("1.1.1.1")),
                "expected_current": .enforced(.integer, .int(101)),
                "value": .enforced(.integer, .int(91)),
            ], required: [["target_ref"], ["position"], ["expected_current"], ["value"]]),
            "plugins.get_param_verified": .init(params: [
                "target_ref": .enforced(.string, .string("ins_lpm_contract_955")), "project_ref": projectRef,
                "param": .enforced(.string, .string("threshold")),
                "unit": .enforced(.string, .string("normalized")),
                "plugin": .enforced(.string, .string("Compressor")),
                "plugin_id": .enforced(.string, .string("logic.stock.effect.compressor")),
                "plugin_name": .enforced(.string, .string("Compressor")),
                "track": .enforced(.integer, .int(0)),
                "insert": .enforced(.integer, .int(6)),
            ], required: [["target_ref"], ["param"]]),
            "plugins.get_channel_eq_state_verified": .init(params: [
                "target_ref": .enforced(.string, .string("ins_lpm_contract_301")), "project_ref": projectRef,
                "plugin": .enforced(.string, .string("Channel EQ")),
                "plugin_id": .enforced(.string, .string("logic.stock.effect.channel_eq")),
                "plugin_name": .enforced(.string, .string("Channel EQ")),
                "track": .enforced(.integer, .int(0)), "insert": .enforced(.integer, .int(0)),
                "project_expected_path": .enforced(.string, .string("/tmp/lpm-301.logicx")),
            ], required: [["target_ref"]]),
            "plugins.plan_parameter_changes": .init(params: [
                "target_ref": .enforced(.string, .string("ins_lpm_contract_955")), "project_ref": projectRef,
                "changes": .enforced(.array, .array([.object(["param": "threshold", "value": .int(38), "unit": "normalized"])])),
                "plugin": .enforced(.string, .string("Compressor")),
                "plugin_id": .enforced(.string, .string("logic.stock.effect.compressor")),
                "plugin_name": .enforced(.string, .string("Compressor")),
                "track": .enforced(.integer, .int(0)), "insert": .enforced(.integer, .int(6)),
            ], required: [["target_ref"], ["changes"]]),
            "plugins.insert_verified": .init(params: pluginWriteRules(["insert", "slot", "plugin", "plugin_id", "plugin_name", "mode", "project_expected_path", "track"])
                .merging([
                    "expected_name": .unconstrained("corroborates a bare track index, which is refused without it "
                                                    + "(index_binding_corroboration_required); a text value beside a "
                                                    + "target_ref is refused as invalid_params (two bindings)",
                                                    sample: .string("Track 1")),
                    "target_ref": targetRef, "project_ref": projectRef,
                ]) { _, new in new },
                required: [["track", "target_ref"], ["insert", "slot", "target_ref"], ["plugin", "plugin_id", "plugin_name"],
                           ["expected_name", "target_ref"], ["mode"], ["project_expected_path"]]),
            "plugins.set_eq_band_verified": .init(params: pluginWriteRules(["band", "insert", "mode", "parameter", "project_expected_path", "track", "unit", "value"],
                                                                         reasons: channelEQReasons)
                .merging(["target_ref": targetRef, "project_ref": projectRef]) { _, new in new },
                required: [["track", "target_ref"], ["insert", "target_ref"], ["band"], ["parameter"], ["value"],
                           ["unit"], ["mode"], ["project_expected_path"]]),
            "plugins.set_param_verified": .init(params: pluginWriteRules(["insert", "mode", "param", "plugin", "plugin_id", "plugin_name", "project_expected_path", "track", "unit", "value"])
                .merging(["target_ref": targetRef, "project_ref": projectRef]) { _, new in new },
                required: [["track", "target_ref"], ["insert", "target_ref"], ["plugin", "plugin_id", "plugin_name"], ["param"],
                           ["value"], ["mode"], ["project_expected_path"]]),

            "tracks.split_selected_audio": .init(params: [
                "project_ref": .unconstrained("the project reference must be current",
                    sample: .string("prj_lpm_reference")), "target_ref": trackReference,
                "region_name": .enforced(.string, .string("Audio Region")),
                "start": .enforced(.string, .string("1.1.1.1")),
                "end": .enforced(.string, .string("2.1.1.1")),
                "preset": .enforced(.string, .string(ProjectLogic13StemSplitter.Preset.allStems.rawValue),
                    allowed: ProjectLogic13StemSplitter.Preset.allCases.map(\.rawValue)),
                "confirmed": .enforced(.boolean, .bool(true)),
            ], required: [["project_ref"], ["target_ref"], ["region_name"], ["start"], ["end"], ["confirmed"]]),

            // logic_project
            "project.export_status": .init(params: [
                "delivery_id": .enforced(.string, .string("50ea956b-a26e-4ca7-bddb-900d9d11bf5c")),
                "output_root": .enforced(.string, .string("/tmp/Exports")),
                "expected_settings": .enforced(.object, .object([
                    "stems": .object(["include_audio_tail": .bool(false), "include_volume_pan_automation": .bool(true)]),
                ])),
            ], required: [["delivery_id"], ["output_root"]]),
            "project.quit": .init(params: ["confirmed": .enforced(.boolean, .bool(false))], required: []),
            "project.close": .init(params: [
                "confirmed": .enforced(.boolean, .bool(false)),
                "saving": .unconstrained("read as text with yes as the default"),
            ], required: []),
            "project.open": .init(params: ["confirmed": .enforced(.boolean, .bool(false)), "path": .enforced(.scalar, .string("/tmp/lpm-957.logicx"))],
                                  required: [["path"]]),
            "project.save_as": .init(params: ["confirmed": .enforced(.boolean, .bool(false)), "path": .enforced(.scalar, .string("/tmp/lpm-957.logicx"))],
                                     required: [["path"]]),
            "project.cleanup_apply": .init(params: [
                "confirmed": .enforced(.boolean, .bool(true)),
                "step_id": .unconstrained("read as text; one alias that does not read as text is skipped for the other", sample: .string("s1")),
                "stepId": .unconstrained("read as text; one alias that does not read as text is skipped for the other", sample: .string("s1")),
                "name": .unconstrained("read as text when names is absent"),
                "new_name": .unconstrained("read as text when names is absent"),
                "names": .unconstrained("an array of strings or comma-separated text; checked against the plan step"),
            ], required: [["step_id", "stepId"], ["confirmed"]]),
            "project.set_pattern_step_enabled": .init(params: [
                "address": .enforced(.object, .object([
                    "project_path": .string("/tmp/Pattern.logicx"), "region_name": .string("Beat"),
                    "region_location": .string("Region starts at 1 bar  and ends at 2 bars "),
                    "track": .string("Track 1 “Kit”"), "row": .string("01: Kick 1 - C1"), "step": .int(1),
                ])),
                "expected_enabled": .enforced(.boolean, .bool(false)),
                "enabled": .enforced(.boolean, .bool(true)),
            ], required: [["address"], ["expected_enabled"], ["enabled"]]),
            "project.set_pattern_steps_enabled": .init(params: [
                "address": .enforced(.object, .object([
                    "project_path": .string("/tmp/Pattern.logicx"), "region_name": .string("Beat"),
                    "region_location": .string("Region starts at 1 bar and ends at 2 bars"),
                    "track": .string("Track 1 “Kit”"),
                ])),
                "grid_snapshot": .enforced(.string, .string("grid_" + String(repeating: "0", count: 64))),
                "changes": .enforced(.array, .array([.object([
                    "row": .string("01: Kick 1 - C1"), "step": .int(1), "enabled": .bool(true),
                ])])),
            ], required: [["address"], ["grid_snapshot"], ["changes"]]),
            "project.export_adm_bwf": .init(params: [
                "confirmed": .enforced(.boolean, .bool(true)),
                "output_path": .enforced(.string, .string("/tmp/Master.wav")),
                "project_path": .enforced(.string, .string("/tmp/Spatial.logicx")),
                "bed_name": .enforced(.string, .string("Bed")),
                "object_name": .enforced(.string, .string("Object")),
                "expected_frames": .enforced(.integer, .int(192000)),
            ], required: [["bed_name"], ["confirmed"], ["expected_frames"], ["object_name"], ["output_path"], ["project_path"]]),
            "project.export_score_musicxml": .init(params: [
                "confirmed": .enforced(.boolean, .bool(true)),
                "output_path": .enforced(.string, .string("/tmp/Score.musicxml")),
                "project_path": .enforced(.string, .string("/tmp/Score.logicx")),
                "track_name": .enforced(.string, .string("Studio Grand")),
            ], required: [["confirmed"], ["output_path"], ["project_path"], ["track_name"]]),
            "project.set_live_loops_cell_playing": .init(params: [
                "cell_ref": .enforced(.string, .string("cell_" + String(repeating: "0", count: 64))),
                "grid_snapshot": .enforced(.string, .string("loops_" + String(repeating: "0", count: 64))),
                "playing": .enforced(.boolean, .bool(true)),
            ], required: [["cell_ref"], ["grid_snapshot"], ["playing"]]),
            "project.set_chord_quality": .init(params: [
                "project_path": .enforced(.string, .string("/tmp/Chord.logicx")),
                "start_bar": .enforced(.integer, .int(1)),
                "end_bar": .enforced(.integer, .int(2)),
                "expected_chord": .enforced(.string, .string("c major")),
                "quality": .enforced(.string, .string("minor")),
            ], required: [["project_path"], ["start_bar"], ["end_bar"], ["expected_chord"], ["quality"]]),
            "project.set_session_player_chord_source": .init(params: [
                "address": .enforced(.object, .object([
                    "project_path": .string("/tmp/Player.logicx"), "region_name": .string("Keyboard Player - Freely"),
                    "region_location": .string("Region starts at 1 bar and ends at 9 bars"),
                    "track": .string("Track 2 “Piano”"),
                ])),
                "expected_chord_source": .enforced(.string, .string("global")),
                "chord_source": .enforced(.string, .string("region")),
            ], required: [["address"], ["expected_chord_source"], ["chord_source"]]),
            "project.search_browser_patches": .init(params: [
                "project_path": .enforced(.string, .string("/tmp/Browser.logicx")),
                "track_name": .enforced(.string, .string("Inst 2")),
                "query": .enforced(.string, .string("Keyboard")),
            ], required: [["project_path"], ["track_name"], ["query"]]),
            "project.load_browser_patch": .init(params: [
                "project_path": .enforced(.string, .string("/tmp/Browser.logicx")),
                "track_name": .enforced(.string, .string("Inst 2")),
                "query": .enforced(.string, .string("Keyboard")),
                "patch": .enforced(.string, .string("Studio Grand")),
            ], required: [["project_path"], ["track_name"], ["query"], ["patch"]]),
            "project.get_region_smart_tempo": .init(params: [
                "target_ref": .enforced(.string, .string("reg_test")),
            ], required: [["target_ref"]]),
            "project.get_region_gain": .init(params: [
                "target_ref": .enforced(.string, .string("reg_test")),
            ], required: [["target_ref"]]),
            "project.set_region_gain": .init(params: [
                "target_ref": .enforced(.string, .string("reg_test")),
                "expected_gain_db": .enforced(.jsonNumber, .int(0)),
                "gain_db": .enforced(.jsonNumber, .double(-6.0)),
            ], required: [["target_ref"], ["expected_gain_db"], ["gain_db"]]),
            "project.get_region_fade": .init(params: [
                "target_ref": .enforced(.string, .string("reg_test")),
                "edge": .enforced(.string, .string("in"), allowed: ["in", "out"]),
            ], required: [["target_ref"], ["edge"]]),
            "project.set_region_fade": .init(params: [
                "target_ref": .enforced(.string, .string("reg_test")),
                "edge": .enforced(.string, .string("in"), allowed: ["in", "out"]),
                "expected_time_ms": .enforced(.jsonNumber, .int(0)),
                "time_ms": .enforced(.jsonNumber, .int(500)),
            ], required: [["target_ref"], ["edge"], ["expected_time_ms"], ["time_ms"]]),
            "project.edit_region": .init(params: [
                "target_ref": .enforced(.string, .string("reg_test")),
                "expected_start": .enforced(.string, .string("1.1.1.1")),
                "expected_end": .enforced(.string, .string("2.1.1.1")),
                "mode": .enforced(.string, .string("trim"), allowed: ["move", "trim"]),
                "start": .unconstrained("canonical position string; checked with mode and end",
                                        sample: .string("1.2.1.1")),
                "end": .unconstrained("canonical position string; accepted only for trim without start",
                                      sample: .string("1.3.1.1")),
            ], required: [["target_ref"], ["expected_start"], ["expected_end"], ["mode"], ["start", "end"]]),
            "project.inspect_session": .init(params: [
                "snapshot_id": .unconstrained("a value that is not a string is read as no snapshot"),
                "allow_ui_navigation": .enforced(.boolean, .bool(false)),
                "scope": .unconstrained("checked by the inspection request's own parse"),
                "domains": .unconstrained("checked by the inspection request's own parse"),
                "project_ref": projectRef,
            ], required: []),
            "project.plan_session_repair": .init(params: Dictionary(uniqueKeysWithValues: [
                "plan_id", "digest", "snapshot_id", "policy", "names", "on_ambiguity", "allow_create_aux",
                "allow_stack_membership_change", "allow_replace_send",
            ].map { ($0, ParamRule.unconstrained("checked by the repair planner's own parse, which refuses combinations as well as types",
                                                  sample: Self.planSessionRepairSamples[$0])) }),
                // A retained plan by id, or a retained inspection with a policy to plan from.
                required: [["plan_id", "snapshot_id+policy"]]),
            "project.apply_session_repair": .init(params: [
                "plan_id": .unconstrained("checked against the retained canonical plan", sample: .string("plan_unavailable")),
                "digest": .unconstrained("checked against the exact retained digest", sample: .string(String(repeating: "0", count: 64))),
                "confirmed": .unconstrained("must be exactly true before execution", sample: .bool(true)),
                "idempotency_key": .unconstrained("checked by the Saga wire key parser", sample: .string("repair-957")),
            ], required: [["plan_id"], ["digest"], ["confirmed"], ["idempotency_key"]]),

            // logic_system: the saga commands validate their own wire format (they are opted out of
            // the generic unknown-parameter gate).
            "system.saga_preflight": .init(params: ["idempotency_key": .enforced(.string, .string("k-957")), "steps": .enforced(.array, .array([]))],
                                           required: [["idempotency_key"], ["steps"]]),
            "system.saga_execute": .init(params: ["idempotency_key": .enforced(.string, .string("k-957")), "steps": .enforced(.array, .array([])),
                "confirmed_plan_hash": .enforced(.string, .string(String(repeating: "a", count: 64)))],
                                         required: [["idempotency_key"], ["steps"]]),
            "system.saga_status": .init(params: ["idempotency_key": .enforced(.string, .string("k-957"))], required: [["idempotency_key"]]),
            "system.saga_cancel": .init(params: ["idempotency_key": .enforced(.string, .string("k-957"))], required: [["idempotency_key"]]),
        ]
        for op in ["export_plan", "export_run", "export_resume"] {
            var params = Dictionary(uniqueKeysWithValues: [
                "artifact", "artifacts", "bounce_settings", "stem_settings", "collision_policy", "kind", "naming_policy", "outputRoot", "output_root",
                "path", "project", "projects",
            ].map { ($0, ParamRule.unconstrained("checked by ProjectExportPlanner.plan, whose refusals are not yet recorded by kind",
                                                 sample: exportSamples[$0])) })
            if op != "export_plan" { params["confirmed"] = .enforced(.boolean, .bool(false)) }
            // The planner refuses a request with no project or no output folder as invalid_params
            // (ProjectExportPlanner.projectPaths and .outputRoot; #1104 review R3, R3-01).
            contracts["project.\(op)"] = .init(params: params,
                                               required: [["projects", "project", "path"], ["output_root", "outputRoot"]])
        }
        for (tool, ops) in [("tracks", ["mute", "solo", "arm"])] {
            for op in ops {
                contracts["\(tool).\(op)"] = .init(params: [
                    "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
                    "enabled": .enforced(.booleanLike, .bool(true)),
                ], required: [indexGroup])
            }
        }
        contracts["tracks.arm_only"] = .init(params: [
            "index": index(), "track": index(), "target_ref": targetRef, "project_ref": projectRef,
        ], required: [indexGroup])
        return Dictionary(uniqueKeysWithValues: contracts.map { key, value in
            guard let id = OperationID(rawValue: key) else {
                preconditionFailure("#957 parameter contract names no operation: \(key)")
            }
            return (id, value)
        })
    }()
}
