import Darwin
import Foundation

extension AlchemyLibrary {
    private static let destination = userComponents + ["Conductor"]

    /// Check before opening any native panels. Publication repeats the check in
    /// the destination directory and uses an exclusive rename as the final guard.
    func preflight(name: String) throws {
        try Self.check(name)
        let url = home.appendingPathComponent(Self.destination.joined(separator: "/"), isDirectory: true)
        let parent = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard parent >= 0 else {
            guard errno == ENOENT else { throw Failure.saveFailed }
            // The scanner counts the new Conductor directory and its file.
            _ = try catalog(reserving: 2)
            return
        }
        defer { close(parent) }
        try Self.requireUnused(parent, "\(name).acp")
        _ = try catalog(reserving: 1)
    }

    func save(name: String, data: Data, pair: AlchemyPortablePair? = nil) throws -> Preset {
        try AlchemyPublication.check()
        try preflight(name: name)
        let bytes = try Self.renamed(data, to: name)
        let base = open(home.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard base >= 0 else { throw Failure.saveFailed }
        defer { close(base) }
        guard let parent = try? SecureFD.ensureDirectory(baseFD: base, components: Self.destination, mode: 0o700)
        else { throw Failure.saveFailed }
        defer { close(parent) }
        let directory = home.appendingPathComponent(Self.destination.joined(separator: "/"), isDirectory: true)
        let file = "\(name).acp"
        try Self.requireUnused(parent, file)
        let temporary = ".conductor-\(UUID().uuidString).tmp"
        guard let fd = try? SecureFD.createFile(parentFD: parent, name: temporary, mode: 0o600)
        else { throw Failure.saveFailed }
        defer { close(fd) }
        var identity = stat()
        guard fstat(fd, &identity) == 0 else { throw Failure.saveFailed }
        func ours(_ leaf: String) -> stat? {
            var current = stat()
            guard fstatat(parent, leaf, &current, AT_SYMLINK_NOFOLLOW) == 0,
                  current.st_nlink == 1, current.st_dev == identity.st_dev,
                  current.st_ino == identity.st_ino else { return nil }
            return current
        }
        var published = false
        defer {
            if !published, ours(temporary) != nil { _ = unlinkat(parent, temporary, 0) }
        }
        do {
            try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: bytes)
            try pair?.install(on: fd, preset: bytes)
        } catch { throw Failure.saveFailed }
        guard fsync(fd) == 0, ours(temporary)?.st_size == Int64(bytes.count),
              Self.bound(parent, directory) else { throw Failure.saveFailed }
        try AlchemyPublication.claim("alchemy_commit_preset")
        guard renameatx_np(parent, temporary, parent, file, UInt32(RENAME_EXCL)) == 0
        else { throw errno == EEXIST ? Failure.exists : Failure.saveFailed }
        published = true
        // A failed readback leaves the published patch intact and reports an
        // uncertain result. Retrying must never overwrite this destination.
        guard fsync(parent) == 0, let saved = ours(file), Self.bound(parent, directory) else {
            throw Failure.unverified
        }
        let url = directory.appendingPathComponent(file, isDirectory: false)
        let entry = Entry(origin: "user", relative: "Conductor/\(file)", url: url, info: saved)
        guard let preset = try? load(id: entry.id), preset.data == bytes, ours(file) != nil,
              Self.bound(parent, directory) else { throw Failure.unverified }
        return preset
    }

    private static func bound(_ parent: Int32, _ directory: URL) -> Bool {
        let check = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard check >= 0 else { return false }
        defer { close(check) }
        var original = stat(), current = stat()
        return fstat(parent, &original) == 0 && fstat(check, &current) == 0
            && original.st_dev == current.st_dev && original.st_ino == current.st_ino
            && current.st_uid == getuid()
    }

    private static func requireUnused(_ parent: Int32, _ file: String) throws {
        var info = stat()
        if fstatat(parent, file, &info, AT_SYMLINK_NOFOLLOW) == 0 { throw Failure.exists }
        guard errno == ENOENT else { throw Failure.saveFailed }
    }

    private static func check(_ name: String) throws {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_()"))
        guard (1...96).contains(name.utf8.count),
              name == name.trimmingCharacters(in: .whitespacesAndNewlines),
              name.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              name.rangeOfCharacter(from: .alphanumerics) != nil else { throw Failure.invalidName }
    }

    /// Only the Name in the preset header changes. This preserves CRLF, repeated
    /// parameter sections, asset references and arbitrary extension data.
    static func renamed(_ data: Data, to name: String) throws -> Data {
        guard data.count <= maximumPresetBytes else { throw Failure.invalidPreset }
        var found: Range<Data.Index>?
        var header = false, product = false, body = false
        for line in data.prefix(65536).split(separator: 10, omittingEmptySubsequences: true) {
            let content = line.last == 13 ? line.dropLast() : line
            guard !content.isEmpty else { continue }
            guard let text = String(data: content, encoding: .utf8), !text.contains("\0")
            else { throw Failure.invalidPreset }
            if !header {
                guard text == "<alchemypreset>" else { throw Failure.invalidPreset }
                header = true
                continue
            }
            if text.hasPrefix("<") {
                body = true
                break
            }
            if text == "Product = Alchemy" { product = true }
            if text.hasPrefix("Name = ") {
                guard found == nil else { throw Failure.invalidPreset }
                found = content.startIndex..<content.endIndex
            }
        }
        guard product, body, let found else { throw Failure.invalidPreset }
        var copy = data
        copy.replaceSubrange(found, with: "Name = \(name)".utf8)
        guard copy.count <= maximumPresetBytes else { throw Failure.invalidPreset }
        return copy
    }
}
