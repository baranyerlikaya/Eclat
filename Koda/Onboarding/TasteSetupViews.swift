import KodaCore
import SwiftUI

// MARK: - Artists

/// Round portraits to pick from, the way Apple Music asks; a pick is ringed and ticked, and brings
/// a few artists like it in right after it. Search finds anyone the grid doesn't show.
struct TasteArtistsPage: View {
    @Bindable var taste: TasteModel
    let next: () -> Void
    let skip: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 98, maximum: 128), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                OnboardingHeader(title: "Pick Artists You Love",
                                 detail: "Choose a few. Each one brings others like them.")
                content
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .searchable(text: $taste.query, prompt: "Find an Artist")
        .task(id: taste.query) { await taste.search() }
        .musicCanvas()
        .safeAreaBar(edge: .bottom) {
            VStack(spacing: 8) {
                if !taste.picked.isEmpty {
                    Text(taste.picked.count == 1 ? "1 artist picked" : "\(taste.picked.count) artists picked")
                        .font(.scaled(.footnote))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                OnboardingButton(taste.picked.isEmpty ? "Skip Artists" : "Continue", action: next)
            }
            .animation(.snappy, value: taste.picked.count)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Skip Setup", action: skip)
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder
    private var content: some View {
        if !taste.query.trimmingCharacters(in: .whitespaces).isEmpty {
            if taste.results.isEmpty, !taste.isSearching {
                ContentUnavailableView.search(text: taste.query)
            } else {
                grid(taste.results)
            }
        } else if taste.isLoadingArtists, taste.grid.isEmpty {
            grid(ArtistSummary.tastePlaceholders)
                .loadingPlaceholder()
        } else if taste.artistsFailed {
            ContentUnavailableView {
                Label("Couldn't Load Artists", systemImage: "wifi.exclamationmark")
            } description: {
                Text("Check your connection, or search for artists you know.")
            } actions: {
                Button("Try Again") { Task { await taste.retry() } }
                    .buttonStyle(.glass)
            }
        } else {
            grid(taste.grid)
        }
    }

    private func grid(_ artists: [ArtistSummary]) -> some View {
        LazyVGrid(columns: columns, spacing: 22) {
            ForEach(artists, id: \.id) { artist in
                TasteArtistCell(artist: artist, isPicked: taste.isPicked(artist)) {
                    withAnimation(.snappy(duration: 0.25)) { taste.toggle(artist) }
                }
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
    }
}

private struct TasteArtistCell: View {
    let artist: ArtistSummary
    let isPicked: Bool
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 92

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ArtworkView(artwork: artist.artwork, size: size, circle: true)
                    .frame(width: size, height: size)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.accentColor, lineWidth: 3)
                            .padding(-6)
                            .opacity(isPicked ? 1 : 0)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isPicked {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.scaled(.title2))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.black)
                                .background(Circle().fill(.background).padding(2))
                                .offset(x: 4, y: 4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .scaleEffect(isPicked ? 0.92 : 1)
                    .padding(6)
                Text(artist.name)
                    .font(.scaled(.subheadline).weight(isPicked ? .semibold : .regular))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isPicked)
        .accessibilityLabel(artist.name)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityHint(isPicked ? "Double-tap to remove." : "Double-tap to pick.")
    }
}

extension ArtistSummary {
    /// The grid's shape while the first artists load.
    static let tastePlaceholders = (0..<12).map { ArtistSummary(id: "placeholder-\($0)", name: "Artist Name") }
}

// MARK: - Genres

struct TasteGenresPage: View {
    let taste: TasteModel
    let next: () -> Void
    let skip: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                OnboardingHeader(title: "And a Few Genres",
                                 detail: "Pick what you'd like more of.")
                ChipFlow(spacing: 10) {
                    ForEach(TasteProfile.genres, id: \.self) { genre in
                        GenreChip(title: genre, isOn: taste.genres.contains(genre)) {
                            withAnimation(.snappy(duration: 0.2)) { taste.toggle(genre: genre) }
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .musicCanvas()
        .safeAreaBar(edge: .bottom) {
            OnboardingButton(taste.genres.isEmpty ? "Skip Genres" : "Continue", action: next)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Skip Setup", action: skip)
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct GenreChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.scaled(.subheadline).weight(.bold))
                        .transition(.scale.combined(with: .opacity))
                }
                Text(title)
            }
            .font(.scaled(.body).weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isOn ? Color.black : Color.clear, in: Capsule())
            .musicGlass(80)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Lays its children out in rows, wrapping to the next when one is full, centred: chips.
nonisolated struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.indices.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

// MARK: - Deck

/// A short deck of songs to keep or skip, each playing a few seconds as it comes up. Swipe right
/// or tap ✓ to keep, left or ✕ to skip (it won't be suggested), ♥ to keep and like it. On the
/// Mac, ← and → answer.
struct TasteDeckPage: View {
    @Environment(AppModel.self) private var app
    let taste: TasteModel
    let preview: TastePreview
    let next: () -> Void
    let skip: () -> Void
    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGSize = .zero
    @State private var answers = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Space for the song details and the insets below the cover.
    @ScaledMetric(relativeTo: .title2) private var textAllowance: CGFloat = 156

    private static let threshold: CGFloat = 110

    var body: some View {
        GeometryReader { area in
            let room = min(440, area.size.width - 48, area.size.height - textAllowance - 248)
            let scroll = room < 190 || typeSize.isAccessibilitySize
            let width = max(1, min(area.size.width - 48, scroll ? 280 : room))
            ScrollView {
                deck(width)
                    .frame(minHeight: area.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .musicCanvas()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Skip Setup", action: skip)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(preview.isMuted ? "Unmute" : "Mute", systemImage: preview.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") {
                    preview.isMuted.toggle()
                }
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sensoryFeedback(.impact(weight: .light), trigger: answers)
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { answer(.skip); return .handled }
        .onKeyPress(.rightArrow) { answer(.keep); return .handled }
        .task {
            await taste.buildDeck()
            guard !Task.isCancelled else { return }
            if taste.deck.isEmpty { next() } else { preview.play(taste.current?.song, pausing: player) }
        }
        .onChange(of: taste.deckIndex) {
            guard let card = taste.current else {
                preview.stop()
                next()
                return
            }
            preview.play(card.song, pausing: player)
        }
        .onDisappear { preview.stop() }
    }

    private func deck(_ cardWidth: CGFloat) -> some View {
        VStack(spacing: 16) {
            OnboardingHeader(title: "Keep What You Like",
                             detail: "Swipe right to keep a song, left to skip it.")
            if taste.isLoadingDeck || (taste.deck.isEmpty && taste.current == nil && answers == 0) {
                ProgressView("Finding songs for you…")
                    .frame(maxHeight: .infinity)
            } else if let card = taste.current {
                Text("\(taste.deckIndex + 1) of \(taste.deck.count)")
                    .font(.scaled(.subheadline).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                cards(top: card)
                    .frame(width: cardWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                controls
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private func cards(top card: TasteModel.Card) -> some View {
        ZStack {
            if taste.deck.indices.contains(taste.deckIndex + 1) {
                DeckCardView(card: taste.deck[taste.deckIndex + 1], state: .waiting)
                    .scaleEffect(0.94)
                    .offset(y: 14)
                    .opacity(0.6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            DeckCardView(card: card, state: preview.playingID == card.id ? (preview.isLoading ? .loading : .playing) : .waiting)
                .overlay(alignment: .topLeading) { stamp("checkmark").opacity(Double(max(0, drag.width) / Self.threshold)) }
                .overlay(alignment: .topTrailing) { stamp("xmark").opacity(Double(max(0, -drag.width) / Self.threshold)) }
                .offset(drag)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag.width / 22)), anchor: .bottom)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 16)
                        .onChanged { value in
                            if abs(value.translation.width) > abs(value.translation.height) {
                                drag = CGSize(width: value.translation.width, height: value.translation.height * 0.2)
                            }
                        }
                        .onEnded { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else {
                                withAnimation(.snappy) { drag = .zero }
                                return
                            }
                            let width = value.predictedEndTranslation.width
                            if width > Self.threshold * 1.4 || value.translation.width > Self.threshold {
                                fly(.keep, toward: 1)
                            } else if width < -Self.threshold * 1.4 || value.translation.width < -Self.threshold {
                                fly(.skip, toward: -1)
                            } else {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { drag = .zero }
                            }
                        }
                )
                .id(card.id)
                .transition(.asymmetric(insertion: .scale(scale: 0.94).combined(with: .opacity), removal: .identity))
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: "Keep") { answer(.keep) }
                .accessibilityAction(named: "Skip") { answer(.skip) }
                .accessibilityAction(named: "Love") { answer(.love) }
        }
    }

    private var controls: some View {
        HStack(spacing: 28) {
            DeckButton(systemImage: "xmark", label: "Skip", tint: .secondary) { answer(.skip) }
            DeckButton(systemImage: "heart.fill", label: "Love", tint: .primary, large: true) { answer(.love) }
            DeckButton(systemImage: "checkmark", label: "Keep", tint: .primary) { answer(.keep) }
        }
    }

    private func stamp(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.scaledSystem(size: 30, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 60, height: 60)
            .shadow(color: .black.opacity(0.8), radius: 4)
            .padding(18)
            .accessibilityHidden(true)
    }

    /// The card follows the swipe off the screen, then the answer moves the deck on.
    private func fly(_ answer: TasteModel.Answer, toward direction: CGFloat) {
        withAnimation(.smooth(duration: 0.22)) {
            drag = CGSize(width: direction * 700, height: drag.height + 60)
        } completion: {
            self.answer(answer)
        }
    }

    private func answer(_ answer: TasteModel.Answer) {
        guard let card = taste.current else { return }
        if case .love = answer { app.discoveryTaste.record(.like, for: card.song) }
        answers += 1
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { drag = .zero }
        withAnimation(.snappy) { taste.answer(answer) }
    }
}

private struct DeckCardView: View {
    enum Phase { case waiting, loading, playing }
    let card: TasteModel.Card
    let state: Phase

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Color.clear
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .overlay { ArtworkView(artwork: card.song.artwork, size: 600, cornerRadius: 22, fillsFrame: true) }
                .clipShape(.rect(cornerRadius: 22, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    Group {
                        switch state {
                        case .loading: ProgressView()
                        case .playing: Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: true)
                        case .waiting: EmptyView()
                        }
                    }
                    .font(.scaled(.title3).weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .padding(12)
                    .opacity(state == .waiting ? 0 : 1)
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(card.reason.uppercased())
                    .font(.scaled(.caption).weight(.semibold))
                    .foregroundStyle(.tint)
                    .lineLimit(1)
                Text(card.song.title)
                    .font(.scaled(.title2).bold())
                    .lineLimit(2, reservesSpace: true)
                Text(card.song.artistLine)
                    .font(.scaled(.body))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .musicGlass(34, artwork: state == .waiting ? nil : card.song.artwork)
    }
}

private struct DeckButton: View {
    let systemImage: String
    let label: String
    let tint: Color
    var large = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.scaledSystem(size: large ? 28 : 22, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: large ? 72 : 60, height: large ? 72 : 60)
        }
        .buttonStyle(MusicPress())
        .accessibilityLabel(label)
    }
}
