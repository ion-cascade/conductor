#if DEBUG
import Foundation
import Testing
@testable import LogicProMCP

/// Read only private native exports named by digest. The two public ledgers
/// stay separate so a diagnostic render cannot promote a failed revision.
enum AlchemyFactoryArchive {
    struct Pair: Decodable {
        let revision: String
        let sound: String
        let native_exports: [String]
    }

    enum Failure: Error { case inventory, mismatch(String) }

    /// A write needs the exact pinned snapshot. After reopening, require
    /// the recorded browser flag and check the entire preceding snapshot.
    static func profileMatches(_ patch: AlchemyPatch, expected: String, reopened: Bool) throws -> Bool {
        guard reopened else { return patch.snapshot == expected }
        guard let tags = patch.sections.first?.fields["Attribs"], tags.count == 1,
              let row = tags.first, patch.lines[row].hasSuffix(",1") else { return false }
        var lines = patch.lines
        lines[row].removeLast(2)
        let prior = try AlchemyPatch(data: Data(lines.joined(separator: patch.newline).utf8))
        return prior.snapshot == expected
    }

    static func verify(folder: URL, ledgers: URL) throws {
        var pairs = [String: Pair]()
        var hashes = Set<String>()
        for (file, count) in [("alchemy-factory-evidence", 394), ("alchemy-historical-diagnostics", 7)] {
            let bytes = try Data(contentsOf: ledgers.appendingPathComponent(file + ".jsonl"))
            let rows = bytes.split(separator: 10)
            guard rows.count == count else { throw Failure.inventory }
            for row in rows {
                let pair = try JSONDecoder().decode(Pair.self, from: Data(row))
                guard pairs.updateValue(pair, forKey: pair.revision) == nil,
                      pair.native_exports.count == 2 else { throw Failure.inventory }
                for hash in pair.native_exports {
                    guard hash.wholeMatch(of: /[0-9a-f]{64}/) != nil,
                          hashes.insert(hash).inserted else { throw Failure.inventory }
                }
            }
        }
        let library = AlchemyLibrary()
        let entries = try library.catalog().filter { $0.origin != "user" }
        let revisions = Set(AlchemyInstalledRevisions.byLocation.values)
        let blocked = revisions.filter {
            switch AlchemyLibrary.FactoryAccess.forRevision($0) {
            case .audioUnverified, .crossfadeLoss: true
            case .editor, .controlsOnly: false
            }
        }
        guard entries.count == 458, revisions.count == entries.count, blocked.count == 61,
              blocked == Set(AlchemyFactoryChecks.failedAudioChecks.keys), blocked.isSubset(of: pairs.keys) else { throw Failure.inventory }
        var seen = Set<String>()
        var identities = Set<[String: [String]]>()
        var verified = Set<String>()
        var profiles = Set<String>()
        var snapshots = [String: String]()
        var observed = [String: String]()
        var failures = [String]()
        var general = Set<[String: [String]]>()
        var observations = [[String: [String]]]()
        var profiled = 0
        for entry in entries {
            do {
                try autoreleasepool {
                    let file = try library.read(entry)
                    let revision = AlchemyLibrary.digest(file.data)
                    let installed = try AlchemyInstalledPreset(file, home: library.home)
                    guard seen.insert(revision).inserted, identities.insert(installed.identity).inserted
                    else { throw Failure.mismatch(revision) }
                    let profile = AlchemyFactoryProfile.resolve(file)
                    if let profile {
                        guard snapshots.updateValue(revision, forKey: profile.snapshot) == nil
                        else { throw Failure.mismatch(revision) }
                        profiles.insert(revision)
                    } else {
                        general.insert(installed.identity)
                    }
                    guard let pair = pairs[revision] else { return }
                    for (side, hash) in pair.native_exports.enumerated() {
                        let url = folder.appendingPathComponent(hash + ".acp")
                        let data = try Data(contentsOf: url)
                        guard AlchemyLibrary.digest(data) == hash else { throw Failure.mismatch(hash) }
                        let patch = try AlchemyPatch(data: data)
                        let native = try AlchemySampleReadback.observe(patch, exportedAt: url)
                        observed[hash] = native.patch.snapshot
                        let matches: Bool
                        if let profile {
                            profiled += 1
                            observations.append(AlchemyInstalledPreset.nativeIdentity(native.patch))
                            let exact = try profileMatches(native.patch, expected: profile.snapshot, reopened: side == 1)
                            matches = exact && native.sampleDigest == nil
                        } else {
                            matches = installed.matches(native)
                        }
                        guard native.patch.soundFingerprint == pair.sound, matches else {
                            print("Mismatch", hash, "sound", native.patch.soundFingerprint == pair.sound,
                                  "controls", installed.matchesControls(in: native.patch), "media unchanged", installed.mediaUnchanged())
                            failures.append(hash)
                            continue
                        }
                        verified.insert(hash)
                    }
                }
            } catch {
                failures.append(entry.name)
                print("Factory archive error", entry.name, error)
            }
            if seen.count.isMultiple(of: 25) { print("Installed", seen.count, "verified", verified.count, "failures", failures.count) }
        }
        // Every general match requires equality of the ordered control
        // identity. Check measured profiles separately by exact snapshot.
        for (revision, pair) in pairs {
            for hash in pair.native_exports {
                if let snapshot = observed[hash], let other = snapshots[snapshot], other != revision {
                    failures.append(hash)
                }
            }
        }
        print("Unique installed identities", identities.count, "verified exports", verified.count,
              "profile checks", profiled, "blocked revisions", blocked.count, "failures", failures)
        guard seen == revisions, verified == hashes, profiles.count == 4, profiled == 8, failures.isEmpty,
              observations.allSatisfy({ !general.contains($0) })
        else { throw Failure.inventory }
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"] != nil))
func factoryArchiveMatchesOnlyItsOwnInstalledRevisions() throws {
    let path = try #require(ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_ARCHIVE"])
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    try AlchemyFactoryArchive.verify(folder: URL(fileURLWithPath: path),
                                     ledgers: repo.appendingPathComponent("docs/conductor"))
}
#endif
