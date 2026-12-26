#if DEBUG
import Darwin
import Foundation
import Testing
@testable import LogicProMCP

struct AlchemyLibraryTests {
    private typealias Failure = AlchemyLibrary.Failure
    private let preset = Data("\r\n<alchemypreset>\r\nName = Test\r\nProduct = Alchemy\r\n<source>\r\nName = Keep\r\n".utf8)
    private let user = "Music/Audio Music Apps/Plug-In Settings/Alchemy"
    private let factory = "Music/Logic Pro Library.bundle/Plug-In Settings/Alchemy"

    private func fixture(_ run: (AlchemyLibrary, URL) throws -> Void) throws {
        let fm = FileManager.default
        let temp = try #require(realpath(fm.temporaryDirectory.path, nil))
        defer { free(temp) }
        let root = URL(fileURLWithPath: String(cString: temp), isDirectory: true)
            .appendingPathComponent("Alchemy-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try run(AlchemyLibrary(home: root, resources: root.appendingPathComponent("Resources")), root)
    }

    @discardableResult
    private func install(_ root: URL, _ path: String, _ bytes: Data) throws -> URL {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
        return url
    }

    @Test(arguments: ["Analog Glide Lead", "Hydro Sub"])
    func factoryChecksNeverFollowAReplacedPresetOrUserCopy(name: String) throws {
        try fixture { library, root in
            try install(root, "\(factory)/z_Legacy/Bass/\(name).acp", preset)
            try install(root, "\(user)/Bass/\(name).acp", preset)
            let result = try library.list(query: name)
            let rows = try #require(result["presets"] as? [[String: String]])
            try #require(rows.count == 2)
            for row in rows {
                #expect(row["editor_reopen_check"] == nil)
                #expect(row["factory_audio_check"] == nil)
                #expect(row["controls_audio_check"] == nil)
                #expect(row["controls_audio_failures"] == nil)
                #expect(row["editor_audio_failures"] == nil)
                let factoryRow = row["origin"] == "factory"
                #expect(row["load_policy"] == (factoryRow ? "browse_only" : nil))
                #expect(row["load_block_reason"] == (factoryRow ? "unverified_factory_revision" : nil))
            }
        }
    }

    @Test func controlsRecallRejectsSubstitutionAtTheSameLocation() throws {
        try fixture { library, root in
            try install(root, "\(factory)/z_Legacy/Rhythmic/Streaming Strummer.acp", preset)
            let result = try library.list(query: "Streaming Strummer")
            let rows = try #require(result["presets"] as? [[String: String]])
            try #require(rows.count == 1)
            #expect(rows[0]["load_policy"] == "browse_only")
            #expect(rows[0]["load_block_reason"] == "unverified_factory_revision")
            #expect(rows[0]["required_reopen_view"] == nil)
        }
    }

    @Test func crossfadeWarningDoesNotFollowTheTitle() throws {
        try fixture { library, root in
            try install(root, "\(factory)/z_Legacy/Drums/Pebble Snare.acp", preset)
            try install(root, "\(factory)/z_Legacy/Other/Pebble Snare.acp", preset)
            try install(root, "\(user)/Drums/Pebble Snare.acp", preset)
            let result = try library.list(query: "Pebble Snare")
            let rows = try #require(result["presets"] as? [[String: String]])
            try #require(rows.count == 3)
            for row in rows {
                if row["origin"] == "user" {
                    #expect(row["load_policy"] == nil)
                    #expect(row["load_block_reason"] == nil)
                } else {
                    #expect(row["load_policy"] == "browse_only")
                    let expected = row["category"] == "z_Legacy/Drums" ? "unverified_factory_revision" : nil
                    #expect(row["load_block_reason"] == expected)
                }
            }
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CROSSFADE_COPIES"] != nil))
    func installedSelectionsRetainTheirRevisionAtPanelConfirmation() throws {
        let library = AlchemyLibrary()
        let installed = try library.catalog().filter { $0.origin != "user" }
        var verified = Set<String>()
        for entry in installed {
            let file = try library.read(entry)
            let revision = try #require(AlchemyInstalledRevisions.digest(
                origin: file.origin, category: file.category, name: file.name))
            try #require(AlchemyLibrary.digest(file.data) == revision)
            try #require(file.revisionIsCurrent(), "Revision changed for \(file.name)")
            try #require(verified.insert(revision).inserted)
        }
        #expect(verified == Set(AlchemyInstalledRevisions.byLocation.values))
        print("Installed Alchemy revisions verified", verified.count)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["CONDUCTOR_ALCHEMY_CROSSFADE_COPIES"] != nil))
    func listWarnsBeforeInitializingKnownCrossfadeLosses() throws {
        let library = AlchemyLibrary()
        var blocked = Set<String>()
        var audioBlocked = Set<String>()
        var controls = Set<String>()
        var offset = 0
        repeat {
            let result = try library.list(query: "factory", offset: offset, limit: 100)
            let page = try #require(result["presets"] as? [[String: String]])
            for row in page where row["origin"] == "factory" {
                let category = try #require(row["category"])
                let name = try #require(row["name"])
                let revision = try #require(AlchemyInstalledRevisions.digest(
                    origin: "factory", category: category, name: name))
                let expected = AlchemyFactoryChecks.byRevision[revision]
                #expect(row["editor_reopen_check"] == (expected?.editor ?? "pending"))
                #expect(row["factory_audio_check"] == (expected?.audio ?? "pending"))
                if row["load_policy"] == "keep_controls_view_after_initialize" {
                    #expect(row["editor_reopen_check"] == "changed")
                    #expect(["controls_passed", "controls_exact"].contains(row["factory_audio_check"] ?? ""))
                    let verdict = expected?.audio == "controls_exact" ? "exact" : "passed"
                    #expect(row["controls_audio_check"] == verdict)
                    #expect(row["controls_audio_failures"] == nil)
                    #expect(row["editor_audio_failures"] == nil)
                    #expect(row["required_reopen_view"] == "controls")
                    #expect(row["load_block_reason"] == nil)
                    controls.insert(try #require(row["name"]))
                } else if row["load_block_reason"] == "factory_audio_unverified" {
                    #expect(row["load_policy"] == "browse_only")
                    #expect(row["editor_reopen_check"] == "matched")
                    #expect(row["factory_audio_check"] == "failed")
                    #expect(row["editor_audio_failures"] == AlchemyFactoryChecks.failedAudioChecks[revision])
                    if name == "Kaleidoscope Skies" { #expect(row["editor_audio_failures"] == "peak,centroid") }
                    if name == "Longevity" { #expect(row["editor_audio_failures"] == "rms,centroid") }
                    audioBlocked.insert(revision)
                } else if let reason = row["load_block_reason"] {
                    #expect(reason == "factory_crossfade_not_preserved")
                    #expect(row["load_policy"] == "browse_only")
                    #expect(row["controls_audio_check"] == "failed")
                    let failures = [
                        "The Sad Choir": "rms", "Contemporary Villain": "rms",
                        "Nitrogen Port": "near_silent_output",
                    ]
                    #expect(row["controls_audio_failures"] == failures[name, default: "peak"])
                    #expect(row["editor_audio_failures"] == nil)
                    blocked.insert(try #require(row["name"]))
                } else {
                    #expect(row["controls_audio_check"] == nil)
                    #expect(row["controls_audio_failures"] == nil)
                    #expect(row["editor_audio_failures"] == nil)
                    #expect(row["factory_audio_check"] != "failed")
                    #expect(row["load_policy"] != "browse_only")
                }
            }
            guard let next = result["next_offset"] as? Int else { break }
            try #require(next > offset)
            offset = next
        } while true
        #expect(controls == [
            "Endless Strummer",
            "Girls Choir-Staccato-Da",
            "Girls Choir-Staccato-Ee",
            "Girls Choir-Staccato-Pa",
            "Old Vinyl Piano Mallet",
            "Organic Android",
            "Pebble Snare",
            "Rock Kicks",
            "Scanners",
            "Sequential Acoustic Morphs",
            "Sequential Acoustics",
            "Space Pan Flute",
            "Streaming Strummer",
            "Ta Ta Arps",
            "Those Insects",
            "Traveller In Time"
        ])
        #expect(audioBlocked.count == 56)
        #expect(blocked == ["Arp Psychedelic Chord", "Contemporary Villain", "Nitrogen Port", "The Sad Choir", "Vocal Percussion"])
    }

    @Test func onlyQualifiedFactoryViewsCanLoad() throws {
        typealias Access = AlchemyLibrary.FactoryAccess
        let catalog = Set(AlchemyInstalledRevisions.byLocation.values)
        #expect(catalog.count == 458)
        #expect(Set(AlchemyFactoryChecks.byRevision.keys) == catalog)
        #expect(Access.forRevision("unknown") == .audioUnverified)
        let groups = Dictionary(grouping: catalog, by: Access.forRevision)
        #expect(groups[.editor]?.count == 381)
        #expect(groups[.controlsOnly]?.count == 16)
        #expect(groups[.crossfadeLoss]?.count == 5)
        #expect(groups[.audioUnverified]?.count == 56)
        let blocked = Set((groups[.audioUnverified] ?? []) + (groups[.crossfadeLoss] ?? []))
        #expect(blocked == Set(AlchemyFactoryChecks.failedAudioChecks.keys))
    }

    @Test func selectionsAreUnambiguousPagedAndBoundToFileVersions() throws {
        try fixture { library, root in
            let original = try install(root, "\(factory)/z_Legacy/Keys/Sound.acp", preset)
            try install(root, "\(user)/Keys/Sound.acp", preset)
            let first = try library.list(query: "KEYS", limit: 1)
            #expect(first["total"] as? Int == 2)
            #expect(first["next_offset"] as? Int == 1)
            let page = try library.list(query: "sound", offset: 1)
            #expect(page["next_offset"] == nil)
            let id = try #require((first["presets"] as? [[String: String]])?.first?["preset_id"])
            let other = try #require((page["presets"] as? [[String: String]])?.first?["preset_id"])
            #expect(id != other)
            let loaded = try library.load(id: id)
            #expect(loaded.category == "Keys")
            #expect(loaded.data == preset)
            #expect(try library.load(id: other).url == original)
            try preset.write(to: original, options: .atomic)
            #expect(throws: Failure.stalePreset) { try library.load(id: other) }
            #expect(throws: Failure.stalePreset) { try library.load(id: "Sound") }
            #expect(throws: Failure.invalidQuery) { try library.list(offset: -1) }
            #expect(throws: Failure.invalidQuery) { try library.list(limit: 101) }
            #expect(try library.list(offset: Int.max)["next_offset"] == nil)
        }
    }

    @Test func presetRevisionMustSurviveTheWholeLoad() throws {
        try fixture { library, root in
            let first = try install(root, "\(factory)/Keys/Pad.acp", preset)
            let next = try install(root, "\(factory)/Bass/Pad.acp", preset)
            let entry = try #require(try library.catalog().first { $0.url == first })
            let chosen = try library.read(entry)
            try library.requireCurrent(chosen)
            #expect(chosen.revisionIsCurrent())
            let wrong = AlchemyLibrary.Preset(id: chosen.id, name: chosen.name, category: chosen.category,
                                              origin: chosen.origin, url: next, data: chosen.data)
            #expect(throws: Failure.stalePreset) { try library.requireCurrent(wrong) }
            #expect(!wrong.revisionIsCurrent())
            try chosen.data.write(to: first, options: .atomic)
            #expect(!chosen.revisionIsCurrent())
            #expect(throws: Failure.stalePreset) { try library.requireCurrent(chosen) }
        }
    }

    @Test(arguments: ["#default", "#init"])
    func bundledNamesRequireTheRootAndTheExactRevision(name: String) throws {
        try fixture { library, root in
            let resources = "Resources/Library.bundle/Plug-In Settings/Alchemy"
            let original = try install(root, "\(resources)/\(name).acp", preset)
            try install(root, "\(resources)/Other/\(name).acp", preset)
            try install(root, "\(user)/\(name).acp", preset)
            let result = try library.list(query: name)
            let rows = try #require(result["presets"] as? [[String: String]])
            try #require(rows.count == 3)
            #expect(Set(rows.compactMap { $0["preset_id"] }).count == 3)
            let installed = rows.filter { $0["origin"] == "bundled" && $0["category"] == "" }
            try #require(installed.count == 1)
            let selectedID = try #require(installed.first?["preset_id"])
            #expect(try library.load(id: selectedID).url == original)
            for row in rows {
                let id = try #require(row["preset_id"])
                let file = try library.load(id: id)
                if file.url == original {
                    #expect(file.category.isEmpty)
                    #expect(row["load_policy"] == "browse_only")
                    #expect(row["load_block_reason"] == "unverified_factory_revision")
                    #expect(row["editor_reopen_check"] == nil)
                    #expect(row["factory_audio_check"] == nil)
                    try (preset + Data([10])).write(to: original, options: .atomic)
                    #expect(throws: Failure.stalePreset) { try library.load(id: id) }
                } else {
                    #expect(row["load_policy"] == (file.origin == "user" ? nil : "browse_only"))
                }
                #expect(throws: Error.self) { try AlchemyInstalledPreset(file, home: library.home) }
            }
        }
    }

    @Test func matchingBundledInitializersAreConsolidated() throws {
        try fixture { library, root in
            try install(root, "Resources/Library.bundle/Plug-In Settings/Alchemy/#init.acp", preset)
            let duplicate = try install(root, "Resources/Plug-In Settings/Alchemy/#init.acp", preset)
            #expect(try library.list()["total"] as? Int == 1)
            try (preset + Data([10])).write(to: duplicate)
            #expect(try library.list()["total"] as? Int == 2)
        }
    }

    @Test func presetPublicationRequiresCurrentAuthorityAtCommit() throws {
        try fixture { library, root in
            let contexts = [
                OperationTraceContext(ownsGate: { false }),
                OperationTraceContext(deadline: ContinuousClock.now.advanced(by: .seconds(-1))),
                OperationTraceContext(cancellationRequested: { true }),
                OperationTraceContext(claimDeadlineEffect: { stage in stage != "alchemy_commit_preset" })
            ]
            let parent = root.appendingPathComponent(user + "/Conductor")
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            for context in contexts {
                OperationTraceContext.$current.withValue(context) {
                    #expect(throws: CancellationError.self) {
                        try library.save(name: "Late", data: preset)
                    }
                }
                let remaining = try FileManager.default.contentsOfDirectory(atPath: parent.path)
                #expect(remaining.isEmpty)
            }
            let saved = try library.save(name: "Late", data: preset)
            #expect(try library.load(id: saved.id).data == saved.data)
        }
    }

    @Test func saveAndRecallPreserveOtherFieldsAndNeverOverwrite() throws {
        try fixture { library, _ in
            let name = "Café 1"
            try library.preflight(name: name)
            let saved = try library.save(name: name, data: preset)
            let recalled = try library.load(id: saved.id)
            #expect(recalled.data == saved.data)
            #expect(recalled.name == name)
            #expect(String(decoding: recalled.data, as: UTF8.self)
                == String(decoding: preset, as: UTF8.self).replacingOccurrences(of: "Name = Test", with: "Name = Café 1"))
            #expect(throws: Failure.exists) { try library.preflight(name: name) }
            #expect(throws: Failure.exists) { try library.save(name: name, data: preset) }
            #expect(try Data(contentsOf: recalled.url) == saved.data)
            for bad in ["", " ", "../x", "Title\nInjected", "trailing ", "x.acp", String(repeating: "z", count: 97)] {
                #expect(throws: Failure.invalidName) { try library.save(name: bad, data: preset) }
            }
            #expect(throws: Failure.invalidPreset) { try library.save(name: "No", data: Data("no".utf8)) }
        }
    }

    @Test func capacityIncludesNewFoldersAndCountsExistingNonPresets() throws {
        try fixture { _, root in
            let resources = root.appendingPathComponent("Resources")
            let directory = root.appendingPathComponent("\(user)/Conductor")
            let limited = AlchemyLibrary(home: root, resources: resources, catalogLimit: 2)
            try install(root, "\(user)/ratings.db", Data([1]))
            #expect(throws: Failure.tooLarge) { try limited.preflight(name: "No room") }
            #expect(throws: Failure.tooLarge) { try limited.save(name: "No room", data: preset) }
            #expect(!FileManager.default.fileExists(atPath: directory.path))
            let allowed = AlchemyLibrary(home: root, resources: resources, catalogLimit: 3)
            let saved = try allowed.save(name: "Last slot", data: preset)
            #expect(try allowed.load(id: saved.id).data == saved.data)
            #expect(throws: Failure.tooLarge) { try allowed.save(name: "Over", data: preset) }
            #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("Over.acp").path))
            let expanded = AlchemyLibrary(home: root, resources: resources, catalogLimit: 4)
            let second = try expanded.save(name: "Now fits", data: preset)
            #expect(try expanded.load(id: second.id).data == second.data)
        }
    }

    @Test func unrelatedUnreadableRootPreventsAPatchWithNoRecallPath() throws {
        try fixture { library, root in
            try install(root, factory, Data([0]))
            #expect(throws: Failure.unavailable) { try library.save(name: "Unlisted", data: preset) }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(user).path))
        }
    }

    @Test func nonFiniteFramesInLaterStereoBlocksAreRefused() throws {
        try fixture { library, root in
            let url = try writeToneWav(at: root.appendingPathComponent("Music/Float.wav"), durationSeconds: 1)
            let valid = try library.sample(path: url.path)
            var bytes = valid.data
            let chunk = try #require(bytes.range(of: Data("data".utf8)))
            let rightChannel = chunk.upperBound + 4 + 16_384 * 8 + 4
            try #require(rightChannel + 4 <= bytes.count)
            let badSamples: [[UInt8]] = [[0, 0, 0xc0, 0x7f], [0, 0, 0x80, 0x7f]]
            for bits in badSamples {
                bytes.replaceSubrange(rightChannel..<(rightChannel + 4), with: bits)
                try bytes.write(to: url)
                #expect(throws: Failure.invalidSample) { try library.sample(path: url.path) }
            }
        }
    }

    @Test func libraryRefusesLinksAndOversizePresets() throws {
        try fixture { library, root in
            let outside = try install(root, "outside/test.acp", preset)
            let file = try install(root, "\(user)/oversize.acp", preset)
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(AlchemyLibrary.maximumPresetBytes + 1))
            try handle.close()
            let folder = file.deletingLastPathComponent()
            try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Conductor"),
                                                       withDestinationURL: outside.deletingLastPathComponent())
            try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("alias.acp"), withDestinationURL: outside)
            try FileManager.default.linkItem(at: outside, to: folder.appendingPathComponent("hard.acp"))
            #expect(try library.list()["total"] as? Int == 0)
            #expect(throws: Failure.saveFailed) { try library.save(name: "Escape", data: preset) }
            #expect(!FileManager.default.fileExists(atPath: outside.deletingLastPathComponent().appendingPathComponent("Escape.acp").path))
        }
    }

    @Test func sampleRequiresCompleteLocalAudioAndRejectsAliases() throws {
        try fixture { library, root in
            let wav = try writeToneWav(at: root.appendingPathComponent("Music/Tone.wav"))
            let valid = try library.sample(path: wav.path)
            #expect(valid.frames == 8_820)
            #expect(valid.channels == 2)
            #expect(valid.sampleRate == 44_100)
            let bytes = try Data(contentsOf: wav)
            #expect(valid.data == bytes)
            #expect(valid.sha256.count == 64)
            let link = root.appendingPathComponent("Music/alias.wav")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: wav)
            for path in [link.path, "Tone.wav", root.path + "/Music/../Music/Tone.wav", root.path + "/elsewhere.wav"] {
                #expect(throws: Failure.invalidSamplePath) { try library.sample(path: path) }
            }
            try valid.data.dropLast().write(to: wav)
            #expect(throws: Failure.invalidSample) { try library.sample(path: wav.path) }
        }
    }
}
#endif
