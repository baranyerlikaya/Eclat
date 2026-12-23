import Foundation
import Testing
@testable import KodaCore

struct OfflineStationsTests {
    @Test func automaticDownloadRespectsConnectionAndDataLimits() {
        #expect(!OfflineKeeper.allowsAutomaticDownload(online: nil, metered: false, constrained: false, cellular: true))
        #expect(!OfflineKeeper.allowsAutomaticDownload(online: false, metered: false, constrained: false, cellular: true))
        #expect(!OfflineKeeper.allowsAutomaticDownload(online: true, metered: true, constrained: false, cellular: false))
        #expect(!OfflineKeeper.allowsAutomaticDownload(online: true, metered: true, constrained: true, cellular: true))
        #expect(OfflineKeeper.allowsAutomaticDownload(online: true, metered: false, constrained: false, cellular: false))
        #expect(OfflineKeeper.allowsAutomaticDownload(online: true, metered: true, constrained: false, cellular: true))
    }

    @Test func offlineStationsUseOnlyCompleteAndUniqueSongs() {
        let a = Song(id: "a", title: "First", artistLine: "Artist")
        let b = Song(id: "b", title: "Second", artistLine: "Artist")
        let c = Song(id: "c", title: "Other", artistLine: "Guest")
        let missing = Song(id: "d", title: "Not saved", artistLine: "Artist")
        let pool = OfflineStations(complete: [a, b, a, c], liked: [b, missing])
        #expect(pool.all == [a, b, c])
        #expect(pool.favorites == [b])
        #expect(pool.artists.count == 1)
        #expect(pool.artists.first?.songs == [a, b])
        #expect(OfflineStations(complete: [], liked: [missing]).all.isEmpty)
    }

    @Test func minimalAvatarRoundTripsAlongsideOlderFaces() throws {
        let data = Data(#"{"shape":3,"eyes":2}"#.utf8)
        var avatar = try JSONDecoder().decode(KodaAvatar.self, from: data)
        #expect(avatar.symbol == nil)
        #expect(avatar.shape == 3 && avatar.eyes == 2)
        avatar.symbol = "waveform"
        let saved = try JSONEncoder().encode(avatar)
        let restored = try JSONDecoder().decode(KodaAvatar.self, from: saved)
        #expect(restored == avatar)
    }
}
