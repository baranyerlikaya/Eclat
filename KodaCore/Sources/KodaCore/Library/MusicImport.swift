import Foundation

public struct MusicImport: Decodable, Sendable {
    public struct Track: Decodable, Sendable, Hashable {
        public let title: String
        public let artist: String
        public let videoId: String?
    }
    public struct List: Decodable, Sendable {
        public let name: String
        public let songs: [Track]
    }
    public let version: Int
    public let songs: [Track]?
    public let playlists: [List]?

    public static let template = """
    Éclat Music Import v1
    Convert my music export into one UTF-8 JSON file matching the example below.
    Output JSON only, without Markdown. Do not include credentials, private links or audio.
    Preserve playlist names and song order. Put loose tracks under songs.
    Use an existing 11-character YouTube Music videoId only if supplied.
    Otherwise omit videoId. Never invent IDs. Éclat will search by title and artist.
    Required: version 1, at least one track, title and artist for each track.
    Maximum 100 playlists, 1000 tracks total, 2 MiB. Names and fields up to 300 characters.
    {
      "version": 1,
      "songs": [{"title": "Track title", "artist": "Artist name"}],
      "playlists": [
        {"name": "My playlist", "songs": [{"title": "Another track", "artist": "Artist name"}]}
      ]
    }
    """

    public static func read(_ data: Data) throws -> [List] {
        guard data.count <= 2097152 else { throw CocoaError(.fileReadTooLarge) }
        let file = try JSONDecoder().decode(Self.self, from: data)
        var lists = file.playlists ?? []
        guard file.version == 1, lists.count <= 100 else { throw CocoaError(.fileReadCorruptFile) }
        if let songs = file.songs, !songs.isEmpty { lists.insert(List(name: "Imported Music", songs: songs), at: 0) }
        func valid(_ text: String) -> Bool {
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 300
        }
        guard !lists.isEmpty, lists.reduce(0, { $0 + $1.songs.count }) <= 1000,
              lists.allSatisfy({ valid($0.name) && !$0.songs.isEmpty && $0.songs.allSatisfy { track in
                  valid(track.title) && valid(track.artist) && (track.videoId.map {
                      $0.utf8.count == 11 && $0.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
                          (97...122).contains($0) || $0 == 45 || $0 == 95 }
                  } ?? true)
              } }) else { throw CocoaError(.fileReadCorruptFile) }
        return lists
    }
}
