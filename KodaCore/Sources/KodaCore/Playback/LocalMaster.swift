import AVFoundation
import AudioToolbox
import CryptoKit
import Foundation

/// User-provided originals live outside the evictable network cache.
enum LocalMaster {
    enum Failure: LocalizedError {
        case format, duration, changed
        var errorDescription: String? {
            switch self {
            case .format: "Choose a playable FLAC, Apple Lossless M4A, or PCM WAV/AIFF file."
            case .duration: "The length differs from this song. Choose the same recording."
            case .changed: "The current song changed. Select the song again."
            }
        }
    }

    static let extensions = ["flac", "m4a", "wav", "aiff", "aif"]
    static func directory(_ storage: URL, id: String) -> URL {
        let key = SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
        return storage.appending(path: "LocalMasters").appending(path: key)
    }

    static func source(in folder: URL) -> URL? {
        extensions.lazy.map { folder.appending(path: "source." + $0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func inspect(_ url: URL, expected: Double?) throws -> Double {
        let file = try AVAudioFile(forReading: url)
        let format = file.fileFormat.streamDescription.pointee
        guard [kAudioFormatFLAC, kAudioFormatAppleLossless, kAudioFormatLinearPCM].contains(format.mFormatID),
              format.mSampleRate > 0, file.length > 0 else { throw Failure.format }
        let seconds = Double(file.length) / format.mSampleRate
        if let expected, expected > 0, abs(expected - seconds) > 3 { throw Failure.duration }
        return seconds
    }

    static func stage(_ url: URL, in folder: URL, expected: Double?) async throws -> URL {
        let ext = url.pathExtension.lowercased()
        guard extensions.contains(ext) else { throw Failure.format }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: UUID().uuidString + "." + ext)
        do {
            try fm.copyItem(at: url, to: copy)
            _ = try inspect(copy, expected: expected)
            let asset = AVURLAsset(url: copy)
            guard try await asset.load(.isPlayable) else { throw Failure.format }
            let video = try await asset.loadTracks(withMediaType: .video)
            guard video.isEmpty else { throw Failure.format }
            return copy
        } catch {
            try? fm.removeItem(at: copy)
            throw error
        }
    }
}
