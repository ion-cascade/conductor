import Foundation

extension AlchemyPatch {
    // Native exports can retain these wheel assignments. They remain
    // readable and replaceable, never choices for a new assignment.
    private static let storedWheelTargets = [18, 19, 21, 23, 24, 25, 26, 27]

    static let sourceIDs = ["a", "b", "c", "d"]

    // Each pair is ordered by SFilMix at 0 and 1. ACP selectors group
    // by effects rack, alternating filters within each rack.
    static let sendDestinations: [(left: String, right: String)] = [
        ("filter.1", "filter.2"),
        ("filter.1", "effects.2"), ("filter.2", "effects.2"),
        ("filter.1", "effects.3"), ("filter.2", "effects.3"),
        ("filter.1", "effects.4"), ("filter.2", "effects.4"),
        ("filter.1", "effects.5"), ("filter.2", "effects.5")
    ]

    // Logic writes the four send selectors to every source and imports
    // the last set. Bind only canonical copies, never guess a winner.
    static func sendRows(_ lines: [String], _ sections: [Section], key: String) -> [Int]? {
        let rows = sections.filter { $0.kind == "source" }.compactMap { section -> Int? in
            guard let indices = section.fields[key], indices.count == 1 else { return nil }
            return indices.first
        }
        guard rows.count == 4, let first = rows.first,
              rows.allSatisfy({ lines[$0] == lines[first] }),
              sendDestinations.indices.contains(where: { lines[first] == "\(key) = \($0)" }) else { return nil }
        return rows
    }

    // Native grid indices observed separately for each axis. Grid
    // selection does not quantize the existing points.
    static let mapSnapX = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 16, 17, 20, 25, 33, 34]
    static let mapSnapY = [0, 1, 2, 3, 4, 5, 6, 8, 9, 12, 13, 16, 17, 20, 24, 25, 30, 32, 34]

    static let arpPatterns = (["global"] + sourceIDs).map { "arp.\($0).pattern" }
    static let arpPositions = (0...15).map { (Double($0) * 10000 / 15).rounded() / 10000 }

    /// Map only native Version 166 fields. Normalized ACP values are not the
    /// physical units on the editor (seconds, Hz, semitones or decibels).
    static func bind(_ lines: [String], _ sections: [Section], nativeKeys: inout [String: Int],
                     filterProfiles: inout [String: FilterProfile],
                     effectSetup: inout EffectSetup) throws -> [String: Field] {
        var result: [String: Field] = [:]
        var sourceID: String?
        let sequencerCount = activeSequencers(lines, sections)
        let spectralFlags = sections.filter { $0.kind == "extensions" }.flatMap { $0.fields["LegacySpectralFX"] ?? [] }
        let modernSpectral = spectralFlags.count == 1 && lines[spectralFlags[0]] == "LegacySpectralFX = 0"
        var zone = 0
        for (position, section) in sections.enumerated() {
            let suffixes = Field.pairedSuffixes(lines, section)
            func add(_ id: String, _ key: String, _ kind: Kind = .normalized(4),
                     route: Bool = false, index: Int = 0, count: Int = 1) throws {
                guard let positions = section.fields[key], positions.count == count,
                      positions.indices.contains(index), result[id] == nil else {
                    throw Failure.unsupportedLayout(id)
                }
                result[id] = try Field(lines, index: positions[index], key: key,
                                       kind: kind, modulatable: route,
                                       fixedSuffix: suffixes[key])
            }

            func optional(_ id: String, _ key: String, _ kind: Kind = .normalized(4)) throws {
                if section.fields[key] != nil { try add(id, key, kind) }
            }

            switch section.kind {
            case "envfollow":
                guard measuredFollower(lines, sections, section) else { continue }
                try add("envelope_follower.\(section.ordinal).input", "EfSrc", .index(Array(followerInputs.indices)))
                try add("envelope_follower.\(section.ordinal).gain", "EfGain")
                try add("envelope_follower.\(section.ordinal).attack", "EfAttck")
                try add("envelope_follower.\(section.ordinal).release", "EfRelse")
            case "seq":
                guard section.ordinal <= sequencerCount else { continue }
                try bindSteps(lines, section, into: &result)
                let prefix = "sequencer.\(section.ordinal)."
                try optional(prefix + "trigger", "SeqTrig", .index([0, 1, 2]))
                try optional(prefix + "quantize", "SeqQuant", .index([0, 4, 7, 8, 12, 16, 21, 24, 32]))
                try optional(prefix + "duration", "SeqDur", .index([5, 10, 11, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 24, 27]))
                for (name, key) in [("shuffle", "SeqShuff"), ("attack", "SeqAttck"),
                                    ("sustain", "SeqSustn"), ("release", "SeqRelse")] {
                    try optional(prefix + name, key)
                }
            case "modmap":
                try bindCurve(lines, section, into: &result)
                let prefix = "modulation_map.\(section.ordinal)."
                try optional(prefix + "snap_x", "MmpSnapX", .index(mapSnapX))
                try optional(prefix + "snap_y", "MmpSnapY", .index(mapSnapY))
                try optional(prefix + "mode", "MmpMode", .index([0, 1]))
            case "mseg":
                try bindCurve(lines, section, into: &result)
                let prefix = "mseg.\(section.ordinal)."
                try optional(prefix + "trigger", "MsgTrig", .index([0, 1, 2]))
                try optional(prefix + "sync", "MsgSync", .toggle)
                try optional(prefix + "snap", "MsgSnap", .index([0, 1, 2, 7, 8, 16]))
                try optional(prefix + "loop", "MsgLoop", .index(Array(0...3)))
            case "effects":
                guard section.ordinal == 1 else { throw Failure.unsupportedLayout("effects") }
                effectSetup = try bindEffects(lines, section, into: &result)
                // Rack 1 is Main. The four auxiliary racks follow in A–D order.
                for (offset, letter) in ["A", "B", "C", "D"].enumerated() {
                    try optional("effects.\(offset + 2).main_mix", "EfxMast" + letter)
                }
            case "arp":
                try bindSteps(lines, section, into: &result)
                try add("arp.source", "ArpSourc", .index(Array(0...4)))
                for (id, key) in [("level", "ArpAmp"), ("pan", "ArpPan"), ("tune_coarse", "ArpTCrs"),
                                  ("tune_fine", "ArpTFine"), ("source_mix", "ArpSrc")] {
                    try add("arp." + id, key)
                }
                // Global followed by four independent source banks. Refuse
                // ambiguous counts before assigning an ordinal to any record.
                for (i, bank) in (["global"] + sourceIDs).enumerated() {
                    let prefix = "arp." + bank + "."
                    for (id, key) in [("rate", "ArpRate"), ("swing", "ArpShuff"), ("sustain", "ArpSustn"),
                                      ("mode", "ArpMode"), ("octaves", "ArpOct"), ("velocity", "ArpKVel"),
                                      ("split", "ArpSplit"), ("latch", "ArpLatch"), ("pattern", "ArpCur")] {
                        try add(prefix + id, key, index: i, count: 5)
                    }
                    try add(prefix + "sync", "ArpSync", .toggle, index: i, count: 5)
                    try add(prefix + "trigger", "ArpTrig", .toggle, index: i, count: 5)
                    try add(prefix + "quantize", "ArpQuant", .index([0, 4, 6, 8, 12, 24]), index: i, count: 5)
                }
            case "zone":
                zone += 1
                guard let sourceID, let reference = section.fields["ZnFile"]?.first,
                      lines[reference] != "ZnFile = " else { continue }
                let prefix = "source." + sourceID + ".zone.\(zone)."
                for (id, key) in [("key", "ZnKey"), ("low_key", "ZnLoKey"), ("high_key", "ZnHiKey"),
                                  ("low_velocity", "ZnLoVel"), ("high_velocity", "ZnHiVel")] {
                    if let raw = preservedZoneValue(lines, section, key: key) {
                        nativeKeys[prefix + id] = raw
                    } else {
                        try optional(prefix + id, key, .midi)
                    }
                }
                // Logic 13.0.1 attenuates notes near Lo Vel with ZnFadeT
                // and near Hi Vel with ZnFadeB. Use the inspector edges.
                for (id, key) in [("fade_left", "ZnFadeL"), ("fade_right", "ZnFadeR"),
                                  ("fade_bottom", "ZnFadeT"), ("fade_top", "ZnFadeB")] {
                    try optional(prefix + id, key, .midi)
                }
                try optional(prefix + "fade_mode", "ZnFadMod", .index([0, 1]))
                try optional(prefix + "loop_mode", "ZnLoopMd", .index(Array(0...6)))
                if let field = try loopPoints(lines, zone: section) {
                    result[prefix + "loop_points_seconds"] = field
                }
                if let switches = section.fields["ZnLoopXE"], let row = switches.first,
                   section.fields["ZnLoopXF"] != nil {
                    guard switches.count == 1, let flag = Int(lines[row].dropFirst("ZnLoopXE = ".count)) else {
                        throw Failure.unsupportedLayout("ZnLoopXE")
                    }
                    if flag == 0 || flag == 1 {
                        try add(prefix + "loop_crossfade", "ZnLoopXE", .toggle)
                        try add(prefix + "loop_crossfade_seconds", "ZnLoopXF", .loopFade)
                    } else {
                        // Some installed patches carry non-Boolean legacy flags.
                        nativeKeys[prefix + "loop_crossfade"] = flag
                    }
                }
                for (id, key) in [("pan", "ZnPan"), ("volume", "ZnVolume"),
                                  ("tune_coarse", "ZnTunCrs"), ("tune_fine", "ZnTunFin")] {
                    try optional(prefix + id, key, .normalized(3))
                }
            case "source":
                zone = 0
                sourceID = sourceIDs[section.ordinal - 1]
                let prefix = "source." + sourceIDs[section.ordinal - 1] + "."
                let sendKey = "S" + sourceIDs[section.ordinal - 1].uppercased() + "EfxRot"
                if sendRows(lines, sections, key: sendKey) != nil {
                    try add(prefix + "send_destination", sendKey, .index(Array(sendDestinations.indices)))
                }
                let zones = sections[(position + 1)...].prefix { $0.kind == "zone" }
                if let groups = SampleGroups(lines, section, zones: zones) {
                    try groups.bind(lines, prefix: prefix, into: &result)
                }
                for (id, key) in [
                    ("enabled", "SOn"), ("oscillator.enabled", "SVAOn"), ("noise.enabled", "SNsOn"),
                    ("additive.enabled", "SAdOn"), ("granular.enabled", "SGrOn"),
                    ("stereo", "SStereo"),
                ] {
                    try add(prefix + id, key, .toggle)
                }
                try add(prefix + "key_tracking", "SKeyTrk", .tracking)
                try optional(prefix + "filter_parallel", "SFiPar", .toggle)
                try optional(prefix + "additive.amplitude_shape", "SAdAmpS", .asset(.amplitude))
                try optional(prefix + "additive.pan_shape", "SAdPanS", .asset(.pan))
                try optional(prefix + "additive.pitch_shape", "SAdPitS", .asset(.pitch))
                try optional(prefix + "spectral.amplitude_shape", "SSpAmpS", .asset(.spectral))
                try optional(prefix + "additive.waveform", "SAdShpe", .asset(.oscillator))
                try optional(prefix + "noise.waveform", "SNsShpe", .asset(.noise))
                try optional(prefix + "granular.window", "SGrWind", .asset(.window))
                for n in 1...4 {
                    try optional(prefix + "formant.synthesis.shape_\(n)", "SFmtSS\(n)", .asset(.formant))
                }
                try optional(prefix + "additive.detune", "SAdDet", .normalized(3))
                try optional(prefix + "wait", "SWait")
                try optional(prefix + "additive.shape_mode", "SAdShMd", .index([0, 1]))
                // Four controls per partial effect. The type IDs are slot
                // specific. Zero denotes an empty slot, not an active effect.
                let types = [[1, 2, 3, 4], [0, 6, 9, 10, 11, 12], [0, 15, 16, 17]]
                for (index, choices) in types.enumerated() {
                    let slot = index + 1
                    let base = prefix + "additive.effect.\(slot)."
                    try optional(base + "type", "SAdEfT\(slot)", .index(choices))
                    try optional(base + "enabled", "SAdE\(slot)On", .toggle)
                    for n in 1...4 {
                        try optional(base + "parameter.\(n)", "SAdEP\(index * 4 + n)")
                    }
                }
                for (group, flag, controls) in [
                    ("formant.analysis", "SFmtAOn", [("shift", "SFmtASh"), ("size", "SFmtASi"),
                        ("smooth", "SFmtASm"), ("key_tracking", "SFmtAKT"), ("centre", "SFmtACe")]),
                    ("formant.synthesis", "SFmtSOn", [("shift", "SFmtSSh"), ("size", "SFmtSSi"),
                        ("centre", "SFmtSCe"), ("select", "SFmtSSe")]),
                    ("pitch_correction", "SPCorOn", [("amount", "SPCorAm"), ("speed", "SPCorSp")])
                ] {
                    try optional(prefix + group + ".enabled", flag, .toggle)
                    for (id, key) in controls { try optional(prefix + group + "." + id, key) }
                }
                try optional(prefix + "granular.reverse", "SGrSRev", .toggle)
                try optional(prefix + "granular.offset", "SGrStOf")
                try optional(prefix + "spectral.enabled", "SSpOn", .toggle)
                try optional(prefix + "spectral.mode", "SSpMode", .mode(["0", "1"]))
                if modernSpectral {
                    try bindSpectralEffects(lines, section, prefix: prefix, into: &result)
                }
                try optional(prefix + "spectral.key_tracking", "SSpKtrk", .toggle)
                for (id, key) in [("level", "SSpVol"), ("amplitude", "SSpAmp"),
                                  ("high_pass", "SSpHp"), ("low_pass", "SSpLp")] {
                    try optional(prefix + "spectral." + id, key)
                }
                try add(prefix + "waveform", "SVAShpe", .asset(.oscillator))
                try add(prefix + "granular.mode", "SGrMode", .mode(["0", "1"]))
                try add(prefix + "additive.mode", "SAdMode", .mode(["0", "1"]))
                for (id, key) in [
                    ("level", "SAmp"), ("pan", "SPan"), ("tune_coarse", "STunCrs"),
                    ("tune_fine", "STunFin"), ("filter_mix", "SFilMix"),
                    ("position", "SPos"), ("stretch", "SStrtch"),
                    ("oscillator.level", "SVAVol"), ("oscillator.symmetry", "SVASym"),
                    ("oscillator.phase", "SVAPhas"), ("oscillator.unison", "SVAUnis"),
                    ("oscillator.voices", "SVANOsc"), ("oscillator.sync", "SVASync"),
                    ("noise.level", "SNsVol"), ("noise.high_pass", "SNsHp"), ("noise.low_pass", "SNsLp"),
                    ("additive.level", "SAdVol"), ("additive.symmetry", "SAdSym"),
                    ("additive.pitch_variation", "SAdPVar"), ("additive.partials", "SAdNOsc"),
                    ("additive.pitch", "SAdPtch"), ("additive.amplitude", "SAdAmp"),
                    ("additive.pan", "SAdPan"),
                    ("granular.level", "SGrVol"), ("granular.size", "SGrSize"),
                    ("granular.density", "SGrDens"), ("granular.random_time", "SGrRTim"),
                    ("granular.random_pan", "SGrRPan"), ("granular.taps", "SGrTaps"),
                    ("granular.spacing", "SGrSpac"), ("sampler.level", "SSampVl"),
                ] {
                    try add(prefix + id, key, route: true)
                }
                for n in 1...3 {
                    let base = prefix + "filter.\(n)."
                    try add(base + "enabled", "SF\(n)On", .toggle)
                    var types = [0, 4, 11, 13, 21, 26, 28, 29, 30, 32, 33, 34, 35, 36, 37]
                    if let profile = try filterProfile(lines, section: section, stem: "SF\(n)") {
                        if profile.version == 1 { types.insert(2, at: 1) }
                        try add(base + "fat", "SF\(n)Fat", .toggle)
                        filterProfiles[String(base.dropLast())] = profile
                    }
                    try optional(base + "type", "SF\(n)Type", .index(types))
                    try add(base + "cutoff", "SF\(n)Cut", route: true)
                    try add(base + "resonance", "SF\(n)Res", route: true)
                    try add(base + "drive", "SF\(n)Drv", route: true)
                }
            case "filters":
                for n in 1...2 {
                    let prefix = "filter.\(n)."
                    try add(prefix + "enabled", "F\(n)On", .toggle)
                    try add(prefix + "type", "F\(n)Type", .index([0, 1, 2, 3, 4, 6, 7, 9, 10, 11, 12, 13, 15, 16, 17, 18, 19, 20, 21, 23, 24, 26, 28, 29, 32, 33, 34, 36, 37]))
                    if let profile = try filterProfile(lines, section: section, stem: "F\(n)") {
                        try add(prefix + "fat", "F\(n)Fat", .toggle)
                        filterProfiles[String(prefix.dropLast())] = profile
                    }
                    try add(prefix + "cutoff", "F\(n)Cut", route: true)
                    try add(prefix + "resonance", "F\(n)Res", route: true)
                    try add(prefix + "drive", "F\(n)Drive", route: true)
                    try add(prefix + "mix", "F\(n)FxMix", route: true)
                    try optional(prefix + "effects_destination", "F\(n)EfxRot", .index(Array(0...4)))
                }
                try add("filter.series_mix", "FSerMix", route: true)
            case "master":
                try bindVoiceRanges(lines, section, into: &result)
                func voice(_ prefix: String, _ key: String) throws {
                    let global = key.isEmpty
                    try optional(prefix + "portamento", global ? "Porto" : key + "Porta")
                    try optional(prefix + "play_mode", global ? "PlayMode" : key + "PlayMd", .index([0, 1, 2]))
                    try optional(prefix + "portamento_mode", global ? "PortMode" : key + "PortMd", .index([0, 1]))
                    try optional(prefix + "voices", global ? "NmVoices" : key + "NmVoc", .index(Array(1...32)))
                    try optional(prefix + "priority", global ? "Priority" : key + "Priori", .index([0, 1, 2, 3]))
                }
                try voice("master.", "")
                if result["master.per_source_voices"] != nil {
                    for (i, name) in sourceIDs.enumerated() {
                        try voice("source.\(name).", "S\(i + 1)")
                    }
                }
                try add("master.volume", "Volume")
                try add("master.amplitude", "Amp", route: true)
                try add("master.pan", "Pan", route: true)
                try add("master.tune_coarse", "TuneCrs", route: true)
                try add("master.tune_fine", "TuneFine", route: true)
            case "ahdsr":
                let prefix = "envelope.\(section.ordinal)."
                try add(prefix + "sync", "AhdSync", .toggle)
                try optional(prefix + "trigger", "AhdTrig", .index([0, 1, 2]))
                try optional(prefix + "attack_curve", "AhdAttcS", .index(Array(0...4)))
                try optional(prefix + "decay_curve", "AhdDecaS", .index(Array(0...4)))
                try optional(prefix + "release_curve", "AhdRelsS", .index(Array(0...4)))
                try add(prefix + "attack", "AhdAttck")
                try add(prefix + "hold", "AhdHold")
                try add(prefix + "decay", "AhdDecay")
                try add(prefix + "sustain", "AhdSustn")
                try add(prefix + "release", "AhdRelse")
            case "lfo":
                let prefix = "lfo.\(section.ordinal)."
                try optional(prefix + "waveform", "LfoShape", .asset(.lfo))
                try add(prefix + "bipolar", "LfoBiPol", .toggle)
                try add(prefix + "sync", "LfoSync", .toggle)
                try optional(prefix + "trigger", "LfoTrig", .index([0, 1, 2]))
                try add(prefix + "rate", "LfoRate")
                try add(prefix + "attack", "LfoAttck")
                try add(prefix + "delay", "LfoDelay")
                try add(prefix + "phase", "LfoPhase")
            case "extensions":
                // Logic writes these at the end of the export, outside
                // both the source blocks and the main morph section.
                let midi = midiExtensions(lines, section)
                if let flag = midi["MIDICtrlBipolar"], flag == "0" || flag == "1" {
                    try add("midi.controller_bipolar", "MIDICtrlBipolar", .toggle)
                }
                try optional("morph.auto_gain", "MorAutoGain", .toggle)
                try optional("morph.time_align", "MorTimeAlign", .toggle)
                try optional("master.output_limiter", "OutputLimiterOn", .toggle)
                try optional("arp.global.cycle_reset", "SAArpCycleReset", .toggle)
                let timing = hasSourceTiming(lines, section)
                let tempo = timing && hasSourceTempo(lines, section)
                for (index, source) in sourceIDs.enumerated() {
                    let key = source.uppercased()
                    let prefix = "source.\(source)."
                    if timing {
                        if tempo { try add(prefix + "SSTempo", key + "-SSTempo", .normalized(8)) }
                        try add(prefix + "end", key + "-End")
                        try add(prefix + "granular.GrTDel", key + "-GrTDel")
                        try add(prefix + "granular.GrTInt", key + "-GrTInt")
                    }
                    try optional(prefix + "noise.tune", key + "-NsTun")
                    try optional(prefix + "oscillator.wide_unison", key + "-VAWideUnison", .toggle)
                    try optional(prefix + "granular.sync", "S\(index + 1)GrSync", .toggle)
                    try optional("arp.\(source).cycle_reset", "S\(index + 1)ArpCycleReset", .toggle)
                }
            case "morph":
                try add("morph.mode", "MorAll", .mode(["0", "1", "2", "3", "4", "5"]))
                try add("morph.linear_mode", "MorLinMd", .mode(["0", "1", "2"]))
                for (id, key) in [("time", "Time"), ("pitch", "Ptch"), ("additive", "Add"),
                                  ("spectral", "Spec"), ("filter", "Filt"), ("granular", "Gran")] {
                    try optional("morph." + id + ".x", "Mor" + key + "X")
                    try optional("morph." + id + ".y", "Mor" + key + "Y")
                }
                try optional("morph.ep_crossfade", "EPXfade", .toggle)
                try add("morph.lock", "MorLock", .toggle)
                try add("morph.x", "MorAllX", route: true)
                try add("morph.y", "MorAllY", route: true)
                for (index, source) in sourceIDs.enumerated() {
                    try add("morph.\(source).enabled", "S\(index + 1)MorOn", .toggle)
                }
            case "perform":
                // A stored factory assignment can be replaced without offering
                // that unverified value as a write. Keep 16 and unknown layouts out.
                let targets = Array(0...15) + [17]
                let bank = AlchemyFactoryPerformance(lines, installed: false)
                if let bank, let raw = bank.header["PerModWl"], let index = Int(raw),
                   String(index) == raw, targets.contains(index) || storedWheelTargets.contains(index) {
                    try add("performance.mod_wheel_target", "PerModWl", .index(targets))
                }
                if let bank, let time = bank.header["PerTime"], let value = Double(time),
                   (try? Kind.normalized(3).encode(value, id: "performance.time")) == time {
                    try add("performance.time", "PerTime", .normalized(3))
                }
                try optional("performance.remix_rate", "RemxRate", .normalized(3))
                try add("performance.x", "_RemixX", .normalized(3))
                try add("performance.y", "_RemixY", .normalized(3))
                for n in 1...8 {
                    let macro = "performance.macro.\(n)."
                    try optional(macro + "label", "Cont\(n)Lbl", .label(allowEmpty: false))
                    try optional(macro + "automatic_label", "Lbl\(n)Ato", .toggle)
                    try optional(macro + "locked", "Ctl\(n)Lock", .toggle)
                    try optional("performance.snapshot.\(n).label", "Pad\(n)Lbl", .label(allowEmpty: false))
                }
                for pad in 1...2 {
                    for (offset, axis) in ["x", "y"].enumerated() {
                        let prefix = "performance.pad.\(pad).\(axis)."
                        try add(prefix + "label", "_XyPad\(pad)\(axis)", .label(allowEmpty: true), count: 10)
                        let number = 9 + (pad - 1) * 2 + offset
                        try optional(prefix + "automatic_label", "Lbl\(number)Ato", .toggle)
                        try optional(prefix + "locked", "Xy\(pad)\(axis)Lock", .toggle)
                    }
                }
                for (i, pair) in [("attack", "Atk"), ("decay", "Dcy"), ("sustain", "Sus"), ("release", "Rel")].enumerated() {
                    let prefix = "performance." + pair.0 + "."
                    try optional(prefix + "label", "PAhdLbl\(i + 1)", .label(allowEmpty: false))
                    try optional(prefix + "locked", pair.1 + "Lock", .toggle)
                }
                // Logic exposes the final bank in Controls. The preceding
                // eight are transform snapshots. XY values have a label first.
                for bank in 0...8 {
                    let prefix = bank == 8 ? "performance." : "performance.snapshot.\(bank + 1)."
                    for n in 1...8 {
                        try add(prefix + "macro.\(n)", "_Contrl\(n)", .normalized(3), index: bank, count: 9)
                    }
                    for pad in 1...2 {
                        for axis in ["x", "y"] {
                            try add(prefix + "pad.\(pad).\(axis)", "_XyPad\(pad)\(axis)",
                                    .normalized(3), index: bank + 1, count: 10)
                        }
                    }
                    for (id, key) in [
                        ("attack", "_EnvAtt"), ("decay", "_EnvDec"), ("sustain", "_EnvSust"),
                        ("release", "_EnvRel"), ("volume", "PerVol"),
                    ] {
                        try add(prefix + id, key, .normalized(3), index: bank, count: 9)
                    }
                }
            default: continue
            }
        }
        // Check only published bindings. Some effect layouts intentionally
        // retain unknown type rows without binding them to editable fields.
        for (id, field) in result {
            guard case .index(let choices) = field.kind else { continue }
            guard let value = Int(field.text), String(value) == field.text,
                  choices.contains(value) || (id == "performance.mod_wheel_target" && storedWheelTargets.contains(value))
            else { throw Failure.unsupportedLayout(id) }
        }
        return result
    }

    /// A complete bank is needed to switch voice mode. Retain the global
    /// controls on older, global-only exports. Never infer a missing range.
    private static func bindVoiceRanges(_ lines: [String], _ section: Section,
                                        into result: inout [String: Field]) throws {
        func scalar(_ key: String, _ allowed: [Int]) -> Int? {
            guard let rows = section.fields[key], rows.count == 1 else { return nil }
            return allowed.first { lines[rows[0]] == "\(key) = \($0)" }
        }
        // Every distinct magnitude found in the installed factory library.
        let up = [1, 2, 3, 5, 6, 12, 24]
        let down = up.reversed().map { -$0 }
        func bank(_ key: String, _ prefix: String) throws -> [String: Field]? {
            let lock = key.isEmpty ? "PbDownLk" : key + "PbDLk"
            guard let u = scalar(key + "PbUp", up), let d = scalar(key + "PbDown", down),
                  let linked = scalar(lock, [0, 1]), linked == 0 || u == -d else { return nil }
            return [
                prefix + ".pitch_bend_up": try field(key + "PbUp", .index(up)),
                prefix + ".pitch_bend_down": try field(key + "PbDown", .index(down)),
                prefix + ".pitch_bend_linked": try field(lock, .toggle),
            ]
        }
        func field(_ key: String, _ kind: Kind) throws -> Field {
            guard let index = section.fields[key]?.first else { throw Failure.unsupportedLayout(key) }
            return try Field(lines, index: index, key: key, kind: kind, modulatable: false)
        }
        func publish(_ values: [String: Field]) throws {
            for (id, value) in values {
                guard result[id] == nil else { throw Failure.unsupportedLayout(id) }
                result[id] = value
            }
        }
        guard let mode = scalar("PerSrcVc", [0, 1]), let global = try bank("", "master") else { return }
        var voices = global
        for (i, source) in sourceIDs.enumerated() {
            guard let ranges = try bank("S\(i + 1)", "source." + source) else {
                if mode == 0 { try publish(global) }
                return
            }
            for (id, value) in ranges { voices[id] = value }
        }
        voices["master.per_source_voices"] = try field("PerSrcVc", .toggle)
        try publish(voices)
    }

    /// Resolve mode checks against the proposed state so one transaction can
    /// enable a source and configure it. Refuse accidental writes to dormant
    /// engines and edits that would assume a sample had already been imported.
    func checkAvailability(changed: Set<String>) throws {
        try checkFilterFat(changed)
        for source in Self.sourceIDs {
            let base = "source." + source + "."
            // Switching to resynthesis does not analyze a WAV. Check the
            // proposed state, including activation of a previously muted layer.
            if changed.contains(base + "additive.mode") || changed.contains(base + "additive.enabled") ||
                changed.contains(base + "enabled") {
                if fields[base + "enabled"]?.text == "1", fields[base + "additive.enabled"]?.text == "1",
                   fields[base + "additive.mode"]?.text == "1", !hasAnalysisZones(for: source) {
                    throw Failure.unavailable(base + "additive.mode")
                }
            }
            let release = (1...4).contains { fields[base + "group.\($0).trigger"]?.text == "2" }
            if changed.contains(where: { $0.hasPrefix(base + "group.") ||
                ($0.hasPrefix(base + "zone.") && ($0.hasSuffix(".group_index") || release)) }) {
                try validateSampleGroups(source)
            }
        }
        // Logic snaps the active bank to one of sixteen patterns on load.
        // Preserve legacy inactive values until edited or selected.
        let selected = fields["arp.source"].flatMap { Int($0.text) }
        for (index, id) in Self.arpPatterns.enumerated()
            where changed.contains(id) || (changed.contains("arp.source") && selected == index) {
            guard let field = fields[id], let value = Double(field.text), Self.arpPositions.contains(value)
            else { throw Failure.invalidValue(id) }
        }
        // A malformed or incomplete bank may have no mode control. In
        // that case never assume an inactive master setting will apply.
        let modeRows = sections.first { $0.kind == "master" }?.fields["PerSrcVc"]
        let globalVoices = modeRows == nil || modeRows?.map { lines[$0] } == ["PerSrcVc = 0"]
        let perSource = fields["master.per_source_voices"]?.text == "1"
        for id in changed.sorted() {
            let parts = id.split(separator: ".").map(String.init)
            if parts.last?.hasPrefix("pitch_bend_") == true {
                guard fields[id] != nil, perSource == (parts.first == "source") else {
                    throw Failure.unavailable(id)
                }
            }
            // Only direct voice controls depend on PerSrcVc. Nested
            // oscillator unison voices remain independent of this mode.
            if let name = parts.last, ["portamento", "play_mode", "portamento_mode", "voices", "priority"].contains(name) {
                if parts.count == 2, parts.first == "master", !globalVoices { throw Failure.unavailable(id) }
                if parts.count == 3, parts.first == "source", !perSource { throw Failure.unavailable(id) }
            }
            if parts.first == "source", parts.count >= 3 {
                let source = parts[1]
                let prefix = "source.\(source)."
                if id == prefix + "enabled" { continue }
                guard fields[prefix + "enabled"]?.text == "1" else { throw Failure.unavailable(id) }
                let engine = parts[2] == "waveform" ? "oscillator" : parts[2]
                if ["oscillator", "granular", "additive", "noise", "spectral"].contains(engine) {
                    let toggle = prefix + engine + ".enabled"
                    if id != toggle, fields[toggle]?.text != "1" { throw Failure.unavailable(id) }
                    if (engine == "additive" || engine == "spectral"), parts.count >= 6, parts[3] == "effect" {
                        let base = parts.prefix(5).joined(separator: ".")
                        let active = fields[base + ".enabled"]?.text == "1"
                        let populated = (Int(fields[base + ".type"]?.text ?? "") ?? 0) > 0
                        guard (!active || populated), parts[5] != "parameter" || active else {
                            throw Failure.unavailable(id)
                        }
                    }
                    if engine == "spectral", fields[toggle]?.text == "1",
                       samples[source]?.contains(where: { $0.hasSuffix(".aaz") }) != true {
                        throw Failure.unavailable(id)
                    }
                    if engine == "granular", fields[toggle]?.text == "1", samples[source]?.isEmpty != false {
                        throw Failure.unavailable(id)
                    }
                }
                if engine == "formant" || engine == "pitch_correction" {
                    let group = parts.dropLast().joined(separator: ".")
                    guard samples[source]?.contains(where: { $0.hasSuffix(".aaz") }) == true,
                          parts.last == "enabled" || fields[group + ".enabled"]?.text == "1"
                    else { throw Failure.unavailable(id) }
                }
                if engine == "zone", parts.count == 5 {
                    let base = prefix + "zone." + parts[3] + "."
                    if parts[4] == "loop_points_seconds" {
                        guard fields[id] != nil, fields[prefix + "granular.enabled"]?.text == "1",
                              fields[prefix + "granular.mode"]?.text == "1",
                              let flag = fields[base + "loop_crossfade"] else { throw Failure.unavailable(id) }
                        if flag.text == "1" { try checkLoopFade(id: id, source: prefix, zone: base) }
                    }
                    // Recheck an existing fade when changing its loop mode in a later edit.
                    let keepsFade = parts[4] == "loop_mode" && fields[base + "loop_crossfade"]?.text == "1"
                    if keepsFade || parts[4] == "loop_crossfade" || parts[4] == "loop_crossfade_seconds" {
                        try checkLoopFade(id: id, source: prefix, zone: base)
                    }
                    for range in ["key", "velocity"] {
                        guard let low = Int(fields[base + "low_" + range]?.text ?? ""),
                              let high = Int(fields[base + "high_" + range]?.text ?? "")
                                ?? readOnlyZoneValues[base + "high_" + range], low <= high else {
                            throw Failure.invalidValue(id)
                        }
                        let edges = range == "key" ? ["left", "right"] : ["bottom", "top"]
                        for edge in edges {
                            if let field = fields[base + "fade_" + edge],
                               let amount = Int(field.text), amount > high - low {
                                throw Failure.invalidValue(base + "fade_" + edge)
                            }
                        }
                    }
                }
                if engine == "sampler", samples[source]?.isEmpty != false { throw Failure.unavailable(id) }
                if engine == "filter", parts.count == 5, parts.last != "enabled",
                   fields[prefix + "filter.\(parts[3]).enabled"]?.text != "1" {
                    throw Failure.unavailable(id)
                }
            } else if parts.first == "filter", parts.count == 3, parts.last != "enabled",
                      fields["filter.\(parts[1]).enabled"]?.text != "1" {
                throw Failure.unavailable(id)
            }
        }
    }
}
