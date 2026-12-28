import AVFoundation
import Foundation

enum OpusDownload {
    static func fetch(_ stream: ResolvedStream, session: URLSession, store: AudioStore,
                      progressed: @MainActor @Sendable (Double) -> Void) async throws {
        // Bound memory on long mixes. The four parallel downloads stage on disk.
        guard let length = stream.contentLength, length > 0, length <= 48 << 20 else { return }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let caf = base.appendingPathExtension("caf")
        defer {
            try? FileManager.default.removeItem(at: base)
            try? FileManager.default.removeItem(at: caf)
        }
        try Data().write(to: base)
        let handle = try FileHandle(forWritingTo: base)
        defer { try? handle.close() }
        var offset: Int64 = 0
        while offset < length {
            try Task.checkCancellation()
            let end = min(offset + (1 << 20), length)
            var request = URLRequest(url: stream.url)
            request.setValue(stream.userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("bytes=\(offset)-\(end - 1)", forHTTPHeaderField: "Range")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }
            switch http.statusCode {
            case 206:
                guard http.value(forHTTPHeaderField: "Content-Range") == "bytes \(offset)-\(end - 1)/\(length)",
                      data.count == end - offset else { return }
            case 200:
                guard offset == 0, data.count == length else { return }
            default: return
            }
            try handle.write(contentsOf: data)
            offset += Int64(data.count)
            await progressed(Double(offset) / Double(length))
        }
        try Task.checkCancellation()
        let size = try await converter.convert(base, to: caf)
        let asset = AVURLAsset(url: caf)
        guard try await asset.load(.isPlayable), try decodes(caf) else { return }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { return }
        if let expected = stream.duration, abs(expected - duration) > 2 { return }
        try Task.checkCancellation()
        _ = try store.installOpus(caf, length: size, stream: stream)
    }

    private static func decodes(_ url: URL) throws -> Bool {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 960) else { return false }
        try file.read(into: buffer)
        return buffer.frameLength > 0
    }

    private static let converter = Converter()

    private actor Converter {
        func convert(_ source: URL, to target: URL) throws -> Int64 {
            try Task.checkCancellation()
            let data = try OpusContainer.caf(Data(contentsOf: source, options: .mappedIfSafe))
            try data.write(to: target)
            return Int64(data.count)
        }
    }
}
