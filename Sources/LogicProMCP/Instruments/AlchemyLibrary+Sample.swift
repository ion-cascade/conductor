import AudioToolbox
import AVFoundation
import Darwin
import Foundation

extension AlchemyLibrary {
    struct Sample {
        let url: URL
        // Retain the file selected for this operation. Equal PCM or bytes
        // alone cannot establish that a later open refers to that revision.
        let revision: String
        let data: Data
        let sha256: String
        let sampleRate: Double
        let channels: Int
        let frames: Int64

        var report: [String: Any] {
            ["name": url.lastPathComponent, "sha256": sha256, "sample_rate": sampleRate,
             "channels": channels, "frames": frames, "bytes": data.count]
        }
    }

    static let maximumSampleBytes = 32 * 1024 * 1024

    /// Importers can stage these validated bytes. No path from the caller is
    /// interpreted as a glob, a remote URL or a path to an arbitrary document.
    func sample(path: String) throws -> Sample {
        let prefix = home.appendingPathComponent("Music", isDirectory: true).path + "/"
        guard path.utf8.count < Int(PATH_MAX), path.hasPrefix(prefix),
              AppleScriptSafety.isValidFilePath(path), !path.contains("//"),
              !path.dropFirst(prefix.count).split(separator: "/").contains(where: { $0.hasPrefix(".") })
        else { throw Failure.invalidSamplePath }
        let url = URL(fileURLWithPath: path, isDirectory: false)
        let ext = url.pathExtension.lowercased()
        guard ["wav", "wave", "aif", "aiff"].contains(ext) else { throw Failure.invalidSample }
        let flags = O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY
        let fd = open(path, flags)
        guard fd >= 0 else { throw Failure.invalidSamplePath }
        defer { close(fd) }
        var info = stat()
        var volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0
        else { throw Failure.invalidSamplePath }
        let revision = Self.revision(info)
        let data = try Self.bytes(fd, maximum: Self.maximumSampleBytes, version: revision, failure: .invalidSample)
        let wave = ext == "wav" || ext == "wave"
        let validHeader = wave
            ? data.starts(with: "RIFF".utf8) || data.starts(with: "RIFX".utf8)
            : data.starts(with: "FORM".utf8)
        let held = "/dev/fd/\(fd)"
        guard validHeader, ProjectExportContainerCompletion.isComplete(at: held, size: info.st_size),
              lseek(fd, 0, SEEK_SET) == 0,
              let audio = try? AVAudioFile(forReading: URL(fileURLWithPath: held)),
              audio.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatLinearPCM,
              (1...2).contains(audio.processingFormat.channelCount),
              audio.processingFormat.sampleRate.isFinite, audio.processingFormat.sampleRate > 0,
              audio.length > 0, audio.length <= Int64(data.count),
              let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 16_384)
        else { throw Failure.invalidSample }
        var remaining = audio.length
        while remaining > 0 {
            let count = AVAudioFrameCount(min(remaining, Int64(buffer.frameCapacity)))
            guard !Task.isCancelled, (try? audio.read(into: buffer, frameCount: count)) != nil,
                  buffer.frameLength == count, let samples = buffer.floatChannelData else {
                throw Failure.invalidSample
            }
            for channel in 0..<Int(audio.processingFormat.channelCount) {
                for frame in 0..<Int(count) where !samples[channel][frame * buffer.stride].isFinite {
                    throw Failure.invalidSample
                }
            }
            remaining -= Int64(count)
        }
        let current = open(path, flags)
        guard current >= 0 else { throw Failure.invalidSamplePath }
        defer { close(current) }
        guard fstat(current, &info) == 0, Self.revision(info) == revision else { throw Failure.invalidSamplePath }
        return Sample(url: url, revision: revision, data: data, sha256: Self.digest(data),
                      sampleRate: audio.processingFormat.sampleRate,
                      channels: Int(audio.processingFormat.channelCount), frames: audio.length)
    }
}
