import KodaCore
import SwiftUI

@MainActor
@Observable
final class HomeModel {
    nonisolated struct Content: Codable, Sendable {
        var quickPicks: [Song] = []
        var quickPicksTitle = "Quick picks"
        var shelves: [Shelf] = []
        /// YouTube Music's chart playlists: global, the listener's region, then its genres or languages.
        /// The one row on Home that isn't built from the listener's own listening.
        var charts: [PlaylistSummary] = []
        var trending: [Song] = []
        /// Signed in, the account's own shelves from YouTube Music's Home (Listen again, mixes,
        /// albums for you), Quick picks aside. Optional so a snapshot from before still loads.
        var accountShelves: [Shelf]?

        /// The shape of a loaded Home, for drawing it redacted while the real one loads.
        static let placeholder: Content = {
            var content = Content()
            content.quickPicks = Song.placeholders(8)
            content.charts = (0..<6).map { PlaylistSummary(id: "placeholder-\($0)", title: "Top 100 Chart") }
            return content
        }()
    }

    /// Artists fans of one of the listener's top artists also like.
    nonisolated struct SimilarArtists: Codable, Sendable, Identifiable {
        var artist: String
        var artists: [ArtistSummary]
        var id: String { artist }
    }

    /// One of the listener's top artists whose moving portrait Apple has, for the Spotlight card.
    nonisolated struct Spotlight: Equatable, Codable, Sendable {
        var artist: ArtistSummary
        var apple: AppleArtist
    }

    /// Songs woven from the radios of what the listener plays most.
    nonisolated struct Mix: Equatable, Codable, Sendable {
        var artists: [String]
        var songs: [Song]
        /// Built from listening; otherwise trending songs for someone new.
        var isPersonal: Bool

        static let placeholder = Mix(artists: ["Artist name", "Artist"], songs: Song.placeholders(3), isPersonal: true)
    }

    private(set) var state: LoadState<Content> = .loading
    private(set) var mix: Mix?
    /// Your Mix is still to come: its card keeps its place, redacted, until it does.
    private(set) var mixPending = true
    /// Portraits for the listener's top artists, by channel id; fetched after the page shows.
    private(set) var artistPhotos: [String: Artwork] = [:]
    /// The listener's most-played artists, as of the last load.
    private(set) var yourArtists: [ArtistRef] = []
    /// This year's and last year's releases by those artists.
    private(set) var latestReleases: [AlbumSummary] = []
    /// Artists like the top two.
    private(set) var similar: [SimilarArtists] = []
    /// Songs played often, but not for a month.
    private(set) var forgotten: [Song] = []
    private(set) var spotlight: Spotlight?
    /// When Home last loaded, so a window coming back to it after a long while can refresh it.
    private(set) var loadedAt: Date?
    /// What's shown came from the last launch's snapshot and hasn't been refreshed yet.
    private(set) var isFromSnapshot = false

    /// Home as it was last shown, saved to disk so a cold launch opens on it.
    nonisolated private struct Saved: Codable, Sendable {
        var content: Content
        var mix: Mix?
        var artistPhotos: [String: Artwork]
        var loadedAt: Date
        var latestReleases: [AlbumSummary]?
        var similar: [SimilarArtists]?
        var spotlight: Spotlight?
    }

    /// Whose Home this is: each profile's is its own, and so is its snapshot.
    let profile: UUID
    private var snapshotName: String { "home-\(profile.uuidString)" }

    init(profile: UUID) {
        self.profile = profile
        guard let saved = Snapshot.load(Saved.self, "home-\(profile.uuidString)") else { return }
        state = .loaded(saved.content)
        mix = saved.mix
        mixPending = saved.mix == nil
        artistPhotos = saved.artistPhotos
        loadedAt = saved.loadedAt
        latestReleases = saved.latestReleases ?? []
        similar = saved.similar ?? []
        spotlight = saved.spotlight
        isFromSnapshot = true
    }

    /// Nothing shown yet, only last launch's Home, or a Home half an hour old: load it again,
    /// in place, over what's on screen.
    var needsRefresh: Bool {
        state.value == nil || isFromSnapshot || loadedAt.map { Date().timeIntervalSince($0) > 1800 } == true
    }

    /// `signedIn`: the profile has a YouTube Music account, whose own Home then gives Quick picks.
    /// `includesMix`: off when the listener turned Your Mix off, which then isn't made at all.
    /// `motion`: Apple's catalogue, for the Spotlight card; nil with Animated Art off.
    func load(music: YouTubeMusic, library: Library, signedIn: Bool, includesMix: Bool = true,
              motion: MotionArtwork? = nil) async {
        // Worked out here, not in the view's body: the body is drawn again every few seconds
        // while music plays, as listening time is added, and this ranks every song ever played.
        yourArtists = topArtists(library)
        if state.value == nil { state = .loading }
        if mix == nil, includesMix { mixPending = true }
        let recent = library.recent
        let taste = Taste(library: library)
        // What the listener asked not to be offered stays out of everything Home suggests.
        let hidden = library.notInterested
        forgotten = HomePicks.forgottenFavourites(library.songStats.values, hidden: hidden)
        // Liked first, then what was kept in taste setup: Quick picks' seed when nothing's been played.
        let liked = library.liked + library.taste.songs
        let pickedArtists = library.taste.artists
        // Home is the listener's own: Your Mix, Quick picks, what they go back to and play. From
        // YouTube it takes the charts, as one row, trending songs for someone new, and signed in,
        // the account's own Quick picks.
        async let explore = music.explore()
        async let charts = try? music.chartPlaylists()
        async let picks = quickPicks(music: music, recent: recent, liked: liked, signedIn: signedIn)
        do {
            var content = Content()
            let explorePage = try await explore
            content.shelves = explorePage.shelves.compactMap { row in
                var shelf = row
                shelf.items.removeAll { item in
                    if case .song(let song) = item { return hidden.hides(song) }
                    return false
                }
                return shelf.items.isEmpty ? nil : shelf
            }
            content.trending = trending(explorePage).filter { !hidden.hides($0) }
            content.charts = await charts ?? []
            let (title, songs, accountShelves) = await picks
            content.quickPicksTitle = title
            let offered = songs.filter { !hidden.hides($0) }
            content.quickPicks = offered.isEmpty ? content.trending : offered
            content.accountShelves = accountShelves.compactMap { shelf in
                var shelf = shelf
                shelf.items = shelf.items.filter { item in
                    if case .song(let song) = item { return !hidden.hides(song) }
                    return true
                }
                return shelf.items.count >= 3 ? shelf : nil
            }
            state = .loaded(content)
            loadedAt = Date()
            if includesMix, mix == nil, taste.isEmpty, !content.trending.isEmpty {
                mix = Mix(artists: Array(Set(content.trending.map(Taste.leadArtist))).sorted().prefix(3).map { $0 },
                          songs: content.trending, isPersonal: false)
            }
        } catch {
            if state.value == nil { state = .failed(error.friendlyMessage) }
        }
        await withTaskGroup(of: Void.self) { group in
            if includesMix {
                group.addTask { await self.buildMix(music: music, taste: taste, picks: pickedArtists, recent: recent, hidden: hidden) }
            }
            group.addTask { await self.loadArtists(music: music, picks: pickedArtists, library: library, hidden: hidden, motion: motion) }
        }
        // Radios that all failed still leave a card: trending songs, as for someone new.
        if includesMix, mix == nil, let trending = state.value?.trending, !trending.isEmpty {
            mix = Mix(artists: Array(Set(trending.map(Taste.leadArtist))).sorted().prefix(3).map { $0 }, songs: trending, isPersonal: false)
        }
        withAnimation(.smooth) { mixPending = false }
        if let content = state.value, let loadedAt {
            isFromSnapshot = false
            Snapshot.save(Saved(content: content, mix: mix, artistPhotos: artistPhotos, loadedAt: loadedAt,
                                latestReleases: latestReleases, similar: similar, spotlight: spotlight), snapshotName)
        }
    }

    /// Your Mix: a radio from each top artist's favourite song, woven together.
    private func buildMix(music: YouTubeMusic, taste: Taste, picks: [ArtistSummary], recent: [Song], hidden: NotInterested) async {
        var taste = taste
        if taste.isEmpty, !picks.isEmpty {
            // Nothing played, liked or kept yet: start from the artists picked in taste setup.
            let chosen = Array(picks.filter { $0.id.hasPrefix("UC") }.prefix(4))
            let tops = await withTaskGroup(of: (Int, Song?).self) { group in
                for (index, artist) in chosen.enumerated() {
                    group.addTask { (index, try? await music.artist(artist.id).topSongs.first(where: { !hidden.hides($0) })) }
                }
                var byIndex: [Int: Song] = [:]
                for await (index, song) in group { if let song { byIndex[index] = song } }
                return chosen.indices.compactMap { byIndex[$0] }
            }
            taste = Taste(artists: chosen.map(\.name), seeds: tops)
        }
        guard !taste.isEmpty else { return }
        let radios = await withTaskGroup(of: (Int, [Song]).self) { group in
            for (index, seed) in taste.seeds.enumerated() {
                group.addTask { (index, (try? await music.radio(for: seed.id).songs) ?? []) }
            }
            var byIndex: [Int: [Song]] = [:]
            for await (index, songs) in group { byIndex[index] = songs }
            return taste.seeds.indices.map { byIndex[$0] ?? [] }
        }
        // The seeds and the last few songs played are left out, so the mix is something to go on to.
        let skip = Set(taste.seeds.map(\.id) + recent.prefix(10).map(\.id))
        let songs = Taste.weave(radios.map { $0.filter { !hidden.hides($0) } }, excluding: skip)
        guard !songs.isEmpty else { return }
        withAnimation(.smooth) { mix = Mix(artists: Array(taste.artists.prefix(3)), songs: songs, isPersonal: true) }
    }

    /// The top artists' pages: their portraits, and from the first few, their latest releases
    /// and the artists like them. Pages come through the page cache, and only the first
    /// `pagesForPicks` are asked every load; further portraits only while missing.
    private func loadArtists(music: YouTubeMusic, picks: [ArtistSummary], library: Library, hidden: NotInterested,
                             motion: MotionArtwork?) async {
        let played = yourArtists.compactMap(\.id)
        // With nothing played yet, the artists picked in taste setup stand in.
        let leading = Array((played.isEmpty ? picks.map(\.id).filter { $0.hasPrefix("UC") } : played).prefix(Self.pagesForPicks))
        let portraitsOnly = played.filter { !leading.contains($0) && artistPhotos[$0] == nil }
        let pages = await withTaskGroup(of: (String, ArtistPage?).self) { group in
            for id in leading + portraitsOnly {
                group.addTask { (id, try? await music.artist(id)) }
            }
            var found: [String: ArtistPage] = [:]
            for await (id, page) in group { if let page { found[id] = page } }
            return found
        }
        for (id, page) in pages {
            if let artwork = page.artist.artwork { artistPhotos[id] = artwork }
        }
        let ordered = leading.compactMap { pages[$0] }
        // A failed load keeps what was there rather than emptying the rows.
        guard !ordered.isEmpty else { return }
        let known = Set(played + library.artists.map(\.id) + picks.map(\.id))
        var likes: [SimilarArtists] = []
        for page in ordered where likes.count < 2 {
            let artists = HomePicks.similar(to: page, excluding: known.union(likes.flatMap { $0.artists.map(\.id) }), hidden: hidden)
            if artists.count >= 4 { likes.append(SimilarArtists(artist: page.artist.name, artists: Array(artists.prefix(12)))) }
        }
        withAnimation(.smooth) {
            latestReleases = HomePicks.latestReleases(ordered)
            similar = likes
        }
        if let motion {
            let found = await Self.spotlight(from: Array(ordered.prefix(4)), photos: artistPhotos, motion: motion)
            if found != spotlight { withAnimation(.smooth) { spotlight = found } }
        } else {
            spotlight = nil
        }
    }

    /// The first of the top artists whose Apple artist has a wide moving portrait. Their pages,
    /// already read, tell their Apple artist from others of the same name.
    private static func spotlight(from pages: [ArtistPage], photos: [String: Artwork], motion: MotionArtwork) async -> Spotlight? {
        let found = await withTaskGroup(of: (Int, AppleArtist?).self) { group in
            for (index, page) in pages.enumerated() {
                let id = page.artist.id, name = page.artist.name
                let titles = page.topSongs.map(\.title) + page.albums.map(\.title) + page.singles.map(\.title)
                group.addTask { (index, await motion.artist(id, name: name, allowsCellular: true) { titles }) }
            }
            var byIndex: [Int: AppleArtist] = [:]
            for await (index, artist) in group { if let artist { byIndex[index] = artist } }
            return byIndex
        }
        for (index, page) in pages.enumerated() {
            guard let apple = found[index], apple.motion?.masters[.wide] != nil else { continue }
            let artist = ArtistSummary(id: page.artist.id, name: page.artist.name, artwork: photos[page.artist.id] ?? page.artist.artwork)
            return Spotlight(artist: artist, apple: apple)
        }
        return nil
    }

    static func latestShelf(_ releases: [AlbumSummary]) -> Shelf {
        Shelf(title: "New from your artists", strapline: "Out this year and last", items: releases.map(MusicItem.album))
    }

    static func similarShelf(_ likes: SimilarArtists) -> Shelf {
        Shelf(title: "More like \(likes.artist)", strapline: "Fans also like", items: likes.artists.map(MusicItem.artist))
    }

    /// Artist pages asked for on every load, for New from your artists and the artists like them.
    private static let pagesForPicks = 6

    /// The listener's most-played artists that can be opened, strongest first.
    func topArtists(_ library: Library, limit: Int = 10) -> [ArtistRef] {
        let taste = Taste(library: library, maxSeeds: 0)
        var refs: [String: ArtistRef] = [:]
        for stats in library.songStats.values {
            if let ref = stats.song.artists.first, ref.id != nil { refs[ref.name] = ref }
        }
        return taste.artists.compactMap { refs[$0] }.prefix(limit).map { $0 }
    }

    /// Signed in, the account's Quick picks from YouTube Music's own Home, as Koda for Android
    /// takes them. Otherwise, or when that comes back short, songs like the last one played or,
    /// with nothing played yet, the newest liked; with neither, nothing (trending fills in).
    /// The account's other shelves come back with them, from the same pages.
    private func quickPicks(music: YouTubeMusic, recent: [Song], liked: [Song], signedIn: Bool) async -> (String, [Song], [Shelf]) {
        var shelves: [Shelf] = []
        if signedIn, let home = try? await music.home() {
            shelves = home.shelvesBesideQuickPicks
            let songs = home.quickPicks
            if songs.count >= 3 { return ("Quick picks", Array(songs.prefix(20)), shelves) }
        }
        guard let seed = recent.first ?? liked.first, let radio = try? await music.radio(for: seed.id) else { return ("Quick picks", [], shelves) }
        let songs = Array(radio.songs.filter { $0.id != seed.id }.prefix(20))
        return ("Quick picks", songs, shelves)
    }

    private func trending(_ explore: ShelfPage?) -> [Song] {
        explore?.shelves.first { $0.title == "Trending" }?.items.compactMap {
            if case .song(let s) = $0 { return s }
            return nil
        } ?? []
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var recapStory: RecapPeriod?
    @State private var roomy = false
    @State private var spacious = false
    @State private var artistWidth: CGFloat = 108
    private var model: HomeModel { app.home }

    var body: some View {
        ScrollView {
            let layout = roomy ? AnyLayout(HStackLayout(alignment: .center, spacing: 24)) : AnyLayout(VStackLayout(spacing: spacious ? 26 : 18))
            layout {
                DiscoveryCard(content: model.state.value ?? HomeModel.Content(), model: model)
                    .frame(maxWidth: .infinity)
                if app.settings.showsMixOnHome {
                    if let mix = model.mix {
                        MixHero(mix: mix)
                            .frame(maxWidth: .infinity)
                            .contextMenu { HideMixButton() }
                    } else if model.mixPending {
                        MixHero(mix: .placeholder).loadingPlaceholder()
                    }
                }
            }
            .padding(.horizontal, spacious ? 28 : 20)
            .padding(.top, spacious ? 20 : 0)
            .padding(.bottom, spacious ? 28 : 14)
            Group {
                switch model.state {
                case .loading:
                    // Home's own sections from stand-in content, so loading has the page's shape.
                    LazyVStack(alignment: .leading, spacing: spacious ? 34 : 22) {
                        sections(.placeholder)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                    .loadingPlaceholder()
                case .failed(let message):
                    ContentUnavailableView {
                        Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                            .buttonStyle(.glass)
                    }
                    .frame(minHeight: 400)
                case .loaded(let content):
                    // Moods and genres live on Search, as tiles; Home leads with what is yours.
                    LazyVStack(alignment: .leading, spacing: spacious ? 34 : 22) {
                        sections(content)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, spacious ? 8 : 0)
            .animation(.smooth, value: model.state.value == nil)
        }
        .musicCanvas()
        .onGeometryChange(for: CGFloat.self) { proxy in
            let available = max(1, proxy.size.width - (proxy.size.width >= 500 ? 56 : 40))
            let count = max(2, Int((available + 14) / (available >= 660 ? 150 : 114)))
            return floor((available - CGFloat(count - 1) * 14) / CGFloat(count))
        } action: { artistWidth = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 500 } action: { spacious = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 780 } action: { roomy = $0 }
        .navigationTitle("Home")
        #if os(iOS)
        .toolbar {
            if app.settings.videoModeEnabled {
                ToolbarItem(placement: .topBarLeading) { ModeToggle() }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        #endif
        .refreshable {
            await app.music.clearPageCache()
            await load()
        }
        // A snapshot from the last launch shows at once; the fresh Home replaces it in place.
        .task { if model.needsRefresh { await load() } }
        // Turned back on: made now, since a Home without it never asked for it.
        .onChange(of: app.settings.showsMixOnHome) { _, shows in
            if shows, model.mix == nil { Task { await load() } }
        }
        // Whether a recap is due for its card: the plays are read off the main thread as Home
        // appears, and only if they changed since. Not on every play: Home stays alive in its tab.
        .task {
            if app.settings.showsRecapOnHome, !Platform.isMac { await app.recap.refresh() }
        }
        .recapStories($recapStory)
    }

    @ViewBuilder
    private func sections(_ content: HomeModel.Content) -> some View {
        if app.settings.showsRecapOnHome, !Platform.isMac, let due = app.recap.homeMoment {
            RecapHomeCard(preview: due) { recapStory = due.period }
                .padding(.horizontal, 20)
                .transition(.scale(scale: 0.96).combined(with: .opacity))
        }


        let picks = app.discoveryTaste.ranked(content.quickPicks)
        if !picks.isEmpty {
            SongColumnsShelf(title: content.quickPicksTitle, strapline: content.quickPicks == content.trending ? "Trending now" : "Start with these", songs: picks) { index in
                player.play(picks, startAt: index)
            }
        }
        if !library.recent.isEmpty {
            ShelfView(title: "Recently played", seeAll: .songs(title: "Recently Played", source: .recent)) {
                ForEach(Array(library.recent.prefix(12).enumerated()), id: \.element.id) { index, song in
                    Button { player.play(Array(library.recent.prefix(50)), startAt: index) } label: {
                        CoverCard(artwork: song.artwork, title: song.title, subtitle: song.artistLine, width: roomy ? 184 : 140)
                    }
                    .buttonStyle(MusicPress())
                    .contextMenu { SongMenuItems(song: song) } preview: { SongPreview(song: song) }
                }
            }
        }
        if let spotlight = model.spotlight {
            ArtistSpotlight(spotlight: spotlight)
                .padding(.horizontal, 20)
                .transition(.opacity)
        }
        // Signed in, the account's own shelves from YouTube Music's Home.
        ForEach(content.accountShelves ?? []) { shelf in
            ItemShelf(shelf: shelf) { player.startRadio(from: $0) }
        }
        if model.latestReleases.count >= 3 {
            // News, so larger than the shelves around it.
            ShelfView(title: "New from your artists", strapline: "Out this year and last") {
                ForEach(model.latestReleases) { album in
                    ItemCard(item: .album(album), width: 184,
                             subtitle: [album.artistLine, album.year.map(String.init)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")) { _ in }
                }
            }
        }
        let yours = model.yourArtists
        if yours.count >= 3 {
            ShelfView(title: "Your top artists", strapline: "Based on your listening") {
                ForEach(yours, id: \.name) { ref in
                    if let id = ref.id {
                        let artist = ArtistSummary(id: id, name: ref.name, artwork: model.artistPhotos[id])
                        NavigationLink(value: Route.artist(artist)) { ArtistCard(artist: artist, width: artistWidth) }
                            .buttonStyle(MusicPress())
                    }
                }
            }
        }
        ForEach(model.similar) { likes in
            let shelf = HomeModel.similarShelf(likes)
            ShelfView(title: shelf.title, strapline: shelf.strapline, seeAll: .shelf(shelf)) {
                ForEach(shelf.items) { item in
                    ItemCard(item: item, width: artistWidth / 0.8) { player.startRadio(from: $0) }
                }
            }
        }
        if model.forgotten.count >= 4 {
            ShelfView(title: "Forgotten favourites", strapline: "Played often, not lately") {
                ForEach(Array(model.forgotten.enumerated()), id: \.element.id) { index, song in
                    Button { player.play(model.forgotten, startAt: index) } label: {
                        CoverCard(artwork: song.artwork, title: song.title, subtitle: song.artistLine, width: roomy ? 184 : 140)
                    }
                    .buttonStyle(MusicPress())
                    .contextMenu { SongMenuItems(song: song) } preview: { SongPreview(song: song) }
                }
            }
        }
        if app.settings.showsChartsOnHome, !content.charts.isEmpty {
            ShelfView(title: "Charts", strapline: "Global and near you") {
                ForEach(content.charts) { chart in
                    ItemCard(item: .playlist(chart)) { _ in }
                }
            }
        }
    }

    private func load() async {
        await app.loadHome(model)
    }

}

// MARK: - Spotlight

/// One of the listener's top artists, large, in Apple's wide moving portrait of them: the still
/// frame at once, the loop over it once it's here and while the card is in sight. It opens their
/// page, zooming out of the card.
struct ArtistSpotlight: View {
    let spotlight: HomeModel.Spotlight
    @State private var onScreen = false

    var body: some View {
        let artist = spotlight.artist
        NavigationLink(value: Route.artist(artist)) {
            Color.clear
                .aspectRatio(4.0 / 3, contentMode: .fit)
                .overlay {
                    ZStack(alignment: .bottomLeading) {
                        ArtworkView(artwork: spotlight.apple.still(.wide, pixels: 1200) ?? artist.artwork,
                                    size: 400, cornerRadius: 0, fillsFrame: true)
                        MotionLoop(covers: spotlight.apple.motion, shape: .wide, isPlaying: onScreen)
                        LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Because you play")
                                .font(.scaled(.caption).weight(.semibold))
                                .textCase(.uppercase)
                                .opacity(0.8)
                            Text(artist.name)
                                .font(.scaledSystem(size: 30, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                            if let line {
                                Text(line)
                                    .font(.scaled(.subheadline).weight(.medium))
                                    .opacity(0.85)
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(18)
                    }
                }
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .zoomSource(.artist(artist), shape: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(MusicPress())
        .onScrollVisibilityChange(threshold: 0.5) { onScreen = $0 }
        .contextMenu { CollectionMenuItems(item: .artist(artist)) } preview: { CollectionPreview(item: .artist(artist)) }
        .accessibilityLabel("\(artist.name), because you play them")
    }

    /// Their newest release when it's new, else their genre.
    private var line: String? {
        if let latest = spotlight.apple.latest, let date = latest.date, date <= .now,
           Date.now.timeIntervalSince(date) < 60 * 86400 {
            return "New \(latest.isSingle ? "single" : "release"): \(latest.title)"
        }
        return spotlight.apple.genre
    }
}

// MARK: - Your Mix

/// Turns Your Mix off, from the card's own menu; Settings → Home turns it back on.
struct HideMixButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Button("Hide Your Mix", systemImage: "eye.slash") {
            withAnimation(.smooth) { app.settings.showsMixOnHome = false }
        }
    }
}

struct MixHero: View {
    let mix: HomeModel.Mix
    @Environment(Player.self) private var player
    @State private var taps = 0
    @State private var isPressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var cardWidth: CGFloat = 0

    private static let cornerRadius: CGFloat = 26
    private static let padding: CGFloat = 16
    private static let playSize: CGFloat = 46

    private var covers: [Artwork] {
        var seen = Set<URL>()
        var result: [Artwork] = []
        for song in mix.songs {
            guard let art = song.artwork, seen.insert(art.url(pixels: 120)).inserted else { continue }
            result.append(art)
            if result.count == 3 { break }
        }
        return result
    }

    private var title: String { mix.isPersonal ? "Your Mix" : "Start Here" }

    private var caption: String {
        guard mix.isPersonal else { return "Trending now" }
        switch mix.artists.count {
        case 0: return "Made from what you play"
        case 1: return "\(mix.artists[0]) and more"
        default: return "\(mix.artists.prefix(2).joined(separator: ", ")) and more"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        NavigationLink(value: Route.songList(title: title, subtitle: caption, songs: mix.songs)) {
            let art = covers
            let beside = (cardWidth >= 480 || art.count == 1) && !typeSize.isAccessibilitySize
            let layout = beside ? AnyLayout(HStackLayout(spacing: 18)) : AnyLayout(VStackLayout(spacing: 14))
            layout {
                coverRow(art)
                    .frame(maxWidth: beside ? (art.count == 1 ? 88 : min(270, cardWidth * 0.41)) : .infinity)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mix.isPersonal ? "Made for You" : "New Music")
                            .font(.scaled(.caption2).weight(.semibold))
                            .textCase(.uppercase)
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                        Text(title)
                            .font(.scaled(.title).bold())
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                        Text(caption)
                            .font(.scaled(.subheadline))
                            .foregroundStyle(.primary.opacity(0.8))
                            .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: Self.playSize, height: Self.playSize)
                        .anchorPreference(key: MixPlayAnchor.self, value: .bounds) { $0 }
                }
            }
            .padding(cardWidth >= 480 ? 22 : Self.padding)
            .frame(minHeight: beside && cardWidth >= 480 ? 152 : nil)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cardWidth = $0 }
            .frame(maxWidth: .infinity, alignment: .leading)
            .musicGlass(Self.cornerRadius, artwork: mix.songs.first?.artwork)
            .contentShape(shape)
        }
        .buttonStyle(PressReporting(isPressed: $isPressed))
        .overlayPreferenceValue(MixPlayAnchor.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let slot = proxy[anchor]
                    Button {
                        taps += 1
                        player.play(mix.songs)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .padding(.leading, 2)
                            .frame(width: Self.playSize, height: Self.playSize)
                            .background(.primary.opacity(0.14), in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play \(title)")
                    .sensoryFeedback(.impact(weight: .medium), trigger: taps)
                    .position(x: slot.midX, y: slot.midY)
                }
            }
        }
        // The card and its play button press down together, as one object.
        .scaleEffect(isPressed && !reduceMotion ? 0.96 : 1)
        .animation(reduceMotion ? nil : MusicMotion.settle, value: isPressed)
        .accessibilityElement(children: .contain)
    }

    /// Each cover receives an equal share of the row, including the loading skeleton.
    private func coverRow(_ art: [Artwork]) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<(art.isEmpty ? 3 : art.count), id: \.self) { index in
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if art.isEmpty {
                            Color.primary.opacity(0.12)
                        } else {
                            ArtworkView(artwork: art[index], size: 150, cornerRadius: 12, fillsFrame: true)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 4, y: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct MixPlayAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// Reports the press instead of drawing it, so a view around the button (the mix card
/// with its play button) can press down as a whole.
private struct PressReporting: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in isPressed = pressed }
    }
}
