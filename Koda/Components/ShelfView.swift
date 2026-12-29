import KodaCore
import SwiftUI

/// A titled, horizontally scrolling row of cards.
struct ShelfView<Content: View>: View {
    let title: String
    var strapline: String?
    var seeAll: Route?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title, strapline: strapline, seeAll: seeAll)
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    content()
                        .musicArrival(axis: .horizontal)
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 20, for: .scrollContent)
        }
    }
}

struct SectionHeader: View {
    let title: String
    var strapline: String?
    var seeAll: Route?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let strapline {
                Text(strapline)
                    .font(.scaled(.caption).weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            if let seeAll {
                NavigationLink(value: seeAll) {
                    HStack(spacing: 4) {
                        Text(title).font(.scaled(.title3).bold())
                        Image(systemName: "chevron.right")
                            .font(.scaled(.subheadline).weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            } else {
                Text(title).font(.scaled(.title3).bold())
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// A shelf of any music items, from a browse response.
struct ItemShelf: View {
    @State private var width: CGFloat = 156
    let shelf: Shelf
    var onPlay: (Song) -> Void

    var body: some View {
        ShelfView(title: shelf.title, strapline: shelf.strapline, seeAll: shelf.items.count > 6 ? .shelf(shelf) : nil) {
            ForEach(shelf.items) { item in
                ItemCard(item: item, width: width, onPlay: onPlay)
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            let room = proxy.size.width - 40
            guard room > 540 else { return 156 }
            let columns = max(3, Int((room + 14) / 174))
            return min(210, floor((room + 14) / CGFloat(columns)) - 14)
        } action: { width = $0 }
    }
}

/// Songs in columns of four rows that page sideways, the way Quick picks are laid out.
struct SongColumnsShelf: View {
    @State private var spacious = false
    let title: String
    var strapline: String?
    var seeAll: Route?
    let songs: [Song]
    var onPlay: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: spacious ? 16 : 10) {
            SectionHeader(title: title, strapline: strapline, seeAll: seeAll)
                .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(spacious ? 68 : 60), spacing: 0), count: min(4, max(1, songs.count))), spacing: 20) {
                    ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                        SongRow(song: song) { onPlay(index) }
                            .containerRelativeFrame(.horizontal) { width, _ in
                                let columns = max(1, Int((width + 20) / 310))
                                return columns == 1 ? max(1, width - (width >= 440 ? 0 : 64)) : floor((width + 20) / CGFloat(columns)) - 20
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 20, for: .scrollContent)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 480 } action: { spacious = $0 }
    }
}
