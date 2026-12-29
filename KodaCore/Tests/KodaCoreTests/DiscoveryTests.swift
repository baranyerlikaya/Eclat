import Foundation
import Testing
@testable import KodaCore

struct DiscoveryTests {
    private let a = Song(id: "1", title: "First", artistLine: "One")
    private let b = Song(id: "2", title: "Second", artistLine: "One")
    private let c = Song(id: "3", title: "Third", artistLine: "Two")

    @Test func feedbackAndNeutrality() throws {
        var taste = DiscoveryTaste()
        taste.record(.like, for: a)
        #expect(taste.choice(for: a) == .like)
        #expect(taste.ranked([c, b, b]) == [b, c])
        taste.record(.unsure, for: a)
        #expect(taste.ranked([c, b]) == [c, b])
        #expect(taste.ranked([b, c]) == [b, c])
        taste.record(.dislike, for: a)
        #expect(taste.ranked([a, b, c]) == [c, b])
        let restored = try JSONDecoder().decode(DiscoveryTaste.self, from: JSONEncoder().encode(taste))
        #expect(restored == taste)
    }

    @Test func pairedDecisions() {
        var local = DiscoveryTaste(), peer = DiscoveryTaste()
        local.record(.like, for: a, at: .distantPast)
        peer.record(.dislike, for: a)
        local.merge(peer)
        #expect(local.ranked([a, b, c]) == [c, b])
        var first = DownloadChoices(), second = DownloadChoices()
        first.record([a, b], adding: true, at: .distantPast)
        second.record([a], adding: false)
        second.record([c], adding: true)
        first.merge(second)
        second.merge(first)
        #expect(first == second)
        #expect(Set(first.songs) == Set([b, c]))
    }

    @Test func previewTraversesEveryPart() {
        let ranges = DiscoveryTaste.excerpts(duration: 180)
        #expect(ranges.count == 36)
        #expect(Array(ranges.prefix(4)) == [0..<5, 25..<30, 50..<55, 75..<80])
        #expect(ranges[7] == 175..<180)
        #expect(ranges[8] == 5..<10)
        #expect(ranges[15] == 10..<15)
        #expect(ranges[22] == 15..<20)
        #expect(ranges[29] == 20..<25)
        for length in [0.5, 2, 5, 5.3, 11, 16.2, 61, 229, 241.7] {
            let ordered = DiscoveryTaste.excerpts(duration: length).sorted { $0.lowerBound < $1.lowerBound }
            #expect(ordered.first?.lowerBound == 0)
            #expect(ordered.last?.upperBound == length)
            for (left, right) in zip(ordered, ordered.dropFirst()) {
                #expect(left.upperBound == right.lowerBound)
                #expect(left.upperBound - left.lowerBound == 5)
            }
        }
    }

    @Test func previewTiming() {
        for length in [0.12, 1.5, 4.9, 5.5, 15, 20, 24.9, 25, 26, 48, 125, 309.2, 3670] {
            let excerpts = DiscoveryTaste.excerpts(duration: length)
            for part in excerpts {
                let overlap = DiscoveryTaste.fadeDuration(for: part)
                #expect(overlap > 0 && overlap <= 0.38)
                #expect(overlap * 2 < part.upperBound - part.lowerBound)
            }
            for (left, right) in zip(excerpts, excerpts.dropFirst()) where right.lowerBound > left.lowerBound && right.lowerBound >= 25 {
                #expect(right.lowerBound - left.upperBound == 20)
            }
        }
    }

    @Test func invalidDurationsHaveNoPreview() {
        for value in [0.0, -1, .nan, .infinity, 86400] {
            #expect(DiscoveryTaste.excerpts(duration: value).isEmpty)
        }
    }

}

struct OfflinePersistenceTests {
    @Test func timedLyricsSurviveRelaunchAndRespectSourceOrder() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let word = LyricWord(text: "test", start: 1, end: 2)
        let lyrics = Lyrics.synced([LyricLine(id: 0, time: 1, text: "test", words: [word], background: [word], voice: .duet)])
        let key = "song|lrclib,betterLyrics"
        await LyricsCache(directory: folder).store(lyrics, for: key)
        let reopened = LyricsCache(directory: folder)
        #expect(await reopened[key] == lyrics)
        #expect(await reopened["song|betterLyrics,lrclib"] == nil)
        await reopened.clear()
        #expect(await LyricsCache(directory: folder)[key] == nil)
    }
    @Test func opusIsPublishedOnlyWhenNoOtherLoaderUsesTheFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AudioStore(directory: folder)
        let temp = folder.appendingPathComponent("input")
        try Data([1, 2, 3]).write(to: temp)
        let stream = ResolvedStream(videoId: "a", url: temp, userAgent: "", itag: 251)
        store.markDownloaded([Song(id: "a", title: "Test", artistLine: "")])
        store.beginUse("a")
        store.beginUse("a")
        #expect(try !store.installOpus(temp, length: 3, stream: stream))
        store.endUse("a")
        #expect(try store.installOpus(temp, length: 3, stream: stream))
        store.endUse("a")
        store.flush()
        let reopened = AudioStore(directory: folder)
        let url = try #require(reopened.completeStream("a")?.url)
        #expect(url.pathExtension == "caf")
        #expect(try Data(contentsOf: url) == Data([1, 2, 3]))
        reopened.removeAllDownloads()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
