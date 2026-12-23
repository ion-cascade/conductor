import Foundation

extension AlchemyPatch {
    // Native extension rows are part of the saved patch. They do not establish
    // the host configuration, current UI state or any supported edit range.
    private static let savedExtensionKeys = [
        "ALPAudioDataLimitMB", "ATransformPadResizable", "ArpOverlappingNotesLegacyMode",
        "ConvertedRingModMix", "FilterFreqNoteMode", "HasExtraLoopAndTempoParameters",
        "HasMidiModulators", "HasMobileQualityMode", "HasModTriggerModes",
        "HasRescaledAcousticReverbGateAttack", "HasSteppedNoteProperties",
        "HasSyncedLfoAttackAndDelay", "LegMorphLinXF", "LegacyCRStartEnd",
        "MaxPartials", "NewAddMagnetRange", "NormalisedLfos", "PresetMilestone",
        "TransformPadHeight", "iOSAcousticReverbMaxQuality", "iOSFilterOversampling",
        "iOSGranularMaxDensity", "iOSGranularMaxTaps", "iOSMaxVoices", "iOSPhaserMaxPoles",
        "iOSStereoVoices", "iOSThreeQuarterSR"
    ] + ["A", "B", "C", "D"].flatMap { source in
        ["End", "GrTDel", "GrTInt", "SSTempo"].map { source + "-" + $0 }
    }

    /// The twelve extension values form a single bank in modern exports.
    /// Leave incomplete or converted layouts available for readback only.
    static func hasSourceTiming(_ lines: [String], _ section: Section) -> Bool {
        func value(_ key: String) -> String? {
            guard let rows = section.fields[key], rows.count == 1 else { return nil }
            return String(lines[rows[0]].dropFirst(key.count + 3))
        }
        guard value("HasExtraLoopAndTempoParameters") == "1", value("LegacyCRStartEnd") == "0"
        else { return false }
        for source in sourceIDs {
            for suffix in ["End", "GrTDel", "GrTInt"] {
                let key = source.uppercased() + "-" + suffix
                guard let raw = value(key), let number = Double(raw),
                      (try? Kind.normalized(4).encode(number, id: key)) == raw else { return false }
            }
        }
        return true
    }

    // These are raw extension values. Do not infer BPM from the key or
    // assume an older bank contains a tempo for each source.
    static func hasSourceTempo(_ lines: [String], _ section: Section) -> Bool {
        sourceIDs.allSatisfy { source in
            let key = source.uppercased() + "-SSTempo"
            guard let indices = section.fields[key], indices.count == 1 else { return false }
            let raw = String(lines[indices[0]].dropFirst(key.count + 3))
            guard let value = Double(raw) else { return false }
            return (try? Kind.normalized(8).encode(value, id: key)) == raw
        }
    }

    var savedSettings: [String: String] {
        guard let header = sections.first, let extras = sections.first(where: { $0.kind == "extensions" })
        else { return [:] }
        var result = [String: String]()
        func value(_ key: String, in section: Section) -> Substring? {
            guard let rows = section.fields[key], rows.count == 1, let index = rows.first else { return nil }
            return lines[index].dropFirst(key.count + 3)
        }
        for key in ["DataLoc", "PrsetLoc", "UserData"] {
            guard let text = value(key, in: header) else { return [:] }
            result[key] = text.isEmpty ? "empty" : "present"
        }
        for (section, keys) in [(header, ["GuiMode", "Quality", "RmOctKey"]), (extras, Self.savedExtensionKeys)] {
            for key in keys {
                guard let text = value(key, in: section), text.utf8.count <= 32,
                      text.wholeMatch(of: /-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?/) != nil else { return [:] }
                result[key] = String(text)
            }
        }
        return result
    }
}
