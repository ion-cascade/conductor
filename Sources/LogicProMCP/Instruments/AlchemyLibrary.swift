import CryptoKit
import Darwin
import Foundation

/// Discovery uses metadata except to confirm duplicate built-in initializers.
/// Verify known factory files on the requested page before reporting prior tests.
/// The caller must select one revision returned by
/// list(), never a title or filesystem path supplied to a Logic open panel.
struct AlchemyLibrary {
    enum Failure: String, Error {
        case invalidQuery = "invalid_preset_query"
        case unavailable = "preset_library_unavailable"
        case tooLarge = "preset_library_limit"
        case stalePreset = "unknown_or_changed_preset"
        case invalidPreset = "invalid_preset_data"
        case invalidName = "invalid_patch_name"
        case exists = "patch_already_exists"
        case saveFailed = "patch_save_failed"
        case unverified = "patch_saved_readback_failed"
        case invalidSamplePath = "unsafe_sample_path"
        case invalidSample = "invalid_or_unsupported_sample"
    }

    struct Preset {
        let id: String
        let name: String
        let category: String
        let origin: String
        let url: URL
        let data: Data

        /// Recheck the selected leaf after panel navigation. Full catalog
        /// resolution still runs before and after the native operation.
        func revisionIsCurrent() -> Bool {
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { return false }
            defer { close(fd) }
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_nlink == 1, info.st_size == Int64(data.count) else { return false }
            let relative = category.isEmpty ? url.lastPathComponent : category + "/" + url.lastPathComponent
            return Entry(origin: origin, relative: relative, url: url, info: info).id == id
        }

        var report: [String: Any] {
            ["preset_id": id, "name": name, "category": category,
             "origin": origin, "sha256": AlchemyLibrary.digest(data)]
        }
    }

    static let maximumPresetBytes = 8 * 1024 * 1024
    static let userComponents = ["Music", "Audio Music Apps", "Plug-In Settings", "Alchemy"]
    let home: URL
    private let resources: URL
    private let catalogLimit: Int

    init() {
        catalogLimit = 32_768
        home = FileManager.default.homeDirectoryForCurrentUser
        resources = URL(fileURLWithPath: "/Applications/Logic Pro.app/Contents/Resources", isDirectory: true)
    }

    #if DEBUG
    init(home: URL, resources: URL, catalogLimit: Int = 32_768) {
        self.catalogLimit = catalogLimit
        self.home = home
        self.resources = resources
    }
    #endif

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Bind selections to the exact leaf as well as the root and relative name.
    /// An in-place edit, replacement or cross-library move invalidates the ID.
    static func revision(_ info: stat) -> String {
        let m = info.st_mtimespec, c = info.st_ctimespec
        return "\(info.st_dev):\(info.st_ino):\(info.st_size):\(m.tv_sec):\(m.tv_nsec):\(c.tv_sec):\(c.tv_nsec)"
    }

    // Explicitly admit only the view with a passing reopen and audio pair.
    // A passing Editor bounce alone cannot override a lost native setting.
    enum FactoryAccess: Hashable {
        case editor, controlsOnly, crossfadeLoss, audioUnverified

        static func forRevision(_ revision: String) -> Self {
            let loss = AlchemyInstalledPreset.losesCrossfadeOnReopen(revision: revision)
            guard let check = AlchemyFactoryChecks.byRevision[revision],
                  AlchemyFactoryChecks.failedAudioChecks[revision] == nil else {
                return loss ? .crossfadeLoss : .audioUnverified
            }
            if loss {
                guard check.editor == "changed", ["controls_exact", "controls_passed"].contains(check.audio),
                      AlchemyInstalledPreset.controlsRecallSound(revision: revision) != nil else {
                    return .crossfadeLoss
                }
                return .controlsOnly
            }
            guard check.editor == "matched", ["solo_passed", "mix_passed", "retest_passed"].contains(check.audio)
            else { return .audioUnverified }
            return .editor
        }
    }

    struct Entry {
        let origin: String
        let relative: String
        let url: URL
        let version: String
        let id: String

        init(origin: String, relative: String, url: URL, info: stat) {
            self.origin = origin
            self.relative = relative
            self.url = url
            let version = AlchemyLibrary.revision(info)
            self.version = version
            id = "acp_" + AlchemyLibrary.digest(Data("\(origin)/\(relative.precomposedStringWithCanonicalMapping)\0\(version)".utf8))
        }

        var category: String { (relative as NSString).deletingLastPathComponent }
        var name: String { url.deletingPathExtension().lastPathComponent }
        func summary(in library: AlchemyLibrary) -> [String: String] {
            var result = ["preset_id": id, "name": name, "category": category, "origin": origin]
            guard origin != "user" else { return result }
            result["load_policy"] = "browse_only"
            guard let revision = AlchemyInstalledRevisions.digest(origin: origin, category: category, name: name)
            else { return result }
            // A title or a path cannot establish that historical checks apply.
            // The dispatcher still revalidates the selected file and its media.
            guard let current = try? library.read(self), AlchemyLibrary.digest(current.data) == revision else {
                result["load_block_reason"] = "unverified_factory_revision"
                return result
            }
            let checks = AlchemyFactoryChecks.byRevision[revision]
            result["editor_reopen_check"] = checks?.editor ?? "pending"
            result["factory_audio_check"] = checks?.audio ?? "pending"
            // A failed Controls comparison is distinct from an Editor run
            // stopped before rendering. Neither result grants load authority.
            if let reasons = AlchemyFactoryChecks.failedAudioChecks[revision] {
                if checks?.editor == "changed" {
                    result["controls_audio_check"] = "failed"
                    result["controls_audio_failures"] = reasons
                } else {
                    result["editor_audio_failures"] = reasons
                }
            } else if checks?.audio == "controls_exact" || checks?.audio == "controls_passed" {
                result["controls_audio_check"] = checks?.audio == "controls_exact" ? "exact" : "passed"
            }
            switch FactoryAccess.forRevision(revision) {
            case .controlsOnly:
                result["load_policy"] = "keep_controls_view_after_initialize"
                result["required_reopen_view"] = "controls"
            case .crossfadeLoss:
                result["load_block_reason"] = "factory_crossfade_not_preserved"
            case .audioUnverified:
                result["load_block_reason"] = "factory_audio_unverified"
            case .editor:
                result["load_policy"] = AlchemyFactoryProfile.recognizes(name: name, category: category, origin: origin)
                    ? "verified_revision_after_initialize" : "check_revision_and_media_after_initialize"
            }
            return result
        }
    }

    func list(query: String = "", offset: Int = 0, limit: Int = 50) throws -> [String: Any] {
        guard query.utf8.count <= 160, query.rangeOfCharacter(from: .controlCharacters) == nil,
              offset >= 0, (1...100).contains(limit) else { throw Failure.invalidQuery }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = try catalog().filter { item in
            needle.isEmpty || [item.name, item.category, item.origin].contains {
                $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }.sorted {
            if $0.name != $1.name { return $0.name < $1.name }
            if $0.category != $1.category { return $0.category < $1.category }
            if $0.origin != $1.origin { return $0.origin < $1.origin }
            return $0.id < $1.id
        }
        let page = entries.dropFirst(min(offset, entries.count)).prefix(limit)
        var result: [String: Any] = [
            "presets": page.map { $0.summary(in: self) }, "offset": offset, "total": entries.count
        ]
        if offset < entries.count, offset + page.count < entries.count {
            result["next_offset"] = offset + page.count
        }
        return result
    }

    func load(id: String) throws -> Preset {
        guard id.utf8.count == 68, id.hasPrefix("acp_") else { throw Failure.stalePreset }
        let matches = try catalog().filter { $0.id == id }
        guard matches.count == 1, let first = matches.first else { throw Failure.stalePreset }
        return try read(first)
    }

    /// Re-resolve the ID across the complete catalog. A changed file or
    /// location must invalidate the load even when Logic kept the title.
    func requireCurrent(_ preset: Preset) throws {
        let current = try load(id: preset.id)
        guard current.url.path.utf8.elementsEqual(preset.url.path.utf8),
              current.origin == preset.origin, current.category == preset.category,
              current.name == preset.name, current.data == preset.data else { throw Failure.stalePreset }
    }

    func catalog(reserving additions: Int = 0) throws -> [Entry] {
        guard additions >= 0, additions <= catalogLimit else { throw Failure.tooLarge }
        let roots = [
            ("user", home.appendingPathComponent(Self.userComponents.joined(separator: "/"), isDirectory: true)),
            ("factory", home.appendingPathComponent("Music/Logic Pro Library.bundle/Plug-In Settings/Alchemy", isDirectory: true)),
            ("bundled", resources.appendingPathComponent("Library.bundle/Plug-In Settings/Alchemy", isDirectory: true)),
            ("built_in", resources.appendingPathComponent("Plug-In Settings/Alchemy", isDirectory: true))
        ]
        var entries = [Entry]()
        var remaining = catalogLimit - additions
        for (origin, root) in roots {
            let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            guard fd >= 0 else {
                if errno == ENOENT { continue }
                throw Failure.unavailable
            }
            try Self.scan(fd, origin: origin, root: root, path: [], remaining: &remaining, entries: &entries)
        }
        // Logic can ship the same initializer at both resource locations.
        // Keep independent revisions distinct if the bytes ever diverge.
        if let first = entries.first(where: { $0.origin == "bundled" && $0.relative == "#init.acp" }),
           let second = entries.firstIndex(where: { $0.origin == "built_in" && $0.relative == "#init.acp" }),
           let primary = try? read(first), let alternate = try? read(entries[second]),
           primary.data == alternate.data {
            entries.remove(at: second)
        }
        return entries
    }

    /// Takes ownership of fd. Bound the number and depth of *all* inspected
    /// entries, including non-presets. Never follow aliases out of a library.
    private static func scan(_ fd: Int32, origin: String, root: URL, path: [String],
                             remaining: inout Int, entries: inout [Entry]) throws {
        guard let directory = fdopendir(fd) else {
            close(fd)
            throw Failure.unavailable
        }
        defer { closedir(directory) }
        while true {
            errno = 0
            guard let item = readdir(directory) else {
                guard errno == 0 else { throw Failure.unavailable }
                return
            }
            let name = withUnsafePointer(to: item.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(validatingCString: $0) }
            }
            guard let name, name != ".", name != ".." else { continue }
            remaining -= 1
            guard remaining >= 0, !Task.isCancelled else { throw Failure.tooLarge }
            guard !name.hasPrefix("."), name.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { throw Failure.unavailable }
            switch info.st_mode & S_IFMT {
            case S_IFDIR:
                guard path.count < 16 else { throw Failure.tooLarge }
                let next = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard next >= 0 else { throw Failure.unavailable }
                try scan(next, origin: origin, root: root, path: path + [name], remaining: &remaining, entries: &entries)
            case S_IFREG:
                guard name.lowercased().hasSuffix(".acp"), info.st_nlink == 1,
                      info.st_size > 0, info.st_size <= Int64(maximumPresetBytes) else { continue }
                let relative = (path + [name]).joined(separator: "/")
                let url = root.appendingPathComponent(relative, isDirectory: false)
                guard url.path.utf8.count < Int(PATH_MAX) else { continue }
                entries.append(Entry(origin: origin, relative: relative, url: url, info: info))
            default: continue
            }
        }
    }

    func read(_ entry: Entry) throws -> Preset {
        let fd = open(entry.url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw Failure.stalePreset }
        defer { close(fd) }
        let bytes = try Self.bytes(fd, maximum: Self.maximumPresetBytes, version: entry.version,
                                   failure: .stalePreset)
        guard bytes.prefix(64).containsMarker else { throw Failure.invalidPreset }
        return Preset(id: entry.id, name: entry.name, category: entry.category,
                      origin: entry.origin, url: entry.url, data: bytes)
    }

    static func bytes(_ fd: Int32, maximum: Int, version: String,
                      failure: Failure) throws -> Data {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink == 1, info.st_size > 0, info.st_size <= Int64(maximum),
              revision(info) == version else { throw failure }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(info.st_size) + 1),
              data.count == Int(info.st_size), fstat(fd, &info) == 0,
              revision(info) == version else { throw failure }
        return data
    }
}

private extension Data {
    var containsMarker: Bool {
        drop(while: { $0 == 10 || $0 == 13 }).starts(with: "<alchemypreset>".utf8)
    }
}
