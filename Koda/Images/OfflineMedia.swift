import Foundation
import KodaCore

/// Independent queues so a slow lyrics provider never blocks a playlist's covers.
@MainActor
final class OfflineMedia {
    private let downloads: Downloads
    private let settings: AppSettings
    private var covers: [Song] = []
    private var lyrics: [Song] = []
    private var savingCovers = false
    private var savingLyrics = false
    private var lastScan = Date.distantPast
    private let wifi: URLSession = {
        let config = URLSessionConfiguration.default
        config.allowsCellularAccess = false
        return URLSession(configuration: config)
    }()

    init(downloads: Downloads, settings: AppSettings) {
        self.downloads = downloads
        self.settings = settings
        downloads.onDownloaded = { [weak self] song in self?.enqueue([song]) }
        let urls = downloads.songs.compactMap { $0.artwork?.url }
        Task {
            await ImagePipeline.shared.prune(keeping: urls)
            refresh()
        }
    }

    func refresh(reconnected: Bool = false) {
        guard reconnected || Date.now.timeIntervalSince(lastScan) > 3600 else { return }
        covers.removeAll()
        lyrics.removeAll()
        lastScan = .now
        enqueue(downloads.songs.filter { downloads.state(of: $0) == .downloaded })
    }

    private var session: URLSession { downloads.allowsCellular ? .shared : wifi }

    private func enqueue(_ songs: [Song]) {
        covers.append(contentsOf: songs.reversed())
        lyrics.append(contentsOf: songs.reversed())
        if !savingCovers {
            savingCovers = true
            Task(priority: .utility) {
                while let song = covers.popLast() {
                    guard downloads.state(of: song) == .downloaded, let art = song.artwork else { continue }
                    await ImagePipeline.shared.saveOffline(art, session: session)
                }
                savingCovers = false
            }
        }
        if !savingLyrics {
            savingLyrics = true
            Task(priority: .utility) {
                while let song = lyrics.popLast() {
                    guard downloads.state(of: song) == .downloaded else { continue }
                    _ = await LyricsClient(session: session).lyrics(for: song, sources: settings.lyricsSources)
                }
                savingLyrics = false
            }
        }
    }
}
