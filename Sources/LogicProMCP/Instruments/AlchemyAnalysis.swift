import Darwin
import Foundation

/// An additive analysis is opaque native state. Its own complete byte identity
/// is independent of the decoded original PCM. Never infer the former from
/// the latter, or reuse an analysis based only on its name.
struct AlchemyAnalysis {
    private typealias Failure = AlchemySampleReadback.Failure
    private static let components = AlchemyLibrary.userComponents + ["Conductor", "Analysis"]
    private static let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC
    private let home: URL
    let predecessor: String?
    private let bytes: Data
    private let payloadOffset: Int
    var payload: Data { Data(bytes.dropFirst(payloadOffset)) }
    let digest: String
    let url: URL

    static func suffix(spectral: Bool, combined: Bool, formant: Bool) -> String {
        let engine = combined ? "AS" : spectral ? "S" : "A"
        return "-" + engine + (formant ? "F" : "") + ".aaz"
    }

    init(home: URL, source: URL, key: String, zone: URL, folder: URL?, spectral: Bool = false, combined: Bool = false,
         formant: Bool = true, decoder: AlchemySampleReadback.Decoder) throws {
        let directory = home.appendingPathComponent(Self.components.joined(separator: "/"), isDirectory: true)
        let file = zone.lastPathComponent
        if let folder {
            let prefix = folder.lastPathComponent + key.uppercased() + "0000-"
            let suffix = Self.suffix(spectral: spectral, combined: combined, formant: formant)
            guard file.utf8.starts(with: prefix.utf8), file.hasSuffix(suffix) else { throw Failure.path }
            let stem = String(file.dropFirst(prefix.count).dropLast(suffix.count))
            // A fresh import uses the original filename. After loading a
            // managed patch Logic embeds the prior analysis name instead.
            if stem.utf8.elementsEqual(source.deletingPathExtension().lastPathComponent.utf8) {
                predecessor = nil
            } else {
                guard Self.isDigest(stem) else { throw Failure.path }
                predecessor = stem
            }
        } else {
            predecessor = nil
            guard zone.deletingLastPathComponent().path.utf8.elementsEqual(directory.path.utf8),
                  file.hasSuffix(".aaz"), Self.isDigest(String(file.dropLast(4))) else { throw Failure.path }
        }

        let data = try decoder.analysisBytes(zone)
        guard data.starts(with: [0x41, 0x41, 0x5a, 0x14]),
              let end = data.dropFirst(4).prefix(Int(PATH_MAX)).firstIndex(of: 0),
              end > 4, end + 1 < data.count else { throw Failure.layout }
        let embedded = data[4..<end]
        let path = source.path
        let relative = path.utf8.starts(with: (home.path + "/").utf8)
            ? "~" + String(path.dropFirst(home.path.count)) : ""
        guard embedded.elementsEqual(path.utf8) || embedded.elementsEqual(relative.utf8) else { throw Failure.mismatch }

        let hash = AlchemyLibrary.digest(data)
        let destination = directory.appendingPathComponent(hash + ".aaz", isDirectory: false)
        guard destination.path.utf8.count < Int(PATH_MAX),
              folder != nil || zone.path.utf8.elementsEqual(destination.path.utf8) else { throw Failure.identity }
        self.home = home
        bytes = data
        payloadOffset = end + 1
        digest = hash
        url = destination
    }

    private static func isDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    func verify(using decoder: AlchemySampleReadback.Decoder) throws {
        guard try decoder.analysisBytes(url) == bytes else { throw Failure.identity }
    }

    /// Called only after a complete fresh export and all other sources were
    /// checked. The destination may be reused byte-for-byte, never repaired.
    func publish(using decoder: AlchemySampleReadback.Decoder) throws {
        try Task.checkCancellation()
        if let predecessor {
            let prior = url.deletingLastPathComponent().appendingPathComponent(predecessor + ".aaz", isDirectory: false)
            let previous = try decoder.analysisBytes(prior)
            guard AlchemyLibrary.digest(previous) == predecessor else { throw Failure.identity }
        }
        let base = open(AlchemySampleReadback.physicalPath(home), Self.flags)
        guard base >= 0 else { throw Failure.path }
        defer { close(base) }
        guard let parent = try? SecureFD.ensureDirectory(baseFD: base, components: Self.components, mode: 0o700)
        else { throw Failure.path }
        defer { close(parent) }
        guard bound(parent) else { throw Failure.path }
        let name = url.lastPathComponent
        var existing = stat()
        if fstatat(parent, name, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
            try verify(using: decoder)
            guard bound(parent) else { throw Failure.identity }
            return
        }
        guard errno == ENOENT else { throw Failure.path }
        let temporary = ".analysis-\(UUID().uuidString).tmp"
        guard let fd = try? SecureFD.createFile(parentFD: parent, name: temporary, mode: 0o600)
        else { throw Failure.path }
        defer { close(fd) }
        var identity = stat()
        guard fstat(fd, &identity) == 0 else { throw Failure.identity }
        func ours(_ file: String) -> Bool {
            var current = stat()
            return fstatat(parent, file, &current, AT_SYMLINK_NOFOLLOW) == 0 && current.st_nlink == 1
                && identity.st_dev == current.st_dev && identity.st_ino == current.st_ino
        }
        defer { if ours(temporary) { _ = unlinkat(parent, temporary, 0) } }
        do {
            try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: bytes)
        } catch { throw Failure.path }
        guard fsync(fd) == 0, ours(temporary), bound(parent) else { throw Failure.identity }
        try Task.checkCancellation()
        if renameatx_np(parent, temporary, parent, name, UInt32(RENAME_EXCL)) == 0 {
            guard fsync(parent) == 0, ours(name) else { throw Failure.identity }
        } else if errno != EEXIST {
            throw Failure.path
        }
        try verify(using: decoder)
        guard bound(parent) else { throw Failure.identity }
    }

    private func bound(_ parent: Int32) -> Bool {
        let path = AlchemySampleReadback.physicalPath(url.deletingLastPathComponent())
        let check = open(path, Self.flags)
        guard check >= 0 else { return false }
        defer { close(check) }
        var original = stat(), current = stat()
        return fstat(parent, &original) == 0 && fstat(check, &current) == 0
            && original.st_dev == current.st_dev && original.st_ino == current.st_ino
            && current.st_uid == getuid()
    }
}
