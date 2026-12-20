import Foundation

extension AlchemyPatch {
    /// Evaluate only canonical native observations. The sample reader checks
    /// the analysis asset and the dispatcher binds the input bytes. A project
    /// copy with the same name is not sufficient evidence of that identity.
    func verifiesAdditiveImport(from initial: AlchemyPatch, source: String,
                                sample: AlchemyLibrary.Sample, project: URL?, spectral: Bool = false, combined: Bool = false) -> Bool {
        guard initial.isInitialized, initial.samplePaths.isEmpty,
              let ordinal = Self.sourceIDs.firstIndex(of: source),
              let target = sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              sections.indices.contains(target + 1), sections[target + 1].kind == "zone",
              samplePaths.count == 2 else { return false }
        let synth = sections[target]
        let zone = sections[target + 1]
        guard let before = initial.sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              initial.sections.indices.contains(before + 1), initial.sections[before + 1].kind == "zone" else {
            return false
        }
        guard let restored = AdditiveAnalysis.restoringBaseline(
            lines: lines, synth: synth, zone: zone,
            baseline: initial.lines, priorSynth: initial.sections[before], priorZone: initial.sections[before + 1],
            sample: sample, spectral: spectral, combined: combined
        ) else { return false }
        // The fingerprint includes all unrecognized records, all neighbors,
        // global settings, routes, and all remaining data on the same source.
        let comparison = try? Self(data: Data(restored.joined(separator: newline).utf8))
        return comparison?.snapshot == initial.snapshot
    }

    enum AdditiveAnalysis {
        static func restoringBaseline(
            lines: [String], synth: Section, zone: Section,
            baseline: [String], priorSynth: Section, priorZone: Section,
            sample: AlchemyLibrary.Sample, spectral: Bool = false, combined: Bool = false
        ) -> [String]? {
            guard (1...2).contains(sample.channels), sample.frames > 0,
                  sample.sampleRate.isFinite, sample.sampleRate > 0,
                  sample.url.isFileURL, sample.url.host?.isEmpty != false else { return nil }

            var restored = lines
            func index(_ section: Section, _ key: String) -> Int? {
                guard let positions = section.fields[key], positions.count == 1 else { return nil }
                return positions.first
            }
            func replace(_ section: Section, _ prior: Section, _ key: String, matches: (String) -> Bool) -> Bool {
                guard let current = index(section, key), let original = index(prior, key),
                      lines[current].hasPrefix(key + " = "),
                      matches(String(lines[current].dropFirst(key.count + 3))) else { return false }
                restored[current] = baseline[original]
                return true
            }

            // These are the native single-zone additive transitions observed
            // on A and B, including the source enable when B was dormant.
            var expected = spectral && !combined ? [
                "SOn": "1", "SStereo": sample.channels == 1 ? "0" : "1",
                "SFile": sample.url.path, "SSpOn": "1", "SSpMode": "0",
                "SVAOn": "0", "SFmtAOn": "1", "GpName": "Group 1", "ZnNum": "1", "GpNum": "1",
            ] : [
                "SOn": "1", "SStereo": sample.channels == 1 ? "0" : "1",
                "SFile": sample.url.path, "SAdOn": "1", "SAdMode": "1",
                "SAdEfT1": "1", "SVAOn": "0", "SAdPVar": "1.0000",
                "SAdEP1": "0.5000", "SAdEP2": "0.5000", "SFmtAOn": "1",
                "GpName": "Group 1", "ZnNum": "1", "GpNum": "1",
            ]
            if combined {
                expected["SSpOn"] = "1"
                expected["SSpMode"] = "1"
            }
            for (key, value) in expected {
                guard replace(synth, priorSynth, key, matches: { $0.utf8.elementsEqual(value.utf8) }) else {
                    return nil
                }
            }
            guard replace(zone, priorZone, "ZnFile", matches: isAnalysisAsset),
                  replace(zone, priorZone, "ZnLoopMd", matches: { $0 == "0" }),
                  replace(zone, priorZone, "ZnKey", matches: { text in
                      guard let midi = Int(text) else { return false }
                      return (0...127).contains(midi) && String(midi) == text
                  }),
                  replace(zone, priorZone, "ZnTunFin", matches: { text in
                      guard let value = Double(text), (0...1).contains(value) else { return false }
                      return text == String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)
                  }) else { return nil }

            let duration = Double(sample.frames) / sample.sampleRate
            for key in ["ZnWarpMk", "ZnSlceMk"] {
                guard let row = index(zone, key), let prior = index(priorZone, key),
                      zone.range.contains(row + 2), priorZone.range.contains(prior + 2),
                      lines[row] == "\(key) = 4 1" else { return nil }
                let marks = lines[row + 1].split(separator: "\t", omittingEmptySubsequences: false)
                guard marks.count == 5, marks.last == "",
                      marks.prefix(3).allSatisfy({ $0 == "0.0000000000000000" }),
                      let seconds = Double(marks[3]), seconds.isFinite, seconds > 0,
                      duration.isFinite, abs(seconds - duration) <= 0.5 / sample.sampleRate else { return nil }
                restored[row + 1] = baseline[prior + 1]
            }
            return restored
        }

        static func isAnalysisAsset(_ path: String) -> Bool {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let directory = (AlchemyLibrary.userComponents + ["Conductor", "Analysis"])
                .reduce(home) { $0.appendingPathComponent($1, isDirectory: true) }
            let prefix = directory.path + "/"
            guard path.utf8.starts(with: prefix.utf8), path.hasSuffix(".aaz") else { return false }
            let digest = path.utf8.dropFirst(prefix.utf8.count).dropLast(4)
            return digest.count == 64 && digest.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
    }
}
