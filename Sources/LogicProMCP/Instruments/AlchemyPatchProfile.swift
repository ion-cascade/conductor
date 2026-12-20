import Foundation

extension AlchemyPatch {
    static let sourceIDs = ["a", "b", "c", "d"]

    /// Map only native Version 166 fields. Normalized ACP values are not the
    /// physical units on the editor (seconds, Hz, semitones or decibels).
    static func bind(_ lines: [String], _ sections: [Section]) throws -> [String: Field] {
        var result: [String: Field] = [:]
        for section in sections {
            func add(_ id: String, _ key: String, _ kind: Kind = .normalized(4),
                     route: Bool = false, index: Int = 0, count: Int = 1) throws {
                guard let positions = section.fields[key], positions.count == count,
                      positions.indices.contains(index), result[id] == nil else {
                    throw Failure.unsupportedLayout(id)
                }
                result[id] = try Field(lines, index: positions[index], key: key,
                                       kind: kind, modulatable: route)
            }

            switch section.kind {
            case "source":
                let prefix = "source." + sourceIDs[section.ordinal - 1] + "."
                for (id, key) in [
                    ("enabled", "SOn"), ("oscillator.enabled", "SVAOn"), ("noise.enabled", "SNsOn"),
                    ("additive.enabled", "SAdOn"), ("granular.enabled", "SGrOn"),
                    ("key_tracking", "SKeyTrk"), ("stereo", "SStereo"),
                ] {
                    try add(prefix + id, key, .toggle)
                }
                try add(prefix + "waveform", "SVAShpe", .oscillator)
                try add(prefix + "granular.mode", "SGrMode", .readOnly)
                try add(prefix + "additive.mode", "SAdMode", .readOnly)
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
                    try add(base + "cutoff", "SF\(n)Cut", route: true)
                    try add(base + "resonance", "SF\(n)Res", route: true)
                    try add(base + "drive", "SF\(n)Drv", route: true)
                }
            case "filters":
                for n in 1...2 {
                    let prefix = "filter.\(n)."
                    try add(prefix + "enabled", "F\(n)On", .toggle)
                    try add(prefix + "type", "F\(n)Type", .index([0, 6]))
                    try add(prefix + "cutoff", "F\(n)Cut", route: true)
                    try add(prefix + "resonance", "F\(n)Res", route: true)
                    try add(prefix + "drive", "F\(n)Drive", route: true)
                    try add(prefix + "mix", "F\(n)FxMix", route: true)
                }
                try add("filter.series_mix", "FSerMix", route: true)
            case "master":
                try add("master.volume", "Volume")
                try add("master.amplitude", "Amp", route: true)
                try add("master.pan", "Pan", route: true)
                try add("master.tune_coarse", "TuneCrs", route: true)
                try add("master.tune_fine", "TuneFine", route: true)
            case "ahdsr":
                let prefix = "envelope.\(section.ordinal)."
                try add(prefix + "sync", "AhdSync", .toggle)
                try add(prefix + "attack", "AhdAttck")
                try add(prefix + "hold", "AhdHold")
                try add(prefix + "decay", "AhdDecay")
                try add(prefix + "sustain", "AhdSustn")
                try add(prefix + "release", "AhdRelse")
            case "lfo":
                let prefix = "lfo.\(section.ordinal)."
                try add(prefix + "bipolar", "LfoBiPol", .toggle)
                try add(prefix + "sync", "LfoSync", .toggle)
                try add(prefix + "rate", "LfoRate")
                try add(prefix + "attack", "LfoAttck")
                try add(prefix + "delay", "LfoDelay")
                try add(prefix + "phase", "LfoPhase")
            case "morph":
                try add("morph.mode", "MorAll", .readOnly)
                try add("morph.linear_mode", "MorLinMd", .readOnly)
                try add("morph.lock", "MorLock", .toggle)
                try add("morph.x", "MorAllX", route: true)
                try add("morph.y", "MorAllY", route: true)
                for (index, source) in sourceIDs.enumerated() {
                    try add("morph.\(source).enabled", "S\(index + 1)MorOn", .toggle)
                }
            case "perform":
                try add("performance.x", "_RemixX", .normalized(3))
                try add("performance.y", "_RemixY", .normalized(3))
                // The first bank is the current performance. The following
                // eight are transform snapshots. XY values have a label first.
                for bank in 0...8 {
                    let prefix = bank == 0 ? "performance." : "performance.snapshot.\(bank)."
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
        return result
    }

    /// Resolve mode checks against the proposed state so one transaction can
    /// enable a source and configure it. Refuse accidental writes to dormant
    /// engines and edits that would assume a sample had already been imported.
    func checkAvailability(changed: Set<String>) throws {
        for id in changed.sorted() {
            let parts = id.split(separator: ".").map(String.init)
            if parts.first == "source", parts.count >= 3 {
                let source = parts[1]
                let prefix = "source.\(source)."
                if id == prefix + "enabled" { continue }
                guard fields[prefix + "enabled"]?.text == "1" else { throw Failure.unavailable(id) }
                let engine = parts[2] == "waveform" ? "oscillator" : parts[2]
                if ["oscillator", "granular", "additive", "noise"].contains(engine) {
                    let toggle = prefix + engine + ".enabled"
                    if id != toggle, fields[toggle]?.text != "1" { throw Failure.unavailable(id) }
                    if engine == "granular", fields[toggle]?.text == "1", samples[source]?.isEmpty != false {
                        throw Failure.unavailable(id)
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
