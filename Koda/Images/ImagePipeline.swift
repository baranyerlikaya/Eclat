import CryptoKit
import ImageIO
import KodaCore
import MediaPlayer
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Loads artwork once, at the size it is drawn.
///
/// Decoding a 544px cover for a 48pt row wastes memory a long shelf cannot
/// afford, so images are downsampled while decoding and cached per size.
/// Downloads go through `URLCache`, so a relaunch draws from disk.
actor ImagePipeline {
    static let shared = ImagePipeline()

    private let session: URLSession
    // NSCache is thread-safe; it is read without hopping onto the actor for a view's first frame.
    private nonisolated(unsafe) let memory = NSCache<NSString, PlatformImage>()
    private var inFlight: [String: Task<PlatformImage?, Never>] = [:]
    private var requests: [URL: Task<Data?, Never>] = [:]
    private let offline = URL.applicationSupportDirectory.appending(path: "Koda/OfflineCovers")

    // All row, player and widget sizes of the same Google cover share one original.
    private func file(for url: URL) -> URL {
        let original = Artwork(url: url).url(pixels: 720)
        let digest = SHA256.hash(data: Data(original.absoluteString.utf8))
        return offline.appendingPathComponent(digest.map { String(format: "%02x", $0) }.joined())
    }

    func prune(keeping urls: [URL]) async {
        guard let files = try? FileManager.default.contentsOfDirectory(at: offline, includingPropertiesForKeys: nil),
              !files.isEmpty else { return }
        var keep = Set<String>()
        for (index, url) in urls.enumerated() {
            if index.isMultiple(of: 32) { await Task.yield() }
            keep.insert(file(for: url).lastPathComponent)
        }
        for file in files where !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func saveOffline(_ artwork: Artwork, session: URLSession) async {
        let url = artwork.url(pixels: 720)
        let target = file(for: url)
        guard !FileManager.default.fileExists(atPath: target.path) else { return }
        let data: Data
        if let cached = cachedBytes(url) {
            data = cached
        } else if let pair = try? await session.data(from: url),
                  (pair.1 as? HTTPURLResponse)?.statusCode == 200,
                  Self.downsample(pair.0, pixels: 16) != nil {
            data = pair.0
        } else {
            return
        }
        try? FileManager.default.createDirectory(at: offline, withIntermediateDirectories: true)
        try? data.write(to: target, options: .atomic)
    }

    private func cachedBytes(_ url: URL) -> Data? {
        guard let response = session.configuration.urlCache?.cachedResponse(for: URLRequest(url: url)),
              (response.response as? HTTPURLResponse)?.statusCode == 200,
              Self.downsample(response.data, pixels: 16) != nil else { return nil }
        return response.data
    }

    private func bytes(_ url: URL) async -> Data? {
        if let request = requests[url] { return await request.value }
        let request = Task<Data?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return data
        }
        requests[url] = request
        defer { requests[url] = nil }
        return await request.value
    }

    init() {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 300 << 20, directory: URL.cachesDirectory.appending(path: "artwork"))
        config.requestCachePolicy = .returnCacheDataElseLoad
        session = URLSession(configuration: config)
        memory.totalCostLimit = 80 << 20
    }

    /// Bytes of artwork kept on disk.
    func diskUsage() -> Int {
        session.configuration.urlCache?.currentDiskUsage ?? 0
    }

    /// Keep the covers belonging to downloads.
    func clear() {
        session.configuration.urlCache?.removeAllCachedResponses()
        memory.removeAllObjects()
    }

    /// A cached image, without waiting; for the first frame of a view.
    nonisolated func cached(_ url: URL, pixels: Int) -> PlatformImage? {
        memory.object(forKey: Self.key(url, pixels) as NSString)
    }

    func image(_ url: URL, pixels: Int) async -> PlatformImage? {
        let key = Self.key(url, pixels)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let running = inFlight[key] { return await running.value }
        let task = Task<PlatformImage?, Never> {
            let local = file(for: url)
            if let data = try? Data(contentsOf: local, options: .mappedIfSafe) {
                if let image = Self.downsample(data, pixels: pixels) { return image }
                try? FileManager.default.removeItem(at: local)
            }
            if let data = await bytes(url), let image = Self.downsample(data, pixels: pixels) { return image }
            // An offline page may only have been opened at another display size.
            let art = Artwork(url: url)
            for size in [720, 600, 480, 300, 240, 120] {
                let alternate = art.url(pixels: size)
                if alternate != url, let data = cachedBytes(alternate) {
                    return Self.downsample(data, pixels: pixels)
                }
            }
            return nil
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil
        if let image {
            memory.setObject(image, forKey: key as NSString, cost: Self.cost(image))
        }
        return image
    }

    /// Download into the disk cache without decoding: for pictures wanted soon, not yet, so they
    /// draw from disk when they're shown without holding memory until then.
    func warm(_ url: URL) async {
        guard session.configuration.urlCache?.cachedResponse(for: URLRequest(url: url)) == nil,
              !FileManager.default.fileExists(atPath: file(for: url).path) else { return }
        _ = await bytes(url)
    }

    /// The request handler runs on a MediaPlayer queue, so it must not be main-actor isolated.
    nonisolated static func nowPlayingArtwork(_ image: PlatformImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }

    /// Bytes the decoded image holds: images are made one point per pixel.
    private nonisolated static func cost(_ image: PlatformImage) -> Int {
        Int(image.size.width * image.size.height * 4)
    }

    private static func key(_ url: URL, _ pixels: Int) -> String { "\(pixels)|\(url.absoluteString)" }

    private nonisolated static func downsample(_ data: Data, pixels: Int) -> PlatformImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return PlatformImage(cgImage: cg)
    }
}
