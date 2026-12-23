import KodaCore
import SwiftUI

/// How saved albums, playlists and artists are ordered.
enum LibrarySort: String, CaseIterable, Identifiable {
    case recent, title, artist

    var id: Self { self }

    var title: String {
        switch self {
        case .recent: "Recently Added"
        case .title: "Title"
        case .artist: "Artist"
        }
    }

    var systemImage: String {
        switch self {
        case .recent: "clock"
        case .title: "textformat"
        case .artist: "music.mic"
        }
    }
}

/// What the listener saved on this phone.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @AppStorage("koda.library.sort") private var sort: LibrarySort = .recent
    @Environment(\.dynamicTypeSize) private var textSize

    private var isEmpty: Bool {
        library.liked.isEmpty && library.albums.isEmpty && library.playlists.isEmpty && library.artists.isEmpty
            && library.recent.isEmpty && library.userPlaylists.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !library.pins.isEmpty {
                    PinnedGrid()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 240 : 136), spacing: 12)], spacing: 12) {
                    LibraryLink(title: "Liked Songs", systemImage: "heart.fill", count: library.liked.count,
                                route: .songs(title: "Liked Songs", source: .liked))
                        .contextMenu { PinMenuItem(pin: .liked) }
                    LibraryLink(title: "Downloads", systemImage: "arrow.down.circle.fill", count: downloads.songs.count,
                                route: .songs(title: "Downloads", source: .downloaded))
                    LibraryLink(title: "Ready Offline", systemImage: "airplane", count: 0,
                                route: .songs(title: "Ready Offline", source: .offline))
                    LibraryLink(title: "Recently Played", systemImage: "clock.fill", count: library.recent.count,
                                route: .songs(title: "Recently Played", source: .recent))
                    LibraryLink(title: "History", systemImage: "clock.arrow.circlepath", count: 0, route: .history)
                    LibraryLink(title: "Recap", systemImage: "sparkles.rectangle.stack.fill", count: 0, route: .recap(nil))
                }
                .padding(.horizontal, 20)

                yourPlaylists

                if sort == .recent {
                    // As Music's Library: what was saved last first, albums and playlists together.
                    let recentlyAdded = library.recentlyAdded
                    if !recentlyAdded.isEmpty {
                        grid("Recently Added", items: recentlyAdded)
                    }
                } else {
                    let saved = library.savedPlaylists
                    if !saved.isEmpty {
                        grid("Saved Playlists", items: sorted(saved).map(MusicItem.playlist))
                    }
                    if !library.albums.isEmpty {
                        grid("Albums", items: sorted(library.albums).map(MusicItem.album))
                    }
                }
                if !library.artists.isEmpty {
                    ShelfView(title: "Artists") {
                        ForEach(sortedArtists) { artist in
                            NavigationLink(value: Route.artist(artist)) { ArtistCard(artist: artist, width: 100) }
                                .buttonStyle(.plain)
                                .contextMenu { PinMenuItem(pin: .artist(artist)) }
                        }
                    }
                }
                if isEmpty {
                    ContentUnavailableView("Your Library Is Empty", systemImage: "square.stack",
                                           description: Text("Like songs, make playlists, and add albums, playlists and artists with the + button on their pages."))
                        .padding(.top, 20)
                }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle("Library")
        // A signed-in profile's pull brings in what changed on the account elsewhere.
        .refreshable { if app.roster.active.isSignedIn { await app.refreshAccount() } }
        #if os(iOS)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $sort) {
                        ForEach(LibrarySort.allCases) { option in
                            Label(option.title, systemImage: option.systemImage).tag(option)
                        }
                    }
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
        #endif
        .musicCanvas()
    }

    // MARK: Your playlists

    private var yourPlaylists: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Playlists")
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    NewPlaylistTile()
                    ForEach(sortedUserPlaylists) { playlist in
                        NavigationLink(value: Route.userPlaylist(playlist.id)) {
                            VStack(alignment: .leading, spacing: 6) {
                                PlaylistCover(playlist: playlist, size: 140, cornerRadius: 23)
                                    .zoomSource(.userPlaylist(playlist.id))
                                Text(playlist.name).font(.scaled(.subheadline).weight(.medium)).lineLimit(1)
                                Text(playlist.songs.count == 1 ? "1 song" : "\(playlist.songs.count) songs")
                                    .font(.scaled(.footnote)).foregroundStyle(.secondary)
                            }
                            .frame(width: 140, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { PinMenuItem(pin: .userPlaylist(playlist.id)) }
                    }
                    // The account's own playlists on YouTube Music are theirs as much as these.
                    ForEach(sorted(library.accountPlaylists)) { playlist in
                        let route = Route.playlist(playlist)
                        NavigationLink(value: route) {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(artwork: playlist.artwork, size: 140, cornerRadius: 23)
                                    .zoomSource(route)
                                Text(playlist.title).font(.scaled(.subheadline).weight(.medium)).lineLimit(1)
                                Text("YouTube Music").font(.scaled(.footnote)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 140, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { CollectionMenuItems(item: .playlist(playlist)) } preview: { CollectionPreview(item: .playlist(playlist)) }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, 20, for: .scrollContent)
        }
    }

    // MARK: Sorting

    private var sortedUserPlaylists: [UserPlaylist] {
        switch sort {
        case .recent: library.userPlaylists
        case .title, .artist: library.userPlaylists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private func sorted(_ albums: [AlbumSummary]) -> [AlbumSummary] {
        switch sort {
        case .recent: albums
        case .title: albums.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: albums.sorted { localizedLess(($0.artistLine, $0.title), ($1.artistLine, $1.title)) }
        }
    }

    private func sorted(_ playlists: [PlaylistSummary]) -> [PlaylistSummary] {
        switch sort {
        case .recent: playlists
        case .title: playlists.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist: playlists.sorted { localizedLess(($0.subtitle ?? "", $0.title), ($1.subtitle ?? "", $1.title)) }
        }
    }

    private var sortedArtists: [ArtistSummary] {
        sort == .recent ? library.artists : library.artists.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func grid(_ title: String, items: [MusicItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                ForEach(items) { item in
                    if let route = Route(item) {
                        NavigationLink(value: route) {
                            HStack(spacing: 14) {
                                ArtworkView(artwork: item.artwork, size: 70, cornerRadius: 18)
                                    .zoomSource(route)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.scaled(.headline)).lineLimit(2)
                                    if let line = subtitle(item), !line.isEmpty {
                                        Text(line).font(.scaled(.subheadline)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(8).padding(.trailing, 8)
                            .musicGlass(26)
                        }
                        .buttonStyle(MusicPress())
                        .contextMenu { CollectionMenuItems(item: item) } preview: { CollectionPreview(item: item) }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private func subtitle(_ item: MusicItem) -> String? {
        switch item {
        case .album(let a): a.cardSubtitle
        case .playlist(let p): p.subtitle
        default: nil
        }
    }
}

/// What the listener pinned, as tiles at the top of Library, as Music shows its pins: three
/// across, a song playing at a tap and everything else opening its page.
private struct PinnedGrid: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Pinned")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 16) {
                ForEach(library.pins) { pin in
                    tile(pin)
                        .contextMenu {
                            PinMenuItem(pin: pin)
                            Button("Move Earlier", systemImage: "arrow.left") { withAnimation(.smooth) { library.movePin(pin, by: -1) } }
                                .disabled(library.pins.first == pin)
                            Button("Move Later", systemImage: "arrow.right") { withAnimation(.smooth) { library.movePin(pin, by: 1) } }
                                .disabled(library.pins.last == pin)
                        }
                }
            }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private func tile(_ pin: Pin) -> some View {
        switch pin {
        case .song(let song):
            Button { player.play([song]) } label: {
                card(title: song.title, subtitle: song.artistLine) { side in
                    ArtworkView(artwork: song.artwork, size: side, cornerRadius: 10)
                }
            }
            .buttonStyle(.plain)
        case .album(let album):
            link(.album(album), title: album.title, subtitle: album.artistLine) { ArtworkView(artwork: album.artwork, size: $0, cornerRadius: 10) }
        case .playlist(let playlist):
            link(.playlist(playlist), title: playlist.title, subtitle: playlist.subtitle) { ArtworkView(artwork: playlist.artwork, size: $0, cornerRadius: 10) }
        case .artist(let artist):
            link(.artist(artist), title: artist.name, subtitle: "Artist") { side in
                ArtworkView(artwork: artist.artwork, size: side, cornerRadius: side / 2)
            }
        case .userPlaylist(let id):
            if let playlist = library.userPlaylist(id) {
                link(.userPlaylist(id), title: playlist.name, subtitle: "Playlist") { PlaylistCover(playlist: playlist, size: $0, cornerRadius: 10) }
            }
        case .liked:
            link(.songs(title: "Liked Songs", source: .liked), title: "Liked Songs", subtitle: "Playlist") { side in
                JumpBackIn.cover(.liked(count: library.liked.count, songs: library.liked), size: side)
            }
        }
    }

    private func link(_ route: Route, title: String, subtitle: String?, @ViewBuilder cover: @escaping (CGFloat) -> some View) -> some View {
        NavigationLink(value: route) { card(route, title: title, subtitle: subtitle, cover: cover) }
            .buttonStyle(.plain)
    }

    /// The cover fills the column's width; its size comes from the column, never the image.
    /// `route` is the page it opens, which zooms out of the cover.
    private func card(_ route: Route? = nil, title: String, subtitle: String?, @ViewBuilder cover: @escaping (CGFloat) -> some View) -> some View {
        let round: Bool = if case .artist = route { true } else { false }
        return VStack(alignment: .leading, spacing: 5) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { GeometryReader { cover($0.size.width) } }
                .zoomSource(route, shape: RoundedRectangle(cornerRadius: round ? 400 : 10, style: .continuous))
            Text(title).font(.scaled(.footnote).weight(.medium)).lineLimit(1)
            if let subtitle {
                Text(subtitle).font(.scaled(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Orders by the first string, then the second, as Finder would.
private func localizedLess(_ a: (String, String), _ b: (String, String)) -> Bool {
    switch a.0.localizedStandardCompare(b.0) {
    case .orderedAscending: true
    case .orderedDescending: false
    case .orderedSame: a.1.localizedStandardCompare(b.1) == .orderedAscending
    }
}

/// The first tile among the listener's playlists: makes a new one.
private struct NewPlaylistTile: View {
    @Environment(AppModel.self) private var app
    @Environment(Library.self) private var library
    @State private var naming = false
    @State private var draftName = ""
    @State private var created = 0

    var body: some View {
        Button {
            draftName = ""
            naming = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "plus")
                    .font(.scaledSystem(size: 34, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 140, height: 140)
                Text("New Playlist").font(.scaled(.subheadline).weight(.medium))
                    .padding(.leading, 10)
                Text(" ").font(.scaled(.footnote)).padding(.bottom, 10)
            }
            .frame(width: 140, alignment: .leading)
            .musicGlass(15)
            .contentShape(.rect)
        }
        .buttonStyle(MusicPress())
        .sensoryFeedback(.success, trigger: created)
        .alert("New Playlist", isPresented: $naming) {
            TextField("Name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                created += 1
                app.open(.userPlaylist(library.createPlaylist(named: draftName).id))
            }
        } message: {
            Text("Add songs to it from any song's menu.")
        }
    }
}

private struct LibraryLink: View {
    let title: String
    let systemImage: String
    let count: Int
    let route: Route

    var body: some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: systemImage).font(.scaled(.title3))
                    Spacer()
                    if count > 0 {
                        Text(count.formatted()).font(.scaled(.headline).monospacedDigit())
                            .contentTransition(.numericText())
                    }
                }
                Text(title).font(.scaled(.subheadline).weight(.medium))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .musicGlass(24, glow: route == .history || route == .recap(nil))
        }
        .buttonStyle(MusicPress())
    }
}
