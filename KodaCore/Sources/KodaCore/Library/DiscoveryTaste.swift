import Foundation

/// One decision per track, merged independently so simultaneous votes on different tracks survive.
public struct DiscoveryTaste: Codable, Equatable, Sendable {
    public enum Choice: Int, Codable, Sendable { case dislike = -1, unsure = 0, like = 1 }
    private struct Vote: Codable, Equatable, Sendable {
        var artist: String
        var choice: Choice
        var date: Date
    }
    private var votes: [String: Vote] = [:]
    public init() {}

    public mutating func record(_ choice: Choice, for song: Song, at date: Date = .now) {
        votes[song.id] = Vote(artist: Self.artist(song), choice: choice, date: date)
    }

    public func choice(for song: Song) -> Choice? { votes[song.id]?.choice }

    private static func artist(_ song: Song) -> String {
        song.artists.first?.id ?? song.artistLine.lowercased()
    }

    public mutating func merge(_ other: Self) {
        votes.merge(other.votes) { $0.date >= $1.date ? $0 : $1 }
    }

    public func ranked(_ songs: [Song]) -> [Song] {
        var scores: [String: Int] = [:]
        for vote in votes.values where !vote.artist.isEmpty {
            scores[vote.artist, default: 0] += vote.choice.rawValue
        }
        var seen = Set<String>()
        func score(_ song: Song) -> Int {
            let artist = scores[Self.artist(song), default: 0]
            return min(4, max(-4, artist)) - (votes[song.id] == nil ? 0 : 10)
        }
        return songs.filter { seen.insert($0.id).inserted && votes[$0.id]?.choice != .dislike }
            .sorted { score($0) > score($1) }
    }

    public static func excerpt(duration: Double, round: Int) -> Range<Double> {
        let length = duration.isFinite ? max(0, duration) : 0
        let start = max(0, length - 5) * [0.15, 0.48, 0.76][max(0, round) % 3]
        return start..<min(length, start + 5)
    }
}

/// Only sync the intent to keep a song. Removing a mark never deletes audio on a peer.
public struct DownloadChoices: Codable, Equatable, Sendable {
    private struct Mark: Codable, Equatable, Sendable {
        let date: Date
        let song: Song?
    }
    private var marks: [String: Mark] = [:]
    public init() {}

    public var songs: [Song] { marks.values.sorted { $0.date > $1.date }.compactMap(\.song) }

    public mutating func record(_ songs: [Song], adding: Bool, at date: Date = .now) {
        for song in songs { marks[song.id] = Mark(date: date, song: adding ? song : nil) }
    }

    public mutating func merge(_ other: Self) {
        marks.merge(other.marks) { $0.date >= $1.date ? $0 : $1 }
    }
}
