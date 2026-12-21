import AudioToolbox
import AVFoundation
import CryptoKit
import Darwin
import Foundation

extension AlchemySampleReadback {
    struct PCM: Equatable {
        let sampleRate: Double
        let channels: Int
        let frames: Int64
        let digest: SHA256.Digest
    }

    /// Keep bounded metadata, never all samples in memory. A chain of small
    /// compressed inputs is charged against the same decoded-sample budget.
    final class Decoder {
        private static let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK
        private var files: [String: stat] = [:]
        private var decoded: [String: PCM] = [:]
        private var remaining: Int64 = 128 * 1024 * 1024

        func requireExport(_ url: URL, data: Data) throws {
            try withFile(url, maxBytes: 8 * 1024 * 1024) { fd, size in
                let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
                guard size == Int64(data.count), try input.read(upToCount: data.count + 1) == data else {
                    throw Failure.identity
                }
            }
        }

        func analysisBytes(_ url: URL) throws -> Data {
            try withFile(url, maxBytes: 32 * 1024 * 1024) { fd, size in
                var info = stat()
                let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
                guard fstat(fd, &info) == 0, info.st_uid == getuid(),
                      let bytes = try? input.read(upToCount: Int(size) + 1),
                      bytes.count == Int(size) else { throw Failure.identity }
                return bytes
            }
        }

        func audio(_ url: URL, factoryWave: Bool = false) throws -> PCM {
            let path = (factoryWave ? "factory:" : "") + AlchemySampleReadback.physicalPath(url)
            if let previous = decoded[path] { return previous }
            let caf = url.pathExtension.lowercased() == "caf"
            let result = try withFile(url, maxBytes: (caf ? 40 : 32) * 1024 * 1024) { fd, size in
                let held = URL(fileURLWithPath: "/dev/fd/\(fd)")
                let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
                guard let magic = try input.read(upToCount: 4), lseek(fd, 0, SEEK_SET) == 0 else {
                    throw Failure.audio
                }
                if caf {
                    guard magic == Data("caff".utf8) else { throw Failure.audio }
                } else {
                    let wave = ["wav", "wave"].contains(url.pathExtension.lowercased())
                    let headers = wave ? ["RIFF", "RIFX"] : ["FORM"]
                    guard headers.contains(where: { magic == Data($0.utf8) }) else { throw Failure.audio }
                    if !ProjectExportContainerCompletion.isComplete(at: held.path, size: size) {
                        guard wave, factoryWave, lseek(fd, 0, SEEK_SET) == 0,
                              let data = try input.read(upToCount: Int(size) + 1), data.count == size,
                              AlchemyInstalledRevisions.legacyWave.contains(AlchemyLibrary.digest(data))
                        else { throw Failure.audio }
                    }
                    guard lseek(fd, 0, SEEK_SET) == 0 else { throw Failure.audio }
                }
                return try self.decode(held, caf: caf)
            }
            decoded[path] = result
            return result
        }

        func factorySlices(_ url: URL) throws -> AlchemyMorphSlices? {
            let pcm = try audio(url, factoryWave: true)
            let path = AlchemySampleReadback.physicalPath(url)
            guard let original = files[path] else { throw Failure.identity }
            return try withFile(url, maxBytes: 40 * 1024 * 1024) { fd, size in
                var info = stat()
                guard fstat(fd, &info) == 0, Self.same(original, info) else { throw Failure.identity }
                let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
                return try AlchemyMorphSlices.read(size: Int(size), frames: pcm.frames, rate: pcm.sampleRate) {
                    offset, count in
                    try input.seek(toOffset: UInt64(offset))
                    guard let bytes = try input.read(upToCount: count), bytes.count == count else {
                        throw Failure.identity
                    }
                    return bytes
                }
            }
        }

        private func decode(_ held: URL, caf: Bool) throws -> PCM {
            guard let file = try? AVAudioFile(forReading: held) else { throw Failure.audio }
            let format = file.processingFormat
            let disk = file.fileFormat.streamDescription.pointee
            let count = Int(format.channelCount)
            let frames = file.length
            // Standard AVAudioFile processing is Float32. Never collapse
            // integer low bits or higher-precision floats in an equality test.
            let exactPCM = disk.mFormatID == kAudioFormatLinearPCM &&
                disk.mBitsPerChannel > 0 &&
                disk.mBitsPerChannel <= ((disk.mFormatFlags & kAudioFormatFlagIsFloat) == 0 ? 24 : 32)
            let losslessDepths: [AudioFormatFlags] = [
                kAppleLosslessFormatFlag_16BitSourceData, kAppleLosslessFormatFlag_20BitSourceData,
                kAppleLosslessFormatFlag_24BitSourceData
            ]
            let lossless = caf && disk.mFormatID == kAudioFormatAppleLossless && losslessDepths.contains(disk.mFormatFlags)
            guard exactPCM || lossless,
                  (1...2).contains(count), format.sampleRate.isFinite, format.sampleRate > 0,
                  format.sampleRate == disk.mSampleRate, format.channelCount == disk.mChannelsPerFrame,
                  !format.isInterleaved, format.commonFormat == .pcmFormatFloat32, frames > 0
            else { throw Failure.audio }
            guard frames <= 32 * 1024 * 1024, frames <= remaining / Int64(count) else { throw Failure.limit }
            remaining -= frames * Int64(count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384),
                  buffer.stride == 1 else { throw Failure.audio }
            var hash = SHA256()
            var left = frames
            while left > 0 {
                try Task.checkCancellation()
                let want = AVAudioFrameCount(min(left, Int64(buffer.frameCapacity)))
                guard (try? file.read(into: buffer, frameCount: want)) != nil,
                      buffer.frameLength == want, let samples = buffer.floatChannelData else {
                    throw Failure.audio
                }
                for channel in 0..<count {
                    let values = samples[channel]
                    for frame in 0..<Int(want) where !values[frame].isFinite { throw Failure.audio }
                    hash.update(data: Data(bytes: values, count: Int(want) * MemoryLayout<Float>.size))
                }
                left -= Int64(want)
            }
            return PCM(sampleRate: format.sampleRate, channels: count, frames: frames, digest: hash.finalize())
        }

        /// Bind the original container bytes to the very files that passed
        /// decoding. Avoid reading a repeated zone twice or retaining raw audio.
        func factoryDigest(_ urls: [URL]) throws -> String {
            var known = [String: String]()
            var ordered = [String]()
            for url in urls {
                let path = AlchemySampleReadback.physicalPath(url)
                guard let decodedFile = files[path] else { throw Failure.identity }
                if let previous = known[path] {
                    ordered.append(previous)
                    continue
                }
                let digest = try withFile(url, maxBytes: 40 * 1024 * 1024) { fd, size in
                    var current = stat()
                    guard fstat(fd, &current) == 0, Self.same(current, decodedFile) else { throw Failure.identity }
                    let input = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
                    var hash = SHA256()
                    var remaining = size
                    while remaining > 0 {
                        try Task.checkCancellation()
                        guard let bytes = try input.read(upToCount: min(262_144, Int(remaining))),
                              !bytes.isEmpty else { throw Failure.identity }
                        hash.update(data: bytes)
                        remaining -= Int64(bytes.count)
                    }
                    return hash.finalize().map { String(format: "%02x", $0) }.joined()
                }
                known[path] = digest
                ordered.append(digest)
            }
            try renew()
            return AlchemyLibrary.digest(Data(ordered.joined(separator: "\n").utf8))
        }

        private func withFile<T>(_ url: URL, maxBytes: Int, _ operation: (Int32, Int64) throws -> T) throws -> T {
            try Task.checkCancellation()
            let path = AlchemySampleReadback.physicalPath(url)
            let fd = open(path, Self.flags)
            guard fd >= 0 else { throw Failure.path }
            defer { close(fd) }
            var before = stat(), after = stat(), volume = statfs()
            guard fstat(fd, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
                  before.st_nlink == 1, before.st_size > 0, before.st_size <= Int64(maxBytes),
                  fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0 else {
                throw Failure.path
            }
            let result = try operation(fd, before.st_size)
            guard fstat(fd, &after) == 0, Self.same(before, after) else { throw Failure.identity }
            files[path] = before
            return result
        }

        private static func same(_ a: stat, _ b: stat) -> Bool {
            a.st_dev == b.st_dev && a.st_ino == b.st_ino && a.st_size == b.st_size &&
                a.st_mtimespec.tv_sec == b.st_mtimespec.tv_sec && a.st_mtimespec.tv_nsec == b.st_mtimespec.tv_nsec &&
                a.st_ctimespec.tv_sec == b.st_ctimespec.tv_sec && a.st_ctimespec.tv_nsec == b.st_ctimespec.tv_nsec
        }

        /// Re-open the paths after all comparisons. Replacing a source while a
        /// different source was being decoded must invalidate the whole read.
        func renew() throws {
            for (path, old) in files {
                let fd = open(path, Self.flags)
                guard fd >= 0 else { throw Failure.identity }
                defer { close(fd) }
                var current = stat()
                guard fstat(fd, &current) == 0, Self.same(old, current) else { throw Failure.identity }
            }
        }
    }
}
