import Darwin
import Foundation

extension AlchemySampleReadback {
    /// Refuse a disabled or mixed analysis before a Load or Save can have
    /// side effects. Other sample modes retain their own qualification path.
    static func validateAnalysisCandidate(_ patch: AlchemyPatch, project: URL?) throws {
        try AnalysisReload(home: FileManager.default.homeDirectoryForCurrentUser)
            .validateCandidate(patch, project: project)
    }

    /// A post-write comparison only. Stored patches and retained references
    /// continue to require exact asset identities on every ordinary read.
    static func verifiesAnalysisReload(expected: AlchemyPatch, observed: AlchemyPatch, project: URL?) -> Bool {
        AnalysisReload(home: FileManager.default.homeDirectoryForCurrentUser)
            .matches(expected: expected, observed: observed, project: project)
    }

    struct AnalysisReload {
        let home: URL

        private struct Binding {
            let source: Int
            let original: URL
            let analysis: URL
        }

        // The fresh file does not exist yet. Check its destination and the
        // original PCM before publication, then use validateCandidate on disk.
        func validateRetention(_ candidate: AlchemyPatch, project: URL?, observed: Observation,
                               pending: AlchemyAnalysis, decoder: Decoder) throws {
            let targets = try bindings(candidate, project: project)
            guard targets.count == 1, let target = targets.first,
                  candidate.samplePaths.elementsEqual(observed.patch.samplePaths, by: { $0.utf8.elementsEqual($1.utf8) }),
                  target.analysis.path.utf8.elementsEqual(pending.url.path.utf8)
            else { throw Failure.layout }
            let key = AlchemyPatch.sourceIDs[target.source - 1]
            var record = pcmRecord(try decoder.audio(target.original), key: key, role: 0)
            record.append(analysisRecord(pending.digest, key: key))
            guard observed.spectralIdentities[key]?.fresh == pending.digest,
                  observed.sourceDigests[key] == AlchemyLibrary.digest(record) else { throw Failure.identity }
            try decoder.renew()
        }

        func validateCandidate(_ patch: AlchemyPatch, project: URL?) throws {
            guard patch.hasAnalysis else { return }
            let decoder = Decoder()
            for target in try bindings(patch, project: project) {
                _ = try decoder.audio(target.original)
                _ = try asset(target, decoder)
            }
            try decoder.renew()
            try Task.checkCancellation()
        }

        func matches(expected: AlchemyPatch, observed: AlchemyPatch, project: URL?,
                     pending: [String: AlchemyAnalysis] = [:], decoder: Decoder = Decoder()) -> Bool {
            do {
                let before = try bindings(expected, project: project)
                let after = try bindings(observed, project: project)
                guard before.count == after.count else { return false }
                guard pending.isEmpty || pending.count == after.count else { return false }
                for (source, actual) in zip(before, after) {
                    guard source.source == actual.source,
                          sameSource(source.original, actual.original, project: project) else { return false }
                    let pcm = try decoder.audio(source.original)
                    guard try decoder.audio(actual.original) == pcm else { return false }
                    let left = try asset(source, decoder)
                    // Before publication, the canonical path may not exist yet.
                    // Use only the export validated for this exact source and
                    // destination. The post-publication check reopens the file.
                    let right: Data
                    if pending.isEmpty {
                        right = try asset(actual, decoder)
                    } else {
                        let key = AlchemyPatch.sourceIDs[actual.source - 1]
                        guard let entry = pending[key],
                              entry.url.path.utf8.elementsEqual(actual.analysis.path.utf8),
                              entry.predecessor == nil || entry.predecessor == source.analysis.deletingPathExtension().lastPathComponent
                        else { return false }
                        right = entry.payload
                    }
                    guard Self.samePayload(left, right, duration: Double(pcm.frames) / pcm.sampleRate) else {
                        return false
                    }
                }
                // Remap by position after checking each pair. Several
                // sources can intentionally use the same original WAV.
                var projected = observed
                let paths = expected.samplePaths
                var index = 0
                try projected.remapSamples { _ in
                    guard paths.indices.contains(index) else { throw Failure.layout }
                    defer { index += 1 }
                    return paths[index]
                }
                guard index == paths.count, projected.snapshot == expected.snapshot else { return false }
                try decoder.renew()
                return !Task.isCancelled
            } catch { return false }
        }

        private func sameSource(_ original: URL, _ observed: URL, project: URL?) -> Bool {
            if original.path.utf8.elementsEqual(observed.path.utf8) { return true }
            return original.lastPathComponent.utf8.elementsEqual(observed.lastPathComponent.utf8)
                && isPackageCopy(observed, project: project)
        }

        private func isPackageCopy(_ observed: URL, project: URL?) -> Bool {
            guard let project, project.isFileURL, project.host?.isEmpty != false,
                  project.pathExtension.lowercased() == "logicx" else { return false }
            let copy = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
                .appendingPathComponent(observed.lastPathComponent, isDirectory: false)
            return copy.path.utf8.elementsEqual(observed.path.utf8)
        }

        private func bindings(_ patch: AlchemyPatch, project: URL?) throws -> [Binding] {
            var result = [Binding]()
            func value(_ section: AlchemyPatch.Section, _ key: String) throws -> String {
                guard let indices = section.fields[key], indices.count == 1,
                      let index = indices.first else { throw Failure.layout }
                return String(patch.lines[index].dropFirst(key.count + 3))
            }
            let paths = patch.samplePaths
            guard [2, 4, 6, 8].contains(paths.count) else { throw Failure.layout }
            for (index, section) in patch.sections.enumerated() where section.kind == "source" {
                let path = try value(section, "SFile")
                guard !path.isEmpty else { continue }
                let engines = try [value(section, "SAdOn"), value(section, "SAdMode"), value(section, "SSpOn")]
                guard engines == ["1", "1", "0"] || (paths.count == 2 && engines == ["0", "0", "1"]),
                      patch.sections.indices.contains(index + 1),
                      try value(section, "ZnNum") == "1",
                      try value(section, "SOn") == "1", try value(section, "SVAOn") == "0",
                      try value(section, "SGrOn") == "0", try value(section, "SNsOn") == "0" else { throw Failure.layout }
                let zone = patch.sections[index + 1]
                guard zone.kind == "zone" else { throw Failure.layout }
                let file = try value(zone, "ZnFile")
                let offset = result.count * 2
                guard !file.isEmpty, paths.indices.contains(offset + 1),
                      paths[offset].utf8.elementsEqual(path.utf8), paths[offset + 1].utf8.elementsEqual(file.utf8)
                else { throw Failure.layout }
                let original = try absolute(path)
                let music = home.appendingPathComponent("Music", isDirectory: true).path + "/"
                let package = original.pathComponents.contains { $0.lowercased().hasSuffix(".logicx") }
                guard ["wav", "wave", "aif", "aiff"].contains(original.pathExtension.lowercased()),
                      (!package && path.utf8.starts(with: music.utf8)) ||
                        (package && isPackageCopy(original, project: project)) else { throw Failure.path }
                result.append(Binding(source: section.ordinal, original: original, analysis: try absolute(file)))
            }
            guard result.count * 2 == paths.count else { throw Failure.layout }
            return result
        }

        private func absolute(_ path: String) throws -> URL {
            guard path.hasPrefix("/"), !path.contains("//"), !path.hasSuffix("/"),
                  path.utf8.count < Int(PATH_MAX), path.rangeOfCharacter(from: .controlCharacters) == nil,
                  path.rangeOfCharacter(from: .newlines) == nil,
                  !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { throw Failure.path }
            let url = URL(fileURLWithPath: path, isDirectory: false)
            guard url.path.utf8.elementsEqual(path.utf8) else { throw Failure.path }
            return url
        }

        private func asset(_ binding: Binding, _ decoder: Decoder) throws -> Data {
            // A canonical analysis requires a local, single-link,
            // revision-checked file with the complete SHA as its exact leaf,
            // AAZ version 0x14 and the exact original or home-relative path.
            let entry = try AlchemyAnalysis(home: home, source: binding.original,
                                            key: AlchemyPatch.sourceIDs[binding.source - 1],
                                            zone: binding.analysis, folder: nil, decoder: decoder)
            return entry.payload
        }

        /// Logic 13.0.1 produced two single-step decrements on each explicit
        /// reload, adjacent to the same pair of final timestamps. Compare bytes
        /// at their original offsets. No alignment search, tolerance on other
        /// fields, or accumulation of multiple reloads is permitted.
        static func samePayload(_ expected: Data, _ observed: Data, duration: Double) -> Bool {
            guard !expected.isEmpty, expected.count == observed.count,
                  duration.isFinite, duration > 0 else { return false }
            if expected == observed { return true }
            return expected.withUnsafeBytes { (left: UnsafeRawBufferPointer) -> Bool in
                observed.withUnsafeBytes { (right: UnsafeRawBufferPointer) -> Bool in
                    func number(_ bytes: UnsafeRawBufferPointer, _ offset: Int) -> Float {
                        let bits = bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                        return Float(bitPattern: UInt32(littleEndian: bits))
                    }
                    var cursor = 0
                    var checkedThrough = 0
                    var changes = 0
                    while cursor < left.count {
                        if cursor.isMultiple(of: 65_536), Task.isCancelled { return false }
                        if left[cursor] == right[cursor] {
                            cursor += 1
                            continue
                        }
                        guard cursor >= checkedThrough + 12, cursor + 4 < left.count, changes < 2,
                              left[cursor + 4] == 0, right[cursor + 4] == 0 else { return false }
                        let start = number(left, cursor - 12)
                        let end = number(left, cursor - 8)
                        let previous = number(left, cursor - 4)
                        let before = number(left, cursor)
                        let after = number(right, cursor)
                        guard start.isFinite, end.isFinite, start > 0, end > start,
                              abs(Double(start) - duration) <= 0.016,
                              abs(Double(end) - duration) <= 0.016,
                              (0.000009...0.000011).contains(end - start),
                              previous.isNormal, previous > 0, previous < 0.001,
                              before > 0.5, before <= 1, after > 0.5, after == before.nextDown
                        else { return false }
                        changes += 1
                        checkedThrough = cursor + 5
                        cursor = checkedThrough
                    }
                    return changes > 0
                }
            }
        }
    }
}
