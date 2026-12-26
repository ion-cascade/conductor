import Foundation

extension AlchemyPatch {
    /// Layered spectral files may be rewritten independently during reload.
    /// Whole-patch loads cannot safely substitute for native control edits.
    var hasLayeredSpectralAnalysis: Bool {
        let owners = managedAnalysisSources
        return owners.count > 1 && owners.contains { fields["source.\($0).spectral.enabled"]?.text == "1" }
    }

    /// An unchanged patch export does not prove an unchanged render. Logic
    /// can restore the switch but not the audible level of a dormant layer.
    func layeredRenderEvidence(afterEnabling source: String?) -> [String: Any] {
        guard hasLayeredSpectralAnalysis else { return [:] }
        var result: [String: Any] = ["verification_scope": "native_patch_and_media",
                                     "audio_verified": false]
        if let source, managedAnalysisSources.contains(source),
           fields["source.\(source).enabled"]?.text == "1" {
            result["render_check"] = "reopen_after_layer_enable"
            result["hint"] = "If the project opened with this layer off, save and reopen it before comparing a bounce. The live level can differ."
        }
        return result
    }

    /// Additional analyses can only fill a vacant slot in a patch made
    /// from native imports. Reverse the populated slots independently and
    /// require the entire original Initialize Setting fingerprint.
    func acceptsAnalysis(source: String, spectral: Bool, combined: Bool) -> Bool {
        guard !(spectral && combined), Self.sourceIDs.contains(source), samples[source] == nil else { return false }
        if isInitialized { return true }
        let owners = managedAnalysisSources
        guard !owners.isEmpty, !hasLayeredSpectralAnalysis, Set(samples.keys) == owners,
              samplePaths.count == 2 * owners.count else { return false }
        if spectral {
            guard owners.count == 1, spectralOnlySources == owners else { return false }
        }
        var baseline = self
        for owner in owners.sorted() {
            guard let ordinal = Self.sourceIDs.firstIndex(of: owner),
                  let index = baseline.sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
                  baseline.sections.indices.contains(index + 1),
                  let flag = baseline.fields["source.\(owner).formant.analysis.enabled"]?.text,
                  flag == "1" || flag == "0" else { return false }
            // Validate rows that predecessor reconstruction would otherwise erase.
            let section = baseline.sections[index]
            var required = AdditiveAnalysis.importSettings(spectral: spectral, combined: combined, formant: flag == "1")
            if !spectral && !combined {
                required["SSpOn"] = "0"
                required["SSpMode"] = "0"
            }
            for (key, value) in required {
                guard let indices = section.fields[key], indices.count == 1, let row = indices.first,
                      baseline.lines[row] == key + " = " + value else { return false }
            }
            let zone = baseline.sections[index + 1]
            guard zone.kind == "zone", let loops = zone.fields["ZnLoopMd"], loops.count == 1,
                  baseline.lines[loops[0]] == "ZnLoopMd = 0",
                  let warp = AdditiveAnalysis.markerDuration("ZnWarpMk", zone: zone, lines: baseline.lines),
                  let slice = AdditiveAnalysis.markerDuration("ZnSlceMk", zone: zone, lines: baseline.lines),
                  warp == slice else { return false }
            guard let previous = try? baseline.analysisPredecessor(source: owner) else { return false }
            baseline = previous
        }
        return baseline.isInitialized
    }

    /// A spectral-only import keeps the additive defaults. Check them
    /// before reversing a source, since the predecessor resets those rows.
    var spectralOnlySources: Set<String> {
        let owners = managedAnalysisSources
        guard !owners.isEmpty, owners == Set(samples.keys), samplePaths.count == owners.count * 2 else { return [] }
        let required = [
            "SAdOn": "0", "SAdMode": "0", "SAdEfT1": "2", "SAdPVar": "0.0000",
            "SAdEP1": "1.0000", "SAdEP2": "0.0000", "SSpOn": "1", "SSpMode": "0",
            "SVAOn": "0", "SGrOn": "0", "ZnNum": "1", "GpNum": "1", "GpName": "Group 1"
        ]
        for owner in owners {
            guard samples[owner]?.count == 2, let ordinal = Self.sourceIDs.firstIndex(of: owner),
                  let section = sections.first(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
                  let flag = fields["source.\(owner).formant.analysis.enabled"]?.text, flag == "0" || flag == "1",
                  required.allSatisfy({ key, value in
                      guard let rows = section.fields[key], rows.count == 1 else { return false }
                      return lines[rows[0]] == key + " = " + value
                  }) else { return [] }
        }
        return owners
    }

    /// Exactly one analysis zone per source and no unrelated sample maps.
    /// A source may be muted, but both engines must retain their import modes.
    var layeredCombinedSources: Set<String> {
        let owners = managedAnalysisSources
        guard owners.count > 1, owners == Set(samples.keys), samplePaths.count == owners.count * 2,
              owners.allSatisfy({ source in
                  let base = "source.\(source)."
                  return samples[source]?.count == 2 &&
                      ["additive.enabled", "additive.mode", "spectral.enabled", "spectral.mode"].allSatisfy {
                          fields[base + $0]?.text == "1"
                      }
              }) else { return [] }
        return owners
    }

    /// A toggle on an existing analysis layer must not reanalyze its
    /// neighbours. Permit one source at a time and keep a peer audible.
    func analysisLayerSwitch(_ changes: [String: Any]) -> String? {
        let owners = managedAnalysisSources
        guard owners.count > 1, changes.count == 1, owners == Set(samples.keys),
              samplePaths.count == owners.count * 2,
              let source = owners.first(where: { changes["source.\($0).enabled"] != nil }),
              owners.contains(where: { $0 != source && fields["source.\($0).enabled"]?.text == "1" })
        else { return nil }
        if !layeredCombinedSources.isEmpty || spectralOnlySources == owners { return source }
        for owner in owners {
            let base = "source.\(owner)."
            guard fields[base + "additive.enabled"]?.text == "1",
                  fields[base + "additive.mode"]?.text == "1",
                  fields[base + "spectral.enabled"]?.text == "0" else { return nil }
        }
        return source
    }

    /// Evaluate only canonical native observations. The sample reader checks
    /// the analysis asset and the dispatcher binds the input bytes. A project
    /// copy with the same name is not sufficient evidence of that identity.
    func verifiesAdditiveImport(from initial: AlchemyPatch, source: String,
                                sample: AlchemyLibrary.Sample, project: URL?, spectral: Bool = false, combined: Bool = false, formant: Bool = true) -> Bool {
        guard initial.acceptsAnalysis(source: source, spectral: spectral, combined: combined),
              let ordinal = Self.sourceIDs.firstIndex(of: source),
              let target = sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              sections.indices.contains(target + 1), sections[target + 1].kind == "zone",
              samplePaths.count == initial.samplePaths.count + 2, samples[source]?.count == 2 else { return false }
        let synth = sections[target]
        let zone = sections[target + 1]
        guard let before = initial.sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              initial.sections.indices.contains(before + 1), initial.sections[before + 1].kind == "zone" else {
            return false
        }
        guard let restored = AdditiveAnalysis.restoringBaseline(
            lines: lines, synth: synth, zone: zone,
            baseline: initial.lines, priorSynth: initial.sections[before], priorZone: initial.sections[before + 1],
            sample: sample, spectral: spectral, combined: combined, formant: formant
        ) else { return false }
        // The fingerprint includes all unrecognized records, all neighbors,
        // global settings, routes, and all remaining data on the same source.
        let comparison = try? Self(data: Data(restored.joined(separator: newline).utf8))
        return comparison?.snapshot == initial.snapshot
    }

    enum AdditiveAnalysis {
        static func importSettings(spectral: Bool, combined: Bool, formant: Bool) -> [String: String] {
            var expected = [
                "SOn": "1", "SVAOn": "0", "SFmtAOn": formant ? "1" : "0",
                "GpName": "Group 1", "ZnNum": "1", "GpNum": "1"
            ]
            if !spectral || combined {
                expected["SAdOn"] = "1"
                expected["SAdMode"] = "1"
                expected["SAdEfT1"] = "1"
                expected["SAdPVar"] = "1.0000"
                expected["SAdEP1"] = "0.5000"
                expected["SAdEP2"] = "0.5000"
            }
            if spectral || combined {
                expected["SSpOn"] = "1"
                expected["SSpMode"] = combined ? "1" : "0"
            }
            return expected
        }

        static func markerDuration(_ key: String, zone: Section, lines: [String]) -> Double? {
            guard let rows = zone.fields[key], rows.count == 1, let row = rows.first,
                  zone.range.contains(row + 2), lines[row] == "\(key) = 4 1" else { return nil }
            let marks = lines[row + 1].split(separator: "\t", omittingEmptySubsequences: false)
            guard marks.count == 5, marks.last == "",
                  marks.prefix(3).allSatisfy({ $0 == "0.0000000000000000" }),
                  let seconds = Double(marks[3]), seconds.isFinite, seconds > 0 else { return nil }
            return seconds
        }

        static func restoringBaseline(
            lines: [String], synth: Section, zone: Section,
            baseline: [String], priorSynth: Section, priorZone: Section,
            sample: AlchemyLibrary.Sample, spectral: Bool = false, combined: Bool = false, formant: Bool = true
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

            var expected = importSettings(spectral: spectral, combined: combined, formant: formant)
            expected["SStereo"] = sample.channels == 1 ? "0" : "1"
            expected["SFile"] = sample.url.path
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
                      let seconds = markerDuration(key, zone: zone, lines: lines),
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
