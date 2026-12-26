import Darwin
import Foundation

extension AlchemySampleReadback {
    /// Logic only creates the hash-named companion on project save.
    /// A present file must match, including when a symlink is dangling.
    static func checkPackageCopy(_ project: URL, hash: String, reader: Decoder) throws -> Bool {
        guard project.isFileURL, project.pathExtension.lowercased() == "logicx" else { throw Failure.path }
        let file = project.appendingPathComponent("Media/Alchemy Samples/" + hash + ".aaz")
        var info = stat()
        if lstat(file.path, &info) != 0 {
            guard errno == ENOENT else { throw Failure.path }
            return false
        }
        guard try AlchemyLibrary.digest(reader.analysisBytes(file)) == hash else { throw Failure.identity }
        return true
    }

    /// Bind a spectral-only save to the explicitly requested project analysis.
    /// Ordinary reads and pair verification must never infer this permission.
    static func spectralOriginal(_ observation: Observation, project: URL?, digest: String) throws -> AlchemyPatch {
        guard let key = observation.patch.singleSpectralSource,
              observation.companions.named == [key],
              observation.spectralIdentities[key]?.packaged == digest,
              let binding = ProjectPair(observation, project: project, single: key) else { throw Failure.identity }
        return try binding.originalPatch(for: observation.patch, project: project)
    }

    /// Capture both layers before replacing or editing a reopened pair.
    /// The dispatcher binds each observation to a single instrument reference.
    /// Never learn an expected digest from the result of the Load itself.
    struct ProjectPair {
        private let originals: [String]
        private let paths: [String]
        private let identities: [String: SpectralIdentity]
        private let digests: [String: String]
        private let companions: Companions
        private let combined: Bool
        private let project: URL

        init?(_ observation: Observation, project: URL?) {
            self.init(observation, project: project, single: nil)
        }

        // Only a save with an explicit original digest can use a single
        // import. Pair edits and loads still require two sources.
        static func combinedOriginal(_ observation: Observation, project: URL?, digest: String) throws -> AlchemyPatch {
            guard let key = observation.patch.combinedSource,
                  observation.companions.named == [key],
                  observation.spectralIdentities[key]?.packaged == digest,
                  let binding = Self(observation, project: project, single: key) else { throw Failure.identity }
            return try binding.originalPatch(for: observation.patch, project: project)
        }

        fileprivate init?(_ observation: Observation, project: URL?, single: String?) {
            let sources = single.map { Set([$0]) } ?? observation.patch.analysisPairSources
            guard let project, project.isFileURL, project.pathExtension.lowercased() == "logicx",
                  sources == Set(observation.packagedInputs.keys),
                  sources.count == (single == nil ? 2 : 1),
                  sources.allSatisfy({ observation.packagedInputs[$0]?.count == 2 }),
                  sources == Set(observation.spectralIdentities.keys),
                  sources == Set(observation.sourceDigests.keys), observation.sampleDigest != nil else { return nil }
            originals = sources.sorted().flatMap { observation.packagedInputs[$0] ?? [] }
            companions = observation.companions
            combined = (single != nil && observation.patch.combinedSource != nil) || observation.patch.layeredCombinedSources.count == 2
            self.project = project
            paths = observation.patch.samplePaths
            identities = observation.spectralIdentities
            digests = observation.sourceDigests
        }

        /// Never feed the rewritten export back into Logic as if it were
        /// the original analysis. Restore only the validated paths.
        func originalPatch(for edited: AlchemyPatch, project: URL?) throws -> AlchemyPatch {
            guard originals.count == 2 * identities.count, edited.samplePaths == paths else { throw Failure.identity }
            var patch = edited
            var index = 0
            try patch.remapSamples { _ in
                guard originals.indices.contains(index) else { throw Failure.layout }
                defer { index += 1 }
                return originals[index]
            }
            guard try projectedSnapshot(patch, project: project) == edited.snapshot else { throw Failure.mismatch }
            return patch
        }

        /// Check each source in its original position. Re-read the packaged
        /// analysis and both WAVs, including silent layers, before Load.
        func projectedSnapshot(_ requested: AlchemyPatch, project: URL?) throws -> String {
            let sources: [String]
            if identities.count == 1 {
                guard let key = combined ? requested.combinedSource : requested.singleSpectralSource else { throw Failure.identity }
                sources = [key]
            } else {
                guard combined == (requested.layeredCombinedSources.count == 2) else { throw Failure.identity }
                sources = requested.analysisPairSources.sorted()
            }
            guard let project, project.path.utf8.elementsEqual(self.project.path.utf8),
                  sources == identities.keys.sorted(), paths.count == originals.count, originals.count == 2 * identities.count,
                  requested.samplePaths.count == originals.count,
                  zip(originals, requested.samplePaths).allSatisfy({ $0.utf8.elementsEqual($1.utf8) }) else { throw Failure.identity }
            let reader = Decoder()
            let media = project.appendingPathComponent("Media/Alchemy Samples", isDirectory: true)
            for (i, key) in sources.enumerated() {
                guard let path = requested.originalSamplePath(for: key), path.hasPrefix("/") else { throw Failure.path }
                let original = URL(fileURLWithPath: path)
                let external = path.utf8.elementsEqual(paths[2 * i].utf8)
                let copy = external ? original : media.appendingPathComponent(original.lastPathComponent)
                guard let formant = requested.fields["source.\(key).formant.analysis.enabled"]?.decoded as? Bool
                else { throw Failure.layout }
                let suffix = key.uppercased() + "0000-" + original.deletingPathExtension().lastPathComponent
                    + AlchemyAnalysis.suffix(spectral: true, combined: combined, formant: formant)
                let package = media.appendingPathComponent("#init" + suffix)
                // The package companion can be intact while the managed
                // analysis referenced by the preset has changed since selection.
                // Keep both revisions in the same decoder through renew().
                let managed = URL(fileURLWithPath: originals[2 * i + 1])
                guard let identity = identities[key],
                      copy.path.utf8.elementsEqual(paths[2 * i].utf8),
                      requested.samples[key]?.last == identity.packaged + ".aaz",
                      (paths[2 * i + 1] as NSString).lastPathComponent == identity.fresh + ".aaz",
                      try AlchemyLibrary.digest(reader.analysisBytes(managed)) == identity.packaged,
                      try reader.audio(original) == reader.audio(copy) else { throw Failure.identity }
                // An external WAV can still have a named #init analysis.
                // Keep the observed binding even when a hash copy exists.
                if external && !companions.named.contains(key) {
                    // An unsaved transfer may have no copy. A captured copy
                    // cannot disappear between selection and verification.
                    let present = try checkPackageCopy(project, hash: identity.packaged, reader: reader)
                    guard present || !companions.hashed.contains(key) else { throw Failure.identity }
                } else {
                    guard try AlchemyLibrary.digest(reader.analysisBytes(package)) == identity.packaged else {
                        throw Failure.identity
                    }
                }
                var record = pcmRecord(try reader.audio(copy), key: key, role: 0)
                record.append(analysisRecord(identity.fresh, key: key))
                guard AlchemyLibrary.digest(record) == digests[key] else { throw Failure.identity }
            }
            try reader.renew()
            var projected = requested
            var index = 0
            try projected.remapSamples { _ in
                guard paths.indices.contains(index) else { throw Failure.layout }
                defer { index += 1 }
                return paths[index]
            }
            guard index == paths.count else { throw Failure.layout }
            return projected.snapshot
        }

        func verify(_ after: Observation, snapshot: String) throws {
            guard after.patch.snapshot == snapshot, after.spectralIdentities == identities else {
                throw Failure.mismatch
            }
            guard digests == after.sourceDigests else { throw Failure.identity }
            // The post-load export can refer to hash-named files even when
            // the selection relied on #init companions. Recheck the original
            // binding before accepting that export, including muted sources.
            try Task.checkCancellation()
            _ = try originalPatch(for: after.patch, project: project)
        }
    }
}
