import CryptoKit
import Foundation

/// A native Save A Copy As export. Only fields with a known layout are
/// editable. Unknown sections, repeated records and sample data remain in place.
struct AlchemyPatch: Sendable {
    enum Failure: Error, Equatable {
        case invalidDocument
        case unsupportedLayout(String)
        case unavailable(String)
        case invalidValue(String)
        case routeConflict(String)
    }

    struct Section: Sendable {
        let kind: String
        let ordinal: Int
        let range: Range<Int>
        let fields: [String: [Int]]
    }

    let lines: [String]
    let newline: String
    let sections: [Section]
    let fields: [String: Field]
    let filterProfiles: [String: FilterProfile]
    let effectSetup: EffectSetup
    var rackFilterSettings: [String: [String: String]] { effectSetup.filters }
    let readOnlyZoneValues: [String: Int]
    let readOnlyPairs: [String: [Double]]
    let snapshot: String
    var data: Data { Data(lines.joined(separator: newline).utf8) }

    /// Native Initialize Setting export on Logic 13.0.1, corroborated by
    /// a second Save A Copy As after a separate native reload.
    var isInitialized: Bool {
        snapshot == "0280863b43baaa41e5fe353d96f81af4394b4bd9e143f0f8d8c7ba6ab9f76202"
    }

    init(data: Data) throws {
        guard !data.isEmpty, data.count <= 8 * 1024 * 1024, !data.contains(0),
              let text = String(data: data, encoding: .utf8) else { throw Failure.invalidDocument }
        let eol = text.contains("\r\n") ? "\r\n" : "\n"
        let entries = text.components(separatedBy: eol)
        guard entries.count <= 100_000,
              entries.allSatisfy({ !$0.utf8.contains(13) && !$0.utf8.contains(10) }) else {
            throw Failure.invalidDocument
        }
        let sections = try Self.index(entries)
        guard let header = sections.first, header.kind == "alchemypreset",
              header.fields["Name"]?.count == 1, header.fields["Product"]?.count == 1,
              header.fields["Version"]?.count == 1,
              let product = header.fields["Product"]?.first, entries[product] == "Product = Alchemy",
              let version = header.fields["Version"]?.first, entries[version] == "Version = 166" else {
            throw Failure.unsupportedLayout("header")
        }
        self.newline = eol
        self.lines = entries
        self.sections = sections
        var nativeKeys = [String: Int]()
        var profiles = [String: FilterProfile]()
        var setup = EffectSetup()
        var bindings = try Self.bind(entries, sections, nativeKeys: &nativeKeys,
                                     filterProfiles: &profiles, effectSetup: &setup)
        try Self.bindWaveshapers(entries, sections: sections, setup: &setup, into: &bindings)
        self.effectSetup = setup
        self.filterProfiles = profiles
        self.readOnlyZoneValues = nativeKeys
        self.readOnlyPairs = bindings.compactMapValues(\.nativePair)
        for id in readOnlyPairs.keys {
            guard let field = bindings.removeValue(forKey: id) else { continue }
            if field.pairedSuffix != nil { bindings[id + ".primary"] = field }
        }
        self.fields = bindings
        self.snapshot = Self.fingerprint(entries, header)
    }

    // Installed legacy files may lack <extensions>. Share section boundaries
    // with factory inspection without relaxing native document validation.
    static func indexedSections(_ lines: [String]) throws -> [Section] {
        let markers = lines.indices.filter { lines[$0].hasPrefix("<") && lines[$0].hasSuffix(">") }
        guard let first = markers.first, markers.count <= 8192,
              lines[..<first].allSatisfy({ $0.isEmpty }) else { throw Failure.invalidDocument }
        var counts: [String: Int] = [:]
        var result: [Section] = []
        for (start, end) in zip(markers, Array(markers.dropFirst()) + [lines.endIndex]) {
            let kind = String(lines[start].dropFirst().dropLast())
            let range = (start + 1)..<end
            var fields: [String: [Int]] = [:]
            for index in range {
                let row = lines[index]
                guard !row.hasPrefix(" "), let delimiter = row.range(of: " = ") else { continue }
                let key = String(row[..<delimiter.lowerBound])
                fields[key, default: []].append(index)
            }
            counts[kind, default: 0] += 1
            result.append(Section(kind: kind, ordinal: counts[kind] ?? 0, range: range, fields: fields))
        }
        return result
    }

    private static func index(_ lines: [String]) throws -> [Section] {
        let result = try indexedSections(lines)
        let counts = Dictionary(grouping: result, by: \.kind).mapValues(\.count)
        for kind in ["alchemypreset", "perform", "filters", "master", "morph", "modulators", "extensions"] {
            guard counts[kind] == 1 else { throw Failure.unsupportedLayout(kind) }
        }
        guard counts["source"] == 4,
              let modulators = result.first(where: { $0.kind == "modulators" }) else {
            throw Failure.unsupportedLayout("source")
        }
        for (kind, key) in [("lfo", "LfoNum"), ("ahdsr", "AhdNum")] {
            guard let count = counts[kind], (1...64).contains(count),
                  let positions = modulators.fields[key], positions.count == 1,
                  let index = positions.first, lines[index] == "\(key) = \(count)" else {
                throw Failure.unsupportedLayout(kind)
            }
        }
        return result
    }

    // Logic 13.0.1 indexes these two factory patches after the first
    // export. Match the complete, observed rows for Filter Synth and
    // Futuristic. Keep the original bytes and fingerprint all other tags.
    private static let pendingBrowserTags: Set<String> = [
        "Attribs = 4007,4013,5100,6000,6004,6008,6013,6017,7000,7001,7004,7013,8003,8014,11001",
        "Attribs = 4009,5047,5049,6002,6008,6010,6012,6015,6020,7000,7001,7010,8008,8009,8011,8014,11001",
    ]

    /// Generated copy names and optional padding after the final record
    /// must not break save/reopen comparisons. Include opaque records and
    /// inactive sources as well as the exposed controls.
    private static func fingerprint(_ lines: [String], _ header: Section) -> String {
        let skip = Set(["Name", "Author", "PresetId", "SrchAttr", "SrchText", "SrchCols", "Browse1", "Browse2"]
            .flatMap { header.fields[$0] ?? [] })
        // Logic 13.0.1 writes this browser flag when reopening a project.
        // Keep a single empty attribute and its observed default equivalent.
        let attributes = header.fields["Attribs"] ?? []
        let records = lines.indices.compactMap { index -> String? in
            if skip.contains(index) { return nil }
            if attributes.count == 1, attributes.first == index {
                if lines[index] == "Attribs = 1" { return "Attribs = " }
                if Self.pendingBrowserTags.contains(lines[index]) {
                    return "Attribs = 1," + String(lines[index].dropFirst("Attribs = ".count)) + ",30000,30026"
                }
            }
            return lines[index]
        }
        let content = records.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return SHA256.hash(data: Data(content.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// A second comparison for sound persistence only. Logic can add the
    /// browser flag at either end, and add its pair of indexing tags. Keep
    /// the exact snapshot for every write authorization, including tags.
    var soundFingerprint: String {
        guard let header = sections.first, let tags = header.fields["Attribs"], tags.count == 1,
              let index = tags.first else { return snapshot }
        var codes = lines[index].dropFirst("Attribs = ".count).split(separator: ",", omittingEmptySubsequences: false)
        if codes.suffix(2).elementsEqual(["30000", "30026"]) { codes.removeLast(2) }
        if codes.first == "1" { codes.removeFirst() } else if codes.last == "1" { codes.removeLast() }
        guard codes.count >= 2, codes.allSatisfy({ code in
            guard let number = Int(code) else { return false }
            return (1000..<30000).contains(number) && String(number) == code
        }) else { return snapshot }
        var rows = lines
        rows[index] = "Attribs = " + codes.joined(separator: ",")
        return Self.fingerprint(rows, header)
    }

    // Read the current export only. Logic can add these rows on import or
    // replace legacy values. They are neither editable parameters nor proof
    // of the hardware or project MIDI configuration.
    static func midiExtensions(_ lines: [String], _ section: Section) -> [String: String] {
        var result = [String: String]()
        for key in ["MidiMonoMode", "MidiMonoPitchbendRange", "MIDICtrlA", "MIDICtrlB",
                    "MIDICtrlC", "MIDICtrlD", "MIDICtrlBipolar", "HasMidiCC74AutoAssignment"] {
            guard let indices = section.fields[key], indices.count == 1,
                  let index = indices.first else { return [:] }
            let raw = lines[index].dropFirst(key.count + 3)
            guard let value = UInt(raw), String(value) == raw else { return [:] }
            result[key] = String(raw)
        }
        return result
    }

    private var midiExtensions: [String: String] {
        guard let section = sections.first(where: { $0.kind == "extensions" }) else { return [:] }
        return Self.midiExtensions(lines, section)
    }

    func report() -> [String: Any] {
        let values = fields.mapValues { $0.decoded }
        var storedAssets = [String: String]()
        for (id, field) in fields {
            guard case .asset(let asset) = field.kind else { continue }
            if asset.storedLabel(field.text) != nil {
                storedAssets[id] = field.text
            } else if let value = values[id] as? String, value.hasPrefix("unverified_sha256_") {
                storedAssets[id] = value
            }
        }
        var choices = fields.compactMapValues { $0.kind.choices }
        for id in Self.arpPatterns where fields[id] != nil { choices[id] = Self.arpPositions }
        let sources = availableSources
        let routes: [[String: Any]] = fields.keys.sorted().flatMap { id in
            fields[id]?.routes.map { $0.report(destination: id, sources: sources) } ?? []
        }
        return [
            "snapshot": snapshot,
            "sound_fingerprint": soundFingerprint,
            "initialized": isInitialized,
            "effect_presets": Part.effects,
            "round_robin_orders": roundRobinOrders,
            "additive_effect_slots": additiveEffectSlots,
            "spectral_effect_types": Self.spectralEffectTypes.map { $0.report },
            "envelope_follower_inputs": Self.followerInputs,
            "pattern_presets": Part.patterns,
            "source_send_destinations": Self.sendDestinations.enumerated().map { index, pair -> [String: Any] in
                ["index": index, "left": pair.left, "right": pair.right]
            },
            "rack_filter_settings": rackFilterSettings,
            "read_only_effect_settings": effectSetup.readOnly,
            "filter_versions": filterProfiles.mapValues { $0.version },
            "filter_fat_types": filterFatTypes,
            "read_only_zone_values": readOnlyZoneValues,
            "loop_end_exclusive_seconds": fields.compactMapValues { field -> Double? in
                if case .loopPoints(let limit) = field.kind { return limit }
                return nil
            },
            "read_only_saved_settings": savedSettings,
            "read_only_midi_extensions": midiExtensions,
            "read_only_performance": AlchemyFactoryPerformance(lines, installed: false)?.header ?? [:],
            "read_only_compatibility": AlchemyFactoryCompatibility(lines)?.report ?? [:],
            "read_only_spectral_noise_gain": AlchemySpectralGain(lines)?.values ?? [:],
            "read_only_pairs": readOnlyPairs,
            "read_only_asset_references": storedAssets,
            "parameters": values,
            "units": fields.mapValues { $0.kind.unit },
            "normalized_range": ["minimum": 0, "maximum": 1],
            "normalized_decimal_places": fields.compactMapValues { field -> Int? in
                if case let .normalized(places) = field.kind { return places }
                return nil
            },
            "route_depth_decimal_places": 4,
            "routes": routes,
            "samples": samples,
            "choices": choices,
            "route_destinations": fields.filter { $0.value.modulatable }.keys.sorted(),
            "route_sources": sources.keys.sorted(),
        ]
    }

    // Logic clamps these four saved counts when a lower global limit
    // is loaded. Make the same change before import so the complete native
    // fingerprint must still match. Never change them for a source edit.
    private func capVoiceCounts(_ limit: Int, in candidate: inout [String]) throws {
        guard let master = sections.first(where: { $0.kind == "master" }) else {
            throw Failure.unsupportedLayout("master")
        }
        let keys = ["NmViPho3", "NmViPho4", "NmViPad1", "NmViPad2"]
        guard keys.contains(where: { master.fields[$0] != nil }) else { return }
        for key in keys {
            guard let rows = master.fields[key], rows.count == 1, let row = rows.first,
                  let count = Int(lines[row].dropFirst(key.count + 3)), (1...32).contains(count),
                  lines[row] == "\(key) = \(count)" else { throw Failure.unsupportedLayout(key) }
            if count > limit { candidate[row] = "\(key) = \(limit)" }
        }
    }

    /// A batch either parses and validates as a whole or leaves self unchanged.
    /// Replacements run from the end, so route insertion never shifts a later
    /// edit onto another source, snapshot or control.
    mutating func apply(changes: [String: Any]) throws {
        guard (1...128).contains(changes.count) else { throw Failure.invalidValue("changes") }
        for name in ["split_group", "merge_groups"] where changes[name] != nil {
            guard let source = changes[name] as? String,
                  changes["split_group"] == nil || changes["merge_groups"] == nil else {
                throw Failure.invalidValue(name)
            }
            self = try regroup(source, split: name == "split_group", changes: changes.filter { $0.key != name })
            return
        }
        if let value = changes["round_robin"] {
            var proposed = self
            let rest = changes.filter { $0.key != "round_robin" }
            if !rest.isEmpty { try proposed.apply(changes: rest) }
            self = try proposed.settingRoundRobin(value)
            return
        }
        if let value = changes["insert_modulators"] {
            var proposed = try growingModulators(value)
            let rest = changes.filter { $0.key != "insert_modulators" }
            if !rest.isEmpty { try proposed.apply(changes: rest) }
            self = proposed
            return
        }
        for name in ["insert_effect", "insert_pattern"] {
            if let value = changes[name] {
                var proposed = try addingPart(name, value: value)
                let rest = changes.filter { $0.key != name }
                if !rest.isEmpty { try proposed.apply(changes: rest) }
                self = proposed
                return
            }
        }
        if let target = changes["resize_steps"] {
            self = try resizingSteps(target, changes: changes)
            return
        }
        if let routes = changes["routes"] as? [[String: Any]],
           var proposed = try addingFollowers(for: routes) {
            try proposed.apply(changes: changes)
            self = proposed
            return
        }
        let (resolved, resets) = try resolvingSpectralEffects(changes)
        var edits: [String: Field] = [:]
        for id in resolved.keys.sorted() where id != "routes" {
            guard var field = fields[id], let value = resolved[id] else { throw Failure.unavailable(id) }
            field.text = try field.kind.encode(value, id: id)
            edits[id] = field
        }
        if let routeEdits = changes["routes"] {
            try applyRoutes(routeEdits, to: &edits)
        }
        var candidate = lines
        // Mirror selectors before variable-length route edits shift indices.
        for (id, field) in edits where id.hasSuffix(".send_destination") {
            guard let rows = Self.sendRows(lines, sections, key: field.key) else {
                throw Failure.unavailable(id)
            }
            for row in rows { candidate[row] = "\(field.key) = \(field.text)" }
        }
        if let voices = edits["master.voices"], let limit = Int(voices.text),
           voices.text != fields["master.voices"]?.text {
            try capVoiceCounts(limit, in: &candidate)
        }
        for field in edits.values.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            if case .loopPoints = field.kind {
                let index = field.range.lowerBound
                let points = lines[index].split(separator: "\t")
                let row = [String(points[0]), field.text, String(points[3]), ""].joined(separator: "\t")
                candidate[index] = row
                candidate[index + 3] = row
            } else {
                candidate.replaceSubrange(field.range, with: field.rendered)
            }
        }
        let parsed = try Self(data: Data(candidate.joined(separator: newline).utf8))
        try parsed.checkAvailability(changed: Set(edits.keys).subtracting(resets))
        self = parsed
    }
}

extension AlchemyPatch {
    /// Logic retained the controller numbers and returned 1 for CC74 auto-assignment on user load.
    /// Compare them before submission, including all four CC numbers.
    var midiConfiguration: [String]? {
        let values = midiExtensions
        let keys = ["MidiMonoMode", "MidiMonoPitchbendRange", "MIDICtrlA", "MIDICtrlB", "MIDICtrlC", "MIDICtrlD",
                    "HasMidiCC74AutoAssignment"]
        let configuration = keys.compactMap { values[$0] }
        return configuration.count == keys.count ? configuration : nil
    }

    var analysisSource: String? {
        let owners = managedAnalysisSources
        return owners.count == 1 ? owners.first : nil
    }
}
