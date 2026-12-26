import Foundation

extension AlchemyPatch {
    private struct Reference {
        let source: String
        let key: String
        let index: Int
        let path: String
    }

    /// Each source owns the zone sections that follow it. Keep both the source
    /// reference and the individual zone references, even when they coincide.
    private var sampleReferences: [Reference] {
        var result: [Reference] = []
        var current: String?
        for section in sections {
            if section.kind == "source" { current = Self.sourceIDs[section.ordinal - 1] }
            guard let current, section.kind == "source" || section.kind == "zone" else { continue }
            let key = section.kind == "source" ? "SFile" : "ZnFile"
            for index in section.fields[key] ?? [] {
                let path = String(lines[index].dropFirst(key.count + 3))
                if !path.isEmpty { result.append(Reference(source: current, key: key, index: index, path: path)) }
            }
        }
        return result
    }

    // Test the native zone rows themselves. SFile may name an original
    // waveform. File identity and decoding remain the readback layer's job.
    func hasAnalysisZones(for source: String) -> Bool {
        guard let slot = Self.sourceIDs.firstIndex(of: source),
              let index = sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == slot + 1 }),
              let counts = sections[index].fields["ZnNum"], counts.count == 1,
              let count = Int(lines[counts[0]].dropFirst("ZnNum = ".count)), count > 0 else { return false }
        let zones = sections.dropFirst(index + 1).prefix { $0.kind != "source" }.filter { $0.kind == "zone" }
        return zones.count == count && zones.allSatisfy { zone in
            guard let rows = zone.fields["ZnFile"], rows.count == 1 else { return false }
            let name = String(lines[rows[0]].dropFirst("ZnFile = ".count))
            return Self.validPath(name) && name.lowercased().hasSuffix(".aaz")
        }
    }

    func originalSamplePath(for source: String) -> String? {
        let matches = sampleReferences.filter { $0.source == source && $0.key == "SFile" }
        return matches.count == 1 ? matches.first?.path : nil
    }

    var samplePaths: [String] { sampleReferences.map(\.path) }

    // A missing unique owner can also mean multiple analyses.
    var hasAnalysis: Bool {
        !managedAnalysisSources.isEmpty
    }

    var managedAnalysisSources: Set<String> {
        Set(sampleReferences.filter {
            !$0.path.hasPrefix(AlchemyFactoryMedia.token) && $0.path.lowercased().hasSuffix(".aaz")
        }.map(\.source))
    }

    var samples: [String: [String]] {
        var result: [String: [String]] = [:]
        for ref in sampleReferences {
            result[ref.source, default: []].append((ref.path as NSString).lastPathComponent)
        }
        return result
    }

    static func validPath(_ path: String) -> Bool {
        !path.isEmpty && path.utf8.count <= 4096
            && path.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
            && path == path.trimmingCharacters(in: .whitespaces)
    }

    /// The caller owns file identity checks. Never infer equivalence from the
    /// filename or accept an embedded newline as another preset assignment.
    mutating func remapSamples(_ transform: (String) throws -> String) throws {
        var candidate = lines
        for ref in sampleReferences {
            let path = try transform(ref.path)
            guard Self.validPath(path) else { throw Failure.invalidValue("sample_path") }
            candidate[ref.index] = "\(ref.key) = \(path)"
        }
        self = try Self(data: Data(candidate.joined(separator: newline).utf8))
    }

    /// Import into a single initialized zone. Preserve the native whole-file
    /// sentinels and reject a cropped or multisample map instead of retargeting it.
    mutating func importSample(url: URL, frames: Int64, source: String, mode: String) throws {
        guard !hasAnalysis else { throw Failure.unavailable("mixed_analysis") }
        guard let ordinal = Self.sourceIDs.firstIndex(of: source), url.isFileURL,
              url.host == nil || url.host == "", url.path.hasPrefix("/"),
              Self.validPath(url.path), !url.pathComponents.contains(".."),
              frames > 2, frames <= Int64(Int32.max), ["granular", "sampler"].contains(mode) else {
            throw Failure.invalidValue("sample")
        }
        guard let position = sections.firstIndex(where: { $0.kind == "source" && $0.ordinal == ordinal + 1 }),
              sections.indices.contains(position + 1), sections[position + 1].kind == "zone",
              sections.dropFirst(position + 1).prefix(while: { $0.kind != "source" })
                .filter({ $0.kind == "zone" }).count == 1 else { throw Failure.unavailable(source) }
        let synth = sections[position], zone = sections[position + 1]
        var candidate = lines
        func row(_ section: Section, _ key: String) throws -> Int {
            guard let list = section.fields[key], list.count == 1, let index = list.first else {
                throw Failure.unsupportedLayout(key)
            }
            return index
        }
        for (section, key, expected) in [
            (synth, "ZnNum", "1"), (synth, "GpNum", "1"), (synth, "SFile", ""),
            (zone, "ZnFile", ""), (zone, "ZnSmpOff", "0"), (zone, "ZnSmpEnd", "0"),
            (zone, "ZnLoopS", "1"), (zone, "ZnLoopE", "2"),
        ] {
            let index = try row(section, key)
            guard lines[index] == "\(key) = \(expected)" else { throw Failure.unavailable(key) }
        }
        for (key, text) in [
            ("SOn", "1"), ("SFile", url.path), ("SVAOn", "0"), ("SNsOn", "0"),
            ("SAdOn", "0"), ("SSpOn", "0"), ("SGrOn", "1"), ("SGrMode", mode == "sampler" ? "1" : "0"),
        ] {
            let index = try row(synth, key)
            candidate[index] = "\(key) = \(text)"
        }
        let file = try row(zone, "ZnFile")
        candidate[file] = "ZnFile = \(url.path)"
        self = try Self(data: Data(candidate.joined(separator: newline).utf8))
    }
}
