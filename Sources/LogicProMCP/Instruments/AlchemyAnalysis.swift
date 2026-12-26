import Darwin
import Foundation

/// Staging can outlast the request. Recheck the current caller and reserve
/// each permanent file separately against the server's deadline race.
enum AlchemyPublication {
    static func check() throws {
        try Task.checkCancellation()
        guard let context = OperationTraceContext.current else { return }
        guard context.ownsGate(), !context.cancellationRequested(),
              context.deadline.map({ ContinuousClock.now < $0 }) ?? true else { throw CancellationError() }
    }

    static func claim(_ stage: String) throws {
        try check()
        guard OperationTraceContext.claimDeadlineEffect(stage, rejectTaskCancellationWithoutContext: true)
        else { throw CancellationError() }
    }
}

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

    private struct Staged {
        let file: String
        let entry: AlchemyAnalysis
        let fd: Int32
        let identity: stat

        func owns(_ name: String, in parent: Int32) -> Bool {
            var current = stat()
            return fstatat(parent, name, &current, AT_SYMLINK_NOFOLLOW) == 0 && current.st_nlink == 1
                && identity.st_dev == current.st_dev && identity.st_ino == current.st_ino
        }
    }

    /// Validate every destination before exposing any new analysis. A conflict
    /// on a later source or interrupted staging must leave earlier names free.
    /// Commits are exclusive per file. Never remove a published digest that
    /// another patch could already have adopted.
    static func publish(_ entries: [Self], using decoder: AlchemySampleReadback.Decoder) throws {
        try AlchemyPublication.check()
        guard let first = entries.first, entries.count <= AlchemyPatch.sourceIDs.count,
              entries.allSatisfy({ $0.home.path.utf8.elementsEqual(first.home.path.utf8) })
        else { throw Failure.layout }
        for entry in entries {
            if let predecessor = entry.predecessor {
                let prior = entry.url.deletingLastPathComponent().appendingPathComponent(predecessor + ".aaz", isDirectory: false)
                let previous = try decoder.analysisBytes(prior)
                guard AlchemyLibrary.digest(previous) == predecessor else { throw Failure.identity }
            }
        }
        let base = open(AlchemySampleReadback.physicalPath(first.home), Self.flags)
        guard base >= 0 else { throw Failure.path }
        defer { close(base) }
        guard let parent = try? SecureFD.ensureDirectory(baseFD: base, components: Self.components, mode: 0o700)
        else { throw Failure.path }
        defer { close(parent) }
        guard first.bound(parent) else { throw Failure.path }
        var missing = [Self]()
        for entry in entries {
            let name = entry.url.lastPathComponent
            var existing = stat()
            if fstatat(parent, name, &existing, AT_SYMLINK_NOFOLLOW) == 0 {
                try entry.verify(using: decoder)
            } else {
                guard errno == ENOENT else { throw Failure.path }
                if let same = missing.first(where: { $0.digest == entry.digest }) {
                    guard same.bytes == entry.bytes else { throw Failure.identity }
                } else {
                    missing.append(entry)
                }
            }
        }
        var staged = [Staged]()
        defer {
            for item in staged {
                if item.owns(item.file, in: parent) { _ = unlinkat(parent, item.file, 0) }
                close(item.fd)
            }
        }
        for entry in missing {
            try AlchemyPublication.check()
            let temporary = ".analysis-\(UUID().uuidString).tmp"
            guard let fd = try? SecureFD.createFile(parentFD: parent, name: temporary, mode: 0o600)
            else { throw Failure.path }
            var identity = stat()
            guard fstat(fd, &identity) == 0 else {
                close(fd)
                throw Failure.identity
            }
            staged.append(Staged(file: temporary, entry: entry, fd: fd, identity: identity))
            do {
                try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: entry.bytes)
            } catch { throw Failure.path }
            guard fsync(fd) == 0 else { throw Failure.identity }
        }
        try decoder.renew()
        try Task.checkCancellation()
        guard first.bound(parent), staged.allSatisfy({ $0.owns($0.file, in: parent) }) else {
            throw Failure.identity
        }
        for item in staged {
            try Task.checkCancellation()
            let name = item.entry.url.lastPathComponent
            guard item.owns(item.file, in: parent), first.bound(parent) else { throw Failure.identity }
            try AlchemyPublication.claim("alchemy_commit_analysis")
            if renameatx_np(parent, item.file, parent, name, UInt32(RENAME_EXCL)) == 0 {
                guard fsync(parent) == 0, item.owns(name, in: parent) else { throw Failure.identity }
            } else if errno != EEXIST {
                throw Failure.path
            }
            try item.entry.verify(using: decoder)
        }
        guard first.bound(parent) else { throw Failure.identity }
        try decoder.renew()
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
