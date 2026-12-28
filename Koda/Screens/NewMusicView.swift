import KodaCore
import SwiftUI

/// New shares Home's Explore response, profile snapshot and recommendation filters.
struct NewMusicView: View {
    @Environment(AppModel.self) private var app
    @Environment(Player.self) private var player

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                #if os(macOS)
                MacPageTitle(title: "New") { EmptyView() }
                #endif
                switch app.home.state {
                case .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                case .failed(let message):
                    unavailable(message)
                case .loaded(let content):
                    if content.shelves.isEmpty && content.charts.isEmpty && app.home.latestReleases.isEmpty {
                        unavailable("No releases are available right now.")
                    }
                    if !app.home.latestReleases.isEmpty {
                        FeaturedReleases(albums: app.home.latestReleases)
                    }
                    #if os(macOS)
                    ForEach(content.shelves) { MacItemShelf(shelf: $0) }
                    if !content.charts.isEmpty {
                        MacShelf(title: "Top Charts") {
                            ForEach(content.charts) { MacItemCard(item: .playlist($0)) }
                        }
                    }
                    #else
                    ForEach(content.shelves) { shelf in
                        ItemShelf(shelf: shelf) { player.startRadio(from: $0) }
                    }
                    if !content.charts.isEmpty {
                        ShelfView(title: "Top Charts") {
                            ForEach(content.charts) { chart in
                                ItemCard(item: .playlist(chart)) { _ in }
                            }
                        }
                    }
                    #endif
                }
            }
            .padding(.vertical, 16)
        }
        .musicCanvas()
        .navigationTitle("New")
        .task {
            if app.home.needsRefresh { await app.loadHome(app.home) }
        }
        .refreshable { await refresh() }
    }

    private func unavailable(_ message: String) -> some View {
        ContentUnavailableView {
            Label("New Music", systemImage: "music.note")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await refresh() } }
                .buttonStyle(.glass)
        }
    }

    private func refresh() async {
        await app.music.clearPageCache()
        await app.loadHome(app.home)
    }
}

private struct FeaturedReleases: View {
    let albums: [AlbumSummary]
    @Environment(AppModel.self) private var app

    private var gutter: CGFloat {
        #if os(macOS)
        MacMetrics.gutter
        #else
        20
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "New From Your Artists")
                .padding(.horizontal, gutter)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(albums) { album in
                        card(album)
                            .musicArrival(axis: .horizontal)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                let room = max(1, width - 2 * gutter)
                                let count = max(1, Int((room + 14) / 322))
                                return min(480, floor((room + 14) / CGFloat(count)) - 14)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }

    private func card(_ album: AlbumSummary) -> some View {
        let shape = RoundedRectangle(cornerRadius: 32, style: .continuous)
        return ZStack(alignment: .bottomTrailing) {
            NavigationLink(value: Route.album(album)) {
                ArtworkView(artwork: album.artwork, size: 360, cornerRadius: 0, fillsFrame: true)
                    .aspectRatio(1.36, contentMode: .fit)
                    // Shade the artwork behind white type without tinting the glass.
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.45),
                            .init(color: .black.opacity(0.58), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                    }
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(album.title).font(.scaled(.title3).bold()).lineLimit(2)
                            Text(album.artistLine).font(.scaled(.subheadline)).lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.leading)
                        .padding(.trailing, 62)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .musicGlass(24)
                        .padding(8)
                    }
                    .clipShape(shape)
                    .contentShape(shape)
            }
            .buttonStyle(MusicPress())
            Button { app.playCollection(.album(album)) } label: {
                Image(systemName: "play.fill").frame(width: 44, height: 44)
            }
            .buttonStyle(MusicPress())
            .accessibilityLabel("Play \(album.title)")
            .padding(18)
        }
        .environment(\.colorScheme, .dark)
    }
}
