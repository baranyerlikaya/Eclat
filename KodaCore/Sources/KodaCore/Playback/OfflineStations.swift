import Foundation

/// The caller supplies only fully cached tracks. Metadata alone never makes a song playable.
public struct OfflineStations: Sendable {
    public struct Artist: Identifiable, Sendable {
        public let id: String
        public let name: String
        public let songs: [Song]
    }

    public let all: [Song]
    public let favorites: [Song]
    public let artists: [Artist]

    public init(complete: [Song], liked: [Song]) {
        var seen = Set<String>()
        let songs = complete.filter { seen.insert($0.id).inserted }
        all = songs
        let ids = Set(liked.map(\.id))
        favorites = songs.filter { ids.contains($0.id) }
        let grouped = Dictionary(grouping: songs) { song in
            song.artists.first?.id ?? (song.artists.first?.name ?? song.artistLine).lowercased()
        }
        artists = grouped.compactMap { key, tracks -> Artist? in
            guard tracks.count >= 2, let first = tracks.first else { return nil }
            let name = first.artists.first?.name ?? first.artistLine
            guard !name.isEmpty else { return nil }
            return Artist(id: key, name: name, songs: tracks)
        }.sorted { left, right in
            if left.songs.count != right.songs.count { return left.songs.count > right.songs.count }
            return left.id < right.id
        }
    }
}
