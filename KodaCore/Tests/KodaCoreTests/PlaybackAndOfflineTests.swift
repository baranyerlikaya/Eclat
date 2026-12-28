import Foundation
import Testing
@testable import KodaCore

@MainActor
@Suite struct PlaybackAndOfflineTests {
    let day: Int64 = 24 * 60 * 60 * 1000
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var nowMs: Int64 { Int64(now.timeIntervalSince1970 * 1000) }
    let song = Song(id: "dQw4w9WgXcQ", title: "Song", artistLine: "Artist", duration: 213)

    // MARK: Play Here keeps the play

    @Test func aCarriedPlayCountsOnFromWhereItWas() {
        var ledger = ListeningLedger()
        let occurrence = UUID()
        ledger.carryOn(occurrence, heard: 40)
        var actions = ledger.sample(occurrence: occurrence, playing: true, at: 0)
        actions += ledger.sample(occurrence: occurrence, playing: true, at: 5)
        guard case let .record(_, recorded, heard) = actions.first else {
            Issue.record("the carried play is recorded at once: all of it is past 15 seconds")
            return
        }
        #expect(recorded == occurrence && heard == 40, "recorded the moment it starts here")
        var later: [ListeningLedger.Action] = []
        var at: TimeInterval = 10
        while at <= 40 { later += ledger.sample(occurrence: occurrence, playing: true, at: at); at += 5 }
        #expect(later.contains(.amend(play: playID(actions.first), heard: 70)), "and heard on from there")
    }

    func playID(_ action: ListeningLedger.Action?) -> UUID {
        if case let .record(play, _, _) = action { return play }
        return UUID()
    }

    @Test func aCarryForAnotherOccurrenceIsDropped() {
        var ledger = ListeningLedger()
        ledger.carryOn(UUID(), heard: 40)
        let actions = ledger.sample(occurrence: UUID(), playing: true, at: 0) + ledger.sample(occurrence: nil, playing: false, at: 5)
        #expect(actions.isEmpty, "five seconds of another song are a skip")
    }

    @Test func aPlayScrobbledThereIsNotScrobbledAgain() {
        var clock = LastFMListeningClock()
        let occurrence = UUID()
        clock.carryOn(occurrence, heard: 200, startedAt: now, submitted: true)
        let qualified = clock.add(5, to: occurrence, duration: 300, at: now)
        #expect(!qualified)
    }

    @Test func aPlayNotScrobbledThereScrobblesOnceItAllQualifies() {
        var clock = LastFMListeningClock()
        let occurrence = UUID()
        clock.start(occurrence, at: now)
        clock.carryOn(occurrence, heard: 145, startedAt: now.addingTimeInterval(-200), submitted: false)
        #expect(clock.startedAt == now.addingTimeInterval(-200), "scrobbled with the time it started there")
        let early = clock.add(4, to: occurrence, duration: 300, at: now)
        let half = clock.add(2, to: occurrence, duration: 300, at: now)
        #expect(!early)
        #expect(half, "150 of 300 seconds: half")
    }

    @Test func aCarriedPlayKeepsItsKeyAndCountsOnce() {
        let library = Library(directory: nil)
        let started = Date(timeIntervalSince1970: 1_800_000_000.123)
        // The other device's write came first.
        library.recordCarriedPlay(song, at: started, heard: 40)
        let carried = library.recordCarriedPlay(song, at: started, heard: 60)
        #expect(carried.syncKey == "play:\(song.id):1800000000123", "to the millisecond")
        #expect(library.history.count == 1)
        #expect(library.history.first?.heard == 60)
        #expect(library.songStats[song.id]?.plays == 1)
        // Nothing synced yet: a play of its own.
        let fresh = Library(directory: nil)
        fresh.recordCarriedPlay(song, at: started, heard: 60)
        #expect(fresh.history.count == 1 && fresh.songStats[song.id]?.plays == 1)
    }

    @Test func aShortReadKeepsTheListHeld() {
        let old = (0..<10).map { Song(id: "\($0)", title: "", artistLine: "") }
        #expect(OfflineKeeper.keepsOld(old, over: []))
        #expect(OfflineKeeper.keepsOld(old, over: Array(old.prefix(4))))
        #expect(!OfflineKeeper.keepsOld(old, over: Array(old.prefix(5))))
        #expect(!OfflineKeeper.keepsOld([], over: Array(old.prefix(1))))
    }

    @Test func keepingDownloadsWhatIsMissingAndLetsGoOnlyOfItsOwn() {
        let a = Song(id: "a", title: "", artistLine: ""), b = Song(id: "b", title: "", artistLine: ""), c = Song(id: "c", title: "", artistLine: "")
        let lists = ["album:1": [a, b], "album:2": [b, c]]
        let here: Set = ["a"]
        let plan = OfflineKeeper.plan(marks: ["album:1", "album:2"], songs: { lists[$0] ?? [] }, isHere: { here.contains($0.id) },
                                      mine: ["a", "gone", "mine-too"], now: [], metered: false)
        #expect(plan.download.map(\.id) == ["b", "c"], "b once though two items hold it")
        #expect(plan.remove == ["gone", "mine-too"], "the keeper's own downloads no kept item holds")
        #expect(plan.waiting.isEmpty)
    }

    @Test func onAMeteredNetworkOnlyWhatWasMarkedHereDownloads() {
        let a = Song(id: "a", title: "", artistLine: ""), b = Song(id: "b", title: "", artistLine: "")
        let lists = ["album:here": [a], "album:synced": [b]]
        let plan = OfflineKeeper.plan(marks: ["album:here", "album:synced"], songs: { lists[$0] ?? [] }, isHere: { _ in false },
                                      mine: [], now: ["album:here"], metered: true)
        #expect(plan.download.map(\.id) == ["a"])
        #expect(plan.waiting == ["album:synced": 1], "Waiting for Wi-Fi")
    }
}
